import 'dart:async';

import 'package:flutter/foundation.dart';

import '../datos/anuncios_en_circulacion.dart';

/// Los anuncios de locales que ve el comprador en el banner de Inicio.
///
/// Pide lo que circula esta hora y lo guarda; cuenta las vistas y los toques
/// y los manda al servidor por lotes. Todo es silencioso: si algo falla, el
/// banner queda como siempre y no se le dice nada al comprador.
///
/// SIN SONDEO: no hay un temporizador propio. Quien muestra el banner llama a
/// [revisar] de vez en cuando (el banner ya tiene su propio reloj de 5
/// segundos) y aquí se decide si hace falta volver a pedir: solo cuando
/// cambió la hora, venció un anuncio o pasaron [vigencia] minutos.
class ControladorAnunciosCirculacion extends ChangeNotifier {
  ControladorAnunciosCirculacion({
    required this.repositorio,
    DateTime Function()? reloj,
    this.vigencia = const Duration(minutes: 10),
    this.antiguedadMaxima = const Duration(seconds: 60),
    this.tamanoLote = 20,
    this.tope = const Duration(seconds: 15),
  }) : _reloj = reloj ?? DateTime.now;

  final RepositorioAnunciosCirculacion repositorio;
  final DateTime Function() _reloj;

  /// Cuánto valen los datos aunque no haya cambiado la hora.
  final Duration vigencia;

  /// Lo más que espera una vista en la cola antes de mandarse.
  final Duration antiguedadMaxima;

  /// Con tantos eventos en la cola se manda aunque no haya pasado el tiempo.
  final int tamanoLote;

  final Duration tope;

  var _anuncios = <AnuncioEnCirculacion>[];
  DateTime? _cargadoEn;
  var _cargando = false;
  var _generacion = 0;
  var _desechado = false;

  // ---------------------------------------------------------------- Vistas
  /// Lo pendiente de mandar, por campaña y hora.
  final _cola = <String, EventoVista>{};
  DateTime? _colaDesde;

  /// Lo que ya se contó (y no hace falta repetir): la clave es campaña y hora.
  final _contadas = <String>{};
  final _tocadas = <String>{};
  var _enviando = false;

  /// Los anuncios que circulan ahora (los ya vencidos no salen).
  List<AnuncioEnCirculacion> get anuncios {
    final t = _reloj();
    return [
      for (final a in _anuncios)
        if (a.vigenteEn(t)) a,
    ];
  }

  static String _clave(String campana, int hora) => '$campana@$hora';

  // ================================================================ Carga

  /// Pide lo que circula ahora. Un fallo se ignora y deja lo que había.
  Future<void> cargar() async {
    if (_cargando) return;
    _cargando = true;
    final generacion = _generacion;
    try {
      final lista = await repositorio.enCirculacion().timeout(tope);
      if (generacion != _generacion || _desechado) return;
      _anuncios = lista;
      notifyListeners();
    } catch (_) {
      // Sin red o sin sesión: el banner sigue como estaba.
    } finally {
      if (generacion == _generacion) {
        _cargando = false;
        _cargadoEn = _reloj();
      }
    }
  }

  /// Vuelve a pedir si hace falta. Barato: solo compara relojes en memoria.
  /// También manda las vistas que llevan mucho en la cola.
  void revisar() {
    final t = _reloj();
    final desde = _cargadoEn;
    final vencio = _anuncios.any((a) => !a.vigenteEn(t));
    final cambioHora =
        desde != null &&
        RepositorioAnunciosCirculacion.horaLaPaz(desde) !=
            RepositorioAnunciosCirculacion.horaLaPaz(t);
    final viejo = desde == null || t.difference(desde) >= vigencia;
    if (vencio) {
      // Que el banner deje de mostrar lo vencido sin esperar a la red.
      notifyListeners();
    }
    if (!_cargando && (desde == null || vencio || cambioHora || viejo)) {
      unawaited(cargar());
    }
    final colaDesde = _colaDesde;
    if (colaDesde != null && t.difference(colaDesde) >= antiguedadMaxima) {
      unawaited(enviarVistas());
    }
  }

  /// Olvida todo (al cambiar de cuenta). Lo que estaba en camino se descarta.
  void limpiar() {
    _generacion++;
    _anuncios = [];
    _cargadoEn = null;
    _cargando = false;
    _cola.clear();
    _colaDesde = null;
    _contadas.clear();
    _tocadas.clear();
    if (!_desechado) notifyListeners();
  }

  // ================================================================ Vistas

  /// Un anuncio se mostró en el banner. Se cuenta una vez por campaña y hora.
  void vista(AnuncioEnCirculacion a) {
    final clave = _clave(a.id, a.hora);
    if (!_contadas.add(clave)) return;
    _poner(EventoVista(campana: a.id, hora: a.hora));
  }

  /// Un anuncio se tocó. Se manda enseguida: es lo que atribuye los pedidos.
  void toque(AnuncioEnCirculacion a) {
    final clave = _clave(a.id, a.hora);
    _contadas.add(clave);
    if (_tocadas.add(clave)) {
      _poner(EventoVista(campana: a.id, hora: a.hora, toco: true));
      unawaited(enviarVistas());
    }
  }

  void _poner(EventoVista e) {
    _colaDesde ??= _reloj();
    final clave = _clave(e.campana, e.hora);
    final previo = _cola[clave];
    // Un toque pisa a la vista de la misma hora (el servidor las junta).
    _cola[clave] = EventoVista(
      campana: e.campana,
      hora: e.hora,
      toco: e.toco || (previo?.toco ?? false),
    );
    if (_cola.length >= tamanoLote) unawaited(enviarVistas());
  }

  /// Manda lo que haya en la cola. Si falla por la red, se vuelve a poner
  /// para el próximo intento (con tope: no crece sin fin).
  Future<void> enviarVistas() async {
    if (_enviando || _cola.isEmpty) return;
    _enviando = true;
    final generacion = _generacion;
    final lote = _cola.values.take(
      RepositorioAnunciosCirculacion.maximoPorLote,
    );
    final enviados = lote.toList();
    for (final e in enviados) {
      _cola.remove(_clave(e.campana, e.hora));
    }
    _colaDesde = _cola.isEmpty ? null : _reloj();
    try {
      await repositorio.registrarVistas(enviados).timeout(tope);
    } catch (_) {
      if (generacion == _generacion && !_desechado) {
        for (final e in enviados) {
          if (_cola.length >= 100) break;
          _cola.putIfAbsent(_clave(e.campana, e.hora), () => e);
        }
        _colaDesde ??= _reloj();
      }
    } finally {
      _enviando = false;
    }
  }

  @override
  void dispose() {
    _desechado = true;
    super.dispose();
  }
}
