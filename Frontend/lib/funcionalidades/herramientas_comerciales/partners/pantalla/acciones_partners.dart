import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../comun/componentes_comerciales.dart';
import '../logica/errores_partners.dart';
import '../modelos/problema_partners.dart';

/// Corre una acción de Partners y le dice a la persona cómo salió.
///
/// La acción devuelve null si se hizo, o el [ProblemaAcuerdo] conocido (choca,
/// venció...). Un fallo del camino (sin red, sesión vencida) llega como
/// `FalloPartners`: aquí se atrapa y se muestra su mensaje en español. Nada
/// se muestra si la pantalla ya no está ([BuildContext.mounted]).
///
/// Devuelve true solo si la acción se hizo.
///
/// Con [alFallar] el mensaje de error se entrega ahí en vez de a un aviso: lo
/// usan las hojas, donde el aviso quedaría tapado por la propia hoja.
Future<bool> accionPartners(
  BuildContext context,
  FutureOr<ProblemaAcuerdo?> Function() accion, {
  String? exito,
  void Function(String mensaje)? alFallar,
}) async {
  String? mensaje;
  try {
    final problema = await accion();
    if (problema != null) mensaje = problema.texto;
  } catch (error) {
    mensaje = traducirErrorPartners(error).texto;
  }
  if (!context.mounted) return mensaje == null;
  if (mensaje != null) {
    if (alFallar != null) {
      alFallar(mensaje);
    } else {
      mostrarAviso(context, mensaje);
    }
    return false;
  }
  if (exito != null) mostrarAviso(context, exito);
  return true;
}
