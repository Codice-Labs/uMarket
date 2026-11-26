import 'dart:ui' show Color;

import 'package:web/web.dart' as web;

import 'configuracion_tema.dart';

/// Instalada como PWA, la franja de la barra de estado toma su color de la
/// etiqueta `theme-color`. Si queda fija, se ve una banda de otro color
/// arriba y la app parece recortada; aqui se hace seguir al tema activo.
void sincronizarBarraDelSistema({required bool oscuro}) {
  final color = _aHex(
    oscuro ? ConfiguracionTema.fondoOscuro : ConfiguracionTema.fondo,
  );

  // NodeList no es iterable en Dart: se recorre por indice.
  final etiquetas = web.document.querySelectorAll('meta[name="theme-color"]');
  for (var i = 0; i < etiquetas.length; i++) {
    (etiquetas.item(i) as web.Element?)?.setAttribute('content', color);
  }

  // iOS toma el color que rodea la barra de estado de la capa HTML real,
  // no del Scaffold de Flutter. Mantener estas superficies sincronizadas
  // evita la franja clara/gris al usar el tema oscuro.
  if (web.document.documentElement case final web.HTMLElement raiz) {
    raiz.style.setProperty('--app-background', color);
    raiz.style.backgroundColor = color;
  }
  web.document.body?.style.backgroundColor = color;

  final vistaFlutter = web.document.querySelector('flutter-view');
  if (vistaFlutter case final web.HTMLElement vista) {
    vista.style.backgroundColor = color;
  }
}

String _aHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
