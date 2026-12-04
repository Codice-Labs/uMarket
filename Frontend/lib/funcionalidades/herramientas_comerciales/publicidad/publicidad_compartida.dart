import 'package:flutter/material.dart';

import 'datos/repositorio_publicidad_simulado.dart';
import 'logica/controlador_publicidad.dart';
import 'pantalla/pantalla_detalle_campana.dart';

/// Un solo estado de Publicidad para toda la sesión: lo comparten la
/// pantalla, Mis finanzas y los avisos (que pueden abrir una campaña aunque
/// la pantalla ya se haya cerrado). Se crea la primera vez que se usa.
abstract final class PublicidadCompartida {
  static ControladorPublicidad? _instancia;

  static ControladorPublicidad get controlador =>
      _instancia ??= ControladorPublicidad(
        RepositorioPublicidadSimulado(),
        // Una revisión cada medio minuto alcanza para avisar a tiempo.
        revisarCada: const Duration(seconds: 30),
        abrirCampana: (context, id) => Navigator.of(
          context,
        ).push(PantallaDetalleCampana.ruta(controlador: _instancia!, id: id)),
      )..asegurarCarga();
}
