import 'package:flutter/material.dart';

import '../../../notificaciones/modelos/notificacion.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_publicidad.dart';
import '../logica/errores_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import '../publicidad_compartida.dart';
import 'pantalla_detalle_campana.dart';

/// Busca la campaña de un aviso `anuncio_*` y la devuelve, o null si ya no
/// existe (más de 30 días, o no es de esta cuenta).
///
/// Vuelve a pedir los datos si hace falta: el aviso pudo llegar con la
/// pantalla de Publicidad cerrada, o después de que la campaña cambiara.
/// Lanza `FalloPublicidad` si no se pudo consultar (sin red, sesión vencida).
Future<Campana?> resolverCampanaDeAviso(
  FuentePublicidad fuente,
  Notificacion aviso,
) async {
  final id = aviso.campanaId;
  if (id == null) return null;
  await fuente.asegurarCarga();
  final error = fuente.error;
  var c = fuente.campana(id);
  if (c == null && error == null) {
    // Puede ser una campaña nueva: se vuelve a leer una vez.
    await fuente.cargar();
    c = fuente.campana(id);
  }
  if (c == null && fuente.error != null) {
    throw fuente.error is FalloPublicidad
        ? fuente.error! as FalloPublicidad
        : FalloPublicidad(traducirErrorPublicidad(fuente.error!));
  }
  return c;
}

/// Abre el detalle de la campaña de un aviso de Publicidad. Un aviso sin
/// campaña (antiguo) o con una campaña que ya no está lo dice en vez de
/// quedarse callado.
Future<void> abrirAvisoPublicidad(
  BuildContext context,
  Notificacion aviso, {
  FuentePublicidad? fuente,
}) async {
  final f = fuente ?? PublicidadCompartida.controlador;
  final Campana? campana;
  try {
    campana = await resolverCampanaDeAviso(f, aviso);
  } catch (error) {
    if (context.mounted) {
      mostrarAviso(context, traducirErrorPublicidad(error).texto);
    }
    return;
  }
  if (!context.mounted) return;
  if (campana == null) {
    mostrarAviso(context, 'Esto ya no está disponible.');
    return;
  }
  await Navigator.of(
    context,
  ).push(PantallaDetalleCampana.ruta(controlador: f, id: campana.id));
}
