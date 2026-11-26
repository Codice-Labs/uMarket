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
    width: 132,
    height: 48,
    decoration: BoxDecoration(
      color: context.colorTarjeta(Colors.white),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: context.segunTema(
          const Color(0xFFE1E1E1),
          ConfiguracionTema.superficieOscuraAlta,
        ),
      ),
    ),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: alDisminuir,
            borderRadius: BorderRadius.circular(24),
            child: Icon(Icons.remove_rounded, color: context.colorTexto),
          ),
        ),
        Text(
          '$cantidad',
          style: TextStyle(
            color: context.colorTexto,
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Material(
              color: context.colorPrincipal,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: alAumentar,
                customBorder: const CircleBorder(),
                child: Icon(
                  Icons.add_rounded,
                  color: context.segunTema(
                    Colors.white,
                    ConfiguracionTema.sobrePrincipalOscuro,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
