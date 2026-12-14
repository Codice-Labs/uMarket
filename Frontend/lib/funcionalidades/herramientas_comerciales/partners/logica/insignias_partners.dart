import 'dart:async';

import 'package:flutter/foundation.dart';

import 'errores_partners.dart';

/// Qué locales tienen un Partner vigente, para la insignia pública.
///
/// Igual que `InsigniasPro`: cada tarjeta pregunta por su local con [tiene];
/// lo que se pregunta en un mismo cuadro se junta en UNA consulta
/// (`locales_con_partner`, hasta 500) y la respuesta se guarda unos minutos.
/// Cuando llega, avisa y las insignias se redibujan.
///
/// Mientras no se sabe, dice que no (no hay insignia parpadeando).
class InsigniasPartners extends ChangeNotifier {
  InsigniasPartners({
    required this.consultar,
    DateTime Function()? reloj,
    this.vigencia = const Duration(minutes: 10),
    this.reintentoTrasFallo = const Duration(seconds: 30),
  }) : _reloj = reloj ?? DateTime.now;

  /// Los locales (de los pedidos) que tienen Partner vigente.
  final Future<Set<String>> Function(List<String> localIds) consultar;
  final Duration vigencia;
  final Duration reintentoTrasFallo;
  final DateTime Function() _reloj;

  static const _maximoPorConsulta = 500;

  final _sabidos = <String, ({bool tiene, DateTime hasta})>{};
  final _pendientes = <String>{};
  var _programado = false;
  var _generacion = 0;
  var _desechado = false;

  /// Si el local tiene Partner vigente. Si no se sabe, o el dato venció, lo
  /// pregunta (junto con los demás de este cuadro).
  bool tiene(String? localId) {
    if (localId == null || localId.isEmpty) return false;
    final dato = _sabidos[localId];
    if (dato == null || !_reloj().isBefore(dato.hasta)) {
      _pendientes.add(localId);
      if (!_programado) {
        _programado = true;
        // Al terminar el cuadro: junta todo lo que se pidió mientras tanto.
        scheduleMicrotask(_consultar);
      }
    }
    return dato?.tiene ?? false;
  }

  /// Olvida lo que se sabía de un local (acaba de aceptar o terminar una
  /// colaboración): la próxima vez se vuelve a preguntar.
  void invalidar(String localId) => _sabidos.remove(localId);

  /// Olvida todo (al cambiar de cuenta).
  void limpiar() {
    _generacion++;
    _sabidos.clear();
    _pendientes.clear();
    _programado = false;
  }

  Future<void> _consultar() async {
    _programado = false;
    if (_desechado) return;
    final lote = _pendientes.toList();
    _pendientes.clear();
    if (lote.isEmpty) return;
    final generacion = _generacion;
    var cambio = false;

    for (var i = 0; i < lote.length; i += _maximoPorConsulta) {
      final trozo = lote.sublist(
        i,
        i + _maximoPorConsulta > lote.length
            ? lote.length
            : i + _maximoPorConsulta,
      );
      try {
        final con = await consultar(trozo);
        if (generacion != _generacion || _desechado) return;
        final hasta = _reloj().add(vigencia);
        for (final id in trozo) {
          final tiene = con.contains(id);
          if ((_sabidos[id]?.tiene ?? false) != tiene) cambio = true;
          _sabidos[id] = (tiene: tiene, hasta: hasta);
        }
      } catch (error) {
        if (generacion != _generacion || _desechado) return;
        // Sin la migración nadie tiene insignia, y no tiene caso insistir
        // pronto; sin red se vuelve a intentar un poco después.
        final sinFuncion = traducirErrorPartners(error).codigo == 'PGRST202';
        final hasta = _reloj().add(sinFuncion ? vigencia : reintentoTrasFallo);
        for (final id in trozo) {
          _sabidos[id] = (tiene: _sabidos[id]?.tiene ?? false, hasta: hasta);
        }
      }
    }
    if (cambio) notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    super.dispose();
  }
}
