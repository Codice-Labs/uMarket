import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../elementos_compartidos/estados_aplicacion/indicador_carga.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../mi_local/logica/controlador_mi_local.dart';
import '../diseno/formulario_publicacion.dart';
import '../logica/controlador_publicacion.dart';

/// Publicacion directa: no exige tener un local formal.
///
/// Si el estudiante no tiene local, al publicar se crea por detras un
/// espacio personal que hace de contenedor. "Abrir tu local" vive en la
/// seccion Locales, para quien quiera una vitrina formal.
class PantallaPublicarProducto extends StatefulWidget {
  const PantallaPublicarProducto({
    required this.miLocal,
    required this.imagenesIniciales,
    required this.loteImagenes,
    super.key,
  });

  final ControladorMiLocal miLocal;
  final List<String> imagenesIniciales;
  final int loteImagenes;

  @override
  State<PantallaPublicarProducto> createState() =>
      _PantallaPublicarProductoState();
}

class _PantallaPublicarProductoState extends State<PantallaPublicarProducto> {
  final controlador = ControladorPublicacion();

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.miLocal,
    builder: (context, _) => SingleChildScrollView(
      // Arriba queda el asa de la hoja. Abajo, solo lo justo para despejar
      // la barra de inicio del sistema: el espacio debajo de "Publicar
      // ahora" era un hueco vacio. Con el teclado abierto esa barra no
      // cuenta (paddingOf ya la descuenta).
      padding: EdgeInsets.fromLTRB(
        14,
        6,
        14,
        math.max(16, MediaQuery.paddingOf(context).bottom),
      ),
      child: ContenidoCentrado(
        anchoMaximo: 720,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.miLocal.cargando)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: IndicadorCarga(tamanio: 140)),
              )
            else ...[
              FormularioPublicacion(
                controlador: controlador,
                miLocal: widget.miLocal,
                imagenesIniciales: widget.imagenesIniciales,
                loteImagenes: widget.loteImagenes,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
