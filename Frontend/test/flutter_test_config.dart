import 'dart:async';

import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/partners_compartido.dart';

/// Se corre antes de cada archivo de pruebas.
///
/// La app de verdad usa el servidor para Partners; las pruebas que dibujan
/// tarjetas de locales o la pestaña sin darle una fuente propia no tienen
/// servidor, así que parten de la simulación. Las que prueban el cliente real
/// ponen el suyo con `PartnersCompartido.fuente`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  PartnersCompartido.usarSimulacion();
  await testMain();
}
