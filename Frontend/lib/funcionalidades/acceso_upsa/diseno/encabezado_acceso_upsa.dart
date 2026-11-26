import 'package:flutter/material.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Presenta el mensaje principal con la jerarquía minimalista del acceso.
class EncabezadoAccesoUpsa extends StatelessWidget {
  const EncabezadoAccesoUpsa({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          'Tu campus.\nTodo más cerca.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            color: context.colorTexto,
            fontSize: 32,
            height: 1.08,
            fontWeight: FontWeight.w900,
            letterSpacing: -1.1,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Compra, vende y encuentra lo que necesitas dentro de la comunidad UPSA.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: context.colorTextoSuave,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}
