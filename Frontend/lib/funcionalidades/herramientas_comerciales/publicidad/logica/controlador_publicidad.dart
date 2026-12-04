import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../comun/avisos_comerciales.dart';
import '../datos/repositorio_publicidad.dart';
import '../modelos/modelos_publicidad.dart';

/// El estado de Publicidad: saldo, campañas y movimientos, en memoria.
///
/// Los avisos (por empezar, empezó, resultados) salen por las
/// notificaciones generales y llevan una sola clave por campaña: cada uno
/// reemplaza al anterior, así nunca se acumulan repetidos.
class ControladorPublicidad extends ChangeNotifier {
  ControladorPublicidad(
    this.repositorio, {
    this.avisador = const AvisadorNotificaciones(),
    this.abrirCampana,
    Duration? revisarCada,
  }) {
    if (revisarCada != null) {
      _revision = Timer.periodic(revisarCada, (_) => revisarEstados());
    }
  }

  final RepositorioPublicidad repositorio;
  final AvisadorComercial avisador;

  /// Abre el detalle de una campaña desde un aviso.
  final void Function(BuildContext context, String id)? abrirCampana;

  bool cargando = true;
  Object? error;
  int saldo = 0;

  /// Se conservan aunque hoy no tengan pantalla propia.
  List<MovimientoCredito> movimientos = [];
  List<Campana> _campanas = [];
  Timer? _revision;
  var _desechado = false;
  var _siguienteId = 100;
  Future<void>? _carga;

  /// Lo último que se avisó de cada campaña, para no repetirlo.
  final _avisado = <String, String>{};

  /// Carga una sola vez aunque varias pantallas lo pidan.
  Future<void> asegurarCarga() => _carga ??= cargar();

  Future<void> cargar() async {
    cargando = true;
    _avisar();
    try {
      final estado = await repositorio.cargar();
      saldo = estado.saldo;
      _campanas = estado.campanas;
      movimientos = estado.movimientos;
      error = null;
      // Lo que ya estaba en curso al abrir no se avisa de nuevo.
      final ahora = repositorio.ahora();
      for (final c in _campanas) {
        _avisado[c.id] = _momento(c, ahora);
      }
    } catch (e) {
      error = e;
    }
    cargando = false;
    _avisar();
  }

  // ------------------------------------------------------------ Lecturas

  /// Pendientes y activas, juntas: primero lo que circula, después por la
  /// próxima hora.
  List<Campana> misAnuncios([DateTime? ahora]) {
    final t = ahora ?? repositorio.ahora();
    int orden(Campana c) => switch (c.estadoEn(t)) {
      EstadoCampana.circulando => 0,
      EstadoCampana.esperando => 1,
      EstadoCampana.pausada => 2,
      EstadoCampana.finalizada => 3,
    };
    return [
      for (final c in _campanas)
        if (c.estadoEn(t) != EstadoCampana.finalizada) c,
    ]..sort((a, b) {
      final porEstado = orden(a).compareTo(orden(b));
      if (porEstado != 0) return porEstado;
      return (a.proximaFranja(t) ?? 99).compareTo(b.proximaFranja(t) ?? 99);
    });
  }

  /// Para Mis finanzas, donde se ven los resultados.
  List<Campana> get finalizadas {
    final t = repositorio.ahora();
    return [
      for (final c in _campanas)
        if (c.estadoEn(t) == EstadoCampana.finalizada) c,
    ];
  }

  Campana? campana(String id) {
    for (final c in _campanas) {
      if (c.id == id) return c;
    }
    return null;
  }

  // ------------------------------------------------------------ Acciones

  /// Recarga de mentira: suma los créditos sin cobrar nada.
  void recargarSimulado(PaqueteCreditos paquete) {
    saldo += paquete.total;
    movimientos = [
      MovimientoCredito(
        concepto: 'Recarga de ${paquete.creditos} créditos (simulada)',
        cantidad: paquete.total,
        fecha: repositorio.ahora(),
      ),
      ...movimientos,
    ];
    _avisar();
  }

  int costoDe(int horas) => TarifasPublicidad.costo(horas);

  /// Cuántas horas se pueden contratar hoy para ese destino.
  List<int> horasLibres(BorradorCampana b) =>
      repositorio.horasLibresHoy(producto: b.destino.producto);

  /// Smart Timing: elige las horas del borrador. Si hoy no alcanzan, baja
  /// las horas a las que sí se pueden entregar: nunca se cobra de más.
  void asignarHoras(BorradorCampana b) {
    final libres = horasLibres(b);
    if (b.horas > libres.length) b.horas = libres.length;
    b.franjas = b.clasificacion == null
        ? const []
        : repositorio.mejoresHoras(
            clasificacion: b.clasificacion!,
            libres: libres,
            cantidad: b.horas,
          );
    if (b.franjas.length < b.horas) b.horas = b.franjas.length;
  }

  /// Programa la campaña del borrador. Devuelve null si falta algo, si
  /// alguna hora ya no está libre o si no alcanza el saldo.
  Campana? programar(BorradorCampana b, {required String nombre}) {
    final contenido = b.contenido;
    final clasificacion = b.clasificacion;
    final costo = costoDe(b.horas);
    final libres = horasLibres(b).toSet();
    final horas = [for (final f in b.franjas) f.hora]..sort();
    if (contenido == null ||
        clasificacion == null ||
        b.anunciado.trim().isEmpty ||
        !b.destino.completo ||
        horas.isEmpty ||
        horas.length != b.horas ||
        !horas.every(libres.contains) ||
        costo > saldo) {
      return null;
    }
    final t = repositorio.ahora();
    final campana = Campana(
      id: 'n${_siguienteId++}',
      nombre: nombre,
      contenido: contenido,
      anunciado: b.anunciado.trim(),
      clasificacion: clasificacion,
      destino: b.destino,
      dia: DateTime(t.year, t.month, t.day),
      franjas: horas,
      costo: costo,
    );
    saldo -= costo;
    _campanas = [campana, ..._campanas];
    movimientos = [
      MovimientoCredito(
        concepto: 'Campaña «$nombre»',
        cantidad: -costo,
        fecha: t,
      ),
      ...movimientos,
    ];
    _avisado[campana.id] = _momento(campana, t);
    _avisarCampana(
      campana,
      tipo: 'anuncio_proximo',
      titulo: 'Anuncio programado',
      cuerpo:
          '«$nombre» empieza hoy a las '
          '${_hora(horas.first)}.',
    );
    _avisar();
    return campana;
  }

  void pausar(String id) => _cambiarPausa(id, true);
  void reanudar(String id) => _cambiarPausa(id, false);

  void _cambiarPausa(String id, bool pausada) {
    final actual = campana(id);
    if (actual == null || actual.pausada == pausada) return;
    _campanas = [
      for (final c in _campanas) c.id == id ? c.conPausa(pausada) : c,
    ];
    _avisar();
  }

  /// Revisa si alguna campaña empezó, está por empezar o terminó, y avisa
  /// una vez por cada cambio. Barato: solo compara horas en memoria.
  void revisarEstados([DateTime? ahora]) {
    final t = ahora ?? repositorio.ahora();
    for (final c in _campanas) {
      final momento = _momento(c, t);
      if (_avisado[c.id] == momento) continue;
      _avisado[c.id] = momento;
      final nombre = c.nombre;
      switch (momento.split(':').first) {
        case 'pronto':
          _avisarCampana(
            c,
            tipo: 'anuncio_proximo',
            titulo: 'Tu anuncio empieza pronto',
            cuerpo: '«$nombre» circula a las ${_hora(c.proximaFranja(t)!)}.',
          );
        case 'circula':
          _avisarCampana(
            c,
            tipo: 'anuncio_inicio',
            titulo: 'Tu anuncio está circulando',
            cuerpo:
                '«$nombre» se muestra hasta las '
                '${_hora(c.franjaActual(t)! + 1)}.',
          );
        case 'fin':
          _avisarCampana(
            c,
            tipo: 'anuncio_resultados',
            titulo: 'Resultados de tu anuncio',
            cuerpo: '«$nombre» terminó. Mira cómo le fue en Mis finanzas.',
          );
      }
    }
    _avisar();
  }

  /// En qué punto está una campaña, en una palabra y su hora.
  static String _momento(Campana c, DateTime t) {
    switch (c.estadoEn(t)) {
      case EstadoCampana.finalizada:
        return 'fin';
      case EstadoCampana.circulando:
        return 'circula:${c.franjaActual(t)}';
      case EstadoCampana.pausada:
        return 'pausa';
      case EstadoCampana.esperando:
        final proxima = c.proximaFranja(t);
        if (proxima != null &&
            c.inicioDe(proxima).difference(t) <= const Duration(minutes: 15)) {
          return 'pronto:$proxima';
        }
        return 'espera';
    }
  }

  void _avisarCampana(
    Campana c, {
    required String tipo,
    required String titulo,
    required String cuerpo,
  }) => avisador.avisar(
    clave: 'anuncio:${c.id}',
    tipo: tipo,
    titulo: titulo,
    cuerpo: cuerpo,
    abrir: (context) => abrirCampana?.call(context, c.id),
  );

  static String _hora(int h) => '${h.toString().padLeft(2, '0')}:00';

  void _avisar() {
    if (!_desechado) notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    _revision?.cancel();
    super.dispose();
  }
}
