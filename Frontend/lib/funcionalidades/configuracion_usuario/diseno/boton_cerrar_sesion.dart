import 'package:flutter/material.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Devuelve al acceso y elimina la navegación principal del historial.
class BotonCerrarSesion extends StatelessWidget {
  const BotonCerrarSesion({required this.alPresionar, super.key});
  final VoidCallback alPresionar;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 54,
    child: FilledButton.icon(
      onPressed: alPresionar,
      // Blanco con borde negro en claro; en oscuro, lo mismo con el
      // grafito y el crema del tema.
      style: FilledButton.styleFrom(
        backgroundColor: context.segunTema(
          Colors.white,
          ConfiguracionTema.fondoOscuro,
        ),
        foregroundColor: context.segunTema(
          Colors.black,
          ConfiguracionTema.crema,
        ),
        side: BorderSide(
          color: context.segunTema(Colors.black, ConfiguracionTema.crema),
          width: 1.5,
        ),
        shape: const StadiumBorder(),
      ),
      icon: const Icon(Icons.logout_rounded),
      label: const Text(
        'Cerrar sesión',
        style: TextStyle(fontWeight: FontWeight.w900),
      ),
    ),
  );
}
