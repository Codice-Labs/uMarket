/// La hora de Publicidad: la de Bolivia (UTC-4 todo el año, sin horario de
/// verano), igual que el servidor (`publicidad_hoy` y `publicidad_hora`).
///
/// `Campana.inicioDe` arma fechas con la hora de pared del local (un
/// `DateTime` local, por ejemplo 11:00). Para compararlas, [ahora] devuelve la
/// hora de pared de Bolivia como `DateTime` local, sin importar en qué zona
/// esté el teléfono. Además se corrige con el desfase entre el reloj del
/// teléfono y el del servidor ([sincronizar]), así un teléfono con la hora
/// mal puesta no adelanta ni atrasa los estados.
class RelojPublicidad {
  RelojPublicidad({DateTime Function()? reloj})
    : _reloj = reloj ?? DateTime.now;

  static const _utcBolivia = Duration(hours: 4);

  final DateTime Function() _reloj;

  /// Lo que el servidor va adelante (o atrás) del teléfono.
  Duration _desfase = Duration.zero;

  Duration get desfase => _desfase;

  /// La hora de pared de Bolivia, como `DateTime` local, de un instante.
  static DateTime paredLaPaz(DateTime instante) {
    final p = instante.toUtc().subtract(_utcBolivia);
    return DateTime(
      p.year,
      p.month,
      p.day,
      p.hour,
      p.minute,
      p.second,
      p.millisecond,
    );
  }

  /// Aprende el desfase con la hora que dio el servidor en `estado.ahora`.
  void sincronizar(DateTime ahoraServidor) {
    _desfase = ahoraServidor.toUtc().difference(_reloj().toUtc());
  }

  /// Ahora, en la hora de pared de Bolivia, corregida con el servidor.
  DateTime ahora() => paredLaPaz(_reloj().toUtc().add(_desfase));

  /// Olvida el desfase (al cambiar de cuenta).
  void limpiar() => _desfase = Duration.zero;
}
