import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Envía la publicación. Se deshabilita pasando `null` mientras se guarda.
class BotonConfirmarPublicacion extends StatelessWidget {
  const BotonConfirmarPublicacion({required this.alPresionar, super.key});
  final VoidCallback? alPresionar;
  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: const Duration(milliseconds: 200),
    opacity: alPresionar == null ? .65 : 1,
    child: SizedBox(
      width: double.infinity,
      height: 64,
      child: FilledButton(
        onPressed: alPresionar,
        style: FilledButton.styleFrom(
          backgroundColor: context.colorPrincipal,
          disabledBackgroundColor: const Color(0xFFE6E1D5),
          disabledForegroundColor: const Color(0xFF848381),
          foregroundColor: context.colorSobrePrincipal,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          elevation: 5,
          shadowColor: const Color(0x66474646),
        ),
        child: const Row(
          children: [
            Expanded(
              child: Text(
                'Publicar ahora',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
            ),
            Icon(Icons.arrow_forward_rounded),
          ],
        ),
      ),
    ),
  );
}
