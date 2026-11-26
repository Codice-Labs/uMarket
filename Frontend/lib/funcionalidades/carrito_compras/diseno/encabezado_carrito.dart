import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';

class EncabezadoCarrito extends StatelessWidget {
  const EncabezadoCarrito({required this.alCerrar, super.key});

  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Text(
          'Detalle del carrito',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: context.colorTexto,
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            tooltip: 'Cerrar',
            onPressed: alCerrar,
            style: IconButton.styleFrom(
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest,
              foregroundColor: context.colorTexto,
            ),
            icon: const Icon(Icons.close_rounded, size: 22),
          ),
        ),
      ],
    ),
  );
}
