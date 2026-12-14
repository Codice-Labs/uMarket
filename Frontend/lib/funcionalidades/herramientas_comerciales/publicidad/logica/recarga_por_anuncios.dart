import 'package:flutter/foundation.dart';

import '../../../notificaciones/modelos/notificacion.dart';

/// Vigila los avisos de la app y dice cuándo llegó uno nuevo de un anuncio
/// (`anuncio_proximo`, `anuncio_inicio`, `anuncio_resultados`): entonces lo
/// que ya se cargó de Publicidad está viejo y hay que volver a leerlo.
///
/// Cada aviso cuenta una sola vez, aunque la lista se reemplace entera (que
/// es lo que hace la campana al refrescar o marcar leídos). Los avisos de
/// vista previa (`sim:`) no cuentan: no vienen del servidor.
class RecargaPorAnuncios {
  RecargaPorAnuncios({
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

  /// Llegó al menos un aviso nuevo de un anuncio.
  final void Function() alLlegar;

  final _vistos = <String>{};

  static bool esDeAnuncio(Notificacion n) => n.tipo.startsWith('anuncio_');

  void _alCambiar() {
    var nuevo = false;
    for (final n in leer()) {
      if (!esDeAnuncio(n) || n.esSimulada) continue;
      if (_vistos.add(n.id)) nuevo = true;
    }
    if (nuevo) alLlegar();
  }

  /// Olvida lo visto (al cambiar de cuenta).
  void limpiar() => _vistos.clear();

  void dispose() => avisos.removeListener(_alCambiar);
}
