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
          backgroundColor: ConfiguracionTema.azulNoche,
          disabledBackgroundColor: ConfiguracionTema.azulNoche,
          disabledForegroundColor: Colors.white,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          elevation: 0,
        ),
        child: const Text(
          'Publicar ahora',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );
}
