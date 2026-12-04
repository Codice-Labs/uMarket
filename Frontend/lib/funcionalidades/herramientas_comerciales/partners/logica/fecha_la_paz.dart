/// Las fechas de Partners viven en la hora de Bolivia (UTC-4, sin horario de
/// verano), igual que el servidor (`partners_hoy`).
///
/// Una columna `date` viaja como 'YYYY-MM-DD'. Nunca se manda con
/// `toUtc().toIso8601String()`: a las 22:00 de Bolivia ya es "mañana" en UTC y
/// la fecha correría un día.
abstract final class FechaLaPaz {
  static const _desfase = Duration(hours: 4);

  /// El día de hoy en Bolivia (sin hora) a partir de un instante cualquiera.
  static DateTime hoy(DateTime ahora) {
    final enLaPaz = ahora.toUtc().subtract(_desfase);
    return DateTime(enLaPaz.year, enLaPaz.month, enLaPaz.day);
  }

  /// '2026-12-03' para una fecha (sin hora). Se arma a mano con año, mes y
  /// día del propio objeto.
  static String paraServidor(DateTime fecha) =>
      '${fecha.year.toString().padLeft(4, '0')}-'
      '${fecha.month.toString().padLeft(2, '0')}-'
      '${fecha.day.toString().padLeft(2, '0')}';

  /// Lee un 'YYYY-MM-DD' (o un timestamp que empieza así) como día sin hora.
  static DateTime desdeServidor(Object? valor) {
    final texto = '$valor';
    final partes = texto.substring(0, 10).split('-');
    return DateTime(
      int.parse(partes[0]),
      int.parse(partes[1]),
      int.parse(partes[2]),
    );
  }

  /// Un `timestamptz` del servidor, en la hora del teléfono.
  static DateTime momento(Object? valor) => DateTime.parse('$valor').toLocal();
}
