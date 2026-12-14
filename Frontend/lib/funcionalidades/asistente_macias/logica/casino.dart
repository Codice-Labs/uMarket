/// Lo que comparten todos los juegos del casino de MacIAs.
///
/// Las fichas son de juego: no valen dinero, no se compran ni se cobran.
/// Son las mismas en todas las mesas: lo que se gana en la ruleta se puede
/// apostar en el blackjack.
abstract final class Casino {
  /// Las fichas de regalo: al entrar por primera vez y cada vez que MacIAs
  /// presta porque no queda nada.
  static const fichasIniciales = 1000;

  /// Las fichas del rack, de menor a mayor.
  static const valoresFichas = [10, 50, 100, 500, 1000];
}

/// Cuanto se lleva jugando, entre todas las mesas. Pasado un rato largo,
/// MacIAs invita una vez a descansar, al terminar una ronda (nunca en
/// medio de una mano).
abstract final class SesionCasino {
  /// Desde la primera ronda hasta la invitacion.
  static const rato = Duration(minutes: 45);

  /// Tanto sin jugar ya cuenta como descanso: la sesion empieza de nuevo.
  static const descanso = Duration(minutes: 15);

  static DateTime? _inicio;
  static DateTime? _ultima;
  static bool _invitado = false;

  /// Anota una ronda terminada. Es true una sola vez por sesion: en la
  /// primera ronda que termina despues de [rato].
  static bool tocaPausa([DateTime? ahora]) {
    final t = ahora ?? DateTime.now();
    final ultima = _ultima;
    if (_inicio == null || ultima == null || t.difference(ultima) >= descanso) {
      _inicio = t;
      _invitado = false;
    }
    _ultima = t;
    if (_invitado || t.difference(_inicio!) < rato) return false;
    _invitado = true;
    return true;
  }

  /// Para las pruebas: como recien abierta la app.
  static void reiniciar() {
    _inicio = null;
    _ultima = null;
    _invitado = false;
  }
}
