import 'package:flutter/foundation.dart';

import '../../../notificaciones/modelos/notificacion.dart';

/// Vigila los avisos de la app y dice cuándo llegó uno nuevo de Partners
/// (invitación, respuesta, jornada, mensaje): entonces lo que ya se cargó de
/// Partners está viejo y hay que volver a leerlo.
///
/// Cada aviso cuenta una sola vez, aunque la lista se reemplace entera (que
/// es lo que hace la campana al refrescar o marcar leídos). Los avisos de
/// vista previa (`sim:`) no cuentan: no vienen del servidor.
class RecargaPorAvisos {
  RecargaPorAvisos({
    required this.avisos,
    required this.leer,
    required this.alLlegar,
  }) {
    avisos.addListener(_alCambiar);
  }

  /// Lo que cambia cuando cambia la lista de avisos.
  final Listenable avisos;

  /// La lista de avisos de ahora.
  final Iterable<Notificacion> Function() leer;

  /// Llegó al menos un aviso nuevo de Partners; [hayMensaje] si alguno es un
  /// mensaje de chat.
  final void Function({required bool hayMensaje}) alLlegar;

  final _vistos = <String>{};

  void _alCambiar() {
    var nuevo = false;
    var mensaje = false;
    for (final n in leer()) {
      if (!n.esDePartners || n.esSimulada) continue;
      if (_vistos.add(n.id)) {
        nuevo = true;
        mensaje = mensaje || n.tipo == 'partners_mensaje';
      }
    }
    if (nuevo) alLlegar(hayMensaje: mensaje);
  }

  /// Olvida lo visto (al cambiar de cuenta).
  void limpiar() => _vistos.clear();

  void dispose() => avisos.removeListener(_alCambiar);
}
