import 'package:flutter/material.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

class SelectorCantidadProducto extends StatelessWidget {
  const SelectorCantidadProducto({
    required this.cantidad,
    required this.alDisminuir,
    required this.alAumentar,
    super.key,
  });
  final int cantidad;
  final VoidCallback alDisminuir;
  final VoidCallback alAumentar;

  @override
  Widget build(BuildContext context) => Container(
    width: 100,
    height: 44,
    decoration: BoxDecoration(
      color: const Color(0xFFFFF9F1),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      children: [
        Expanded(
          child: IconButton(
            tooltip: 'Disminuir',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: cantidad > 1 ? alDisminuir : null,
            icon: const Icon(
              Icons.remove_rounded,
              size: 20,
              color: ConfiguracionTema.naranjaCoral,
            ),
          ),
        ),
        Text(
          '$cantidad',
          style: const TextStyle(
            color: Colors.black,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        Expanded(
          child: IconButton(
            tooltip: 'Aumentar',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: alAumentar,
            icon: const Icon(
              Icons.add_rounded,
              size: 20,
              color: ConfiguracionTema.naranjaCoral,
            ),
          ),
        ),
      ],
    ),
  );
}
