import 'dart:math';

/// Un uuid v4 para identificar un intento de programar (`p_clave`): repetir
/// la misma clave no cobra dos veces. Usa un generador seguro.
String uuidV4([Random? azar]) {
  final r = azar ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40; // versión 4
  b[8] = (b[8] & 0x3f) | 0x80; // variante RFC 4122
  String hex(int desde, int hasta) => [
    for (var i = desde; i < hasta; i++) b[i].toRadixString(16).padLeft(2, '0'),
  ].join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}
