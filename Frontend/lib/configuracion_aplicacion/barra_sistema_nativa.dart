import 'package:flutter/services.dart';

import 'configuracion_tema.dart';

/// En Android la barra de abajo toma el fondo del tema, con iconos que se
/// lean encima. La de arriba la decide cada pantalla (ver appBarTheme).
void sincronizarBarraDelSistema({required bool oscuro}) {
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      systemNavigationBarColor: oscuro
          ? ConfiguracionTema.fondoOscuro
          : ConfiguracionTema.fondo,
      systemNavigationBarIconBrightness: oscuro
          ? Brightness.light
          : Brightness.dark,
    ),
  );
}
