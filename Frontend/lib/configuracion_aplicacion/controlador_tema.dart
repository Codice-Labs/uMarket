import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'barra_sistema.dart';

/// Preferencia de tema del usuario, recordada entre sesiones.
///
/// Se guarda en el dispositivo y no en el servidor: es una preferencia de
/// esta pantalla, no un dato de la cuenta, y asi se aplica antes de que
/// termine de cargar el perfil (sin parpadeo de claro a oscuro).
class ControladorTema extends ChangeNotifier {
  ControladorTema._();

  static final ControladorTema instancia = ControladorTema._();

  static const _clave = 'tema_oscuro';

  ThemeMode modo = ThemeMode.light;

  bool get esOscuro => modo == ThemeMode.dark;

  Future<void> cargar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      modo = (prefs.getBool(_clave) ?? false)
          ? ThemeMode.dark
          : ThemeMode.light;
    } catch (_) {
      // Sin preferencias guardadas (o sin poder leerlas) queda el claro.
    }
    _sincronizar();
    notifyListeners();
  }

  Future<void> cambiar({required bool oscuro}) async {
    modo = oscuro ? ThemeMode.dark : ThemeMode.light;
    _sincronizar();
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_clave, oscuro);
  }

  void _sincronizar() {
    try {
      sincronizarBarraDelSistema(oscuro: esOscuro);
    } catch (_) {
      // Es un adorno: si el sistema no responde, la app sigue igual.
    }
  }
}
