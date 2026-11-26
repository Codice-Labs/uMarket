import '../../../elementos_compartidos/insignias/insignia_pro.dart';
import '../datos/repositorio_pro.dart';

/// Si la cuenta tiene U market Pro.
///
/// Hoy lo tienen solo los creadores (la tabla `administradores`) y quien se
/// anote a mano en `pro_miembros`. Se pregunta una vez por cuenta y por
/// sesión; si no se pudo saber (sin red), se vuelve a preguntar la próxima
/// vez en lugar de quedarse con un "no" que no era cierto.
abstract final class AccesoPro {
  static Future<bool>? _consulta;
  static String? _cuenta;

  /// Lo último que se supo de la cuenta actual, o nulo si todavía no se
  /// preguntó: sirve para dibujar sin esperar.
  static bool? get ultimo => _cuenta == usuarioActualId() ? _ultimo : null;
  static bool? _ultimo;

  static Future<bool> consultar({
    FuenteDatosPro fuente = const RepositorioPro(),
  }) {
    final cuenta = usuarioActualId();
    if (cuenta == null) return Future.value(false);
    if (_consulta == null || cuenta != _cuenta) {
      _cuenta = cuenta;
      _ultimo = null;
      _consulta = fuente.tengoPro().then((tiene) {
        if (tiene == null) _consulta = null;
        _ultimo = tiene;
        return tiene ?? false;
      });
    }
    return _consulta!;
  }

  /// Para las pruebas.
  static void olvidar() {
    _consulta = null;
    _cuenta = null;
    _ultimo = null;
  }
}
