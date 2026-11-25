import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../configuracion_aplicacion/modo_local.dart';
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

  static Future<bool> consultar({
    FuenteDatosPro fuente = const RepositorioPro(),
  }) {
    if (ModoLocal.activo) return Future.value(false);
    final cuenta = Supabase.instance.client.auth.currentUser?.id;
    if (cuenta == null) return Future.value(false);
    if (_consulta == null || cuenta != _cuenta) {
      _cuenta = cuenta;
      _consulta = fuente.tengoPro().then((tiene) {
        if (tiene == null) _consulta = null;
        return tiene ?? false;
      });
    }
    return _consulta!;
  }

  /// Para las pruebas.
  static void olvidar() {
    _consulta = null;
    _cuenta = null;
  }
}
