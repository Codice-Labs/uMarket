import 'dart:async';

import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/partners_compartido.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/anuncios_circulacion_compartido.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/publicidad_compartida.dart';

/// Se corre antes de cada archivo de pruebas.
///
/// La app de verdad usa el servidor para Partners; las pruebas que dibujan
/// tarjetas de locales o la pestaña sin darle una fuente propia no tienen
/// servidor, así que parten de la simulación. Las que prueban el cliente real
/// ponen el suyo con `PartnersCompartido.fuente` (y `PublicidadCompartida.fuente`
/// para Publicidad, que también parte de la simulación).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  PartnersCompartido.usarSimulacion();
  PublicidadCompartida.usarSimulacion();
  AnunciosCirculacionCompartido.usarVacio();
  await testMain();
}
