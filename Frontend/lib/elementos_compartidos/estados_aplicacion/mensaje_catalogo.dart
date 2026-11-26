import 'package:flutter/material.dart';
import '../../configuracion_aplicacion/configuracion_tema.dart';

/// Aviso con reintento para cuando una carga del backend falla.
///
/// Antes estos fallos dejaban la pantalla en blanco sin explicacion.
class MensajeCatalogo extends StatelessWidget {
  const MensajeCatalogo({
    required this.mensaje,
    required this.alReintentar,
    this.icono = Icons.cloud_off_rounded,
    super.key,
  });

  final String mensaje;
  final VoidCallback alReintentar;
  final IconData icono;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
    child: Column(
      children: [
        Icon(icono, size: 46, color: const Color(0xFFBBBCA7)),
        const SizedBox(height: 14),
        Text(
          mensaje,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.colorTextoSuave, height: 1.4),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: alReintentar,
          style: OutlinedButton.styleFrom(
            foregroundColor: context.colorTexto,
            side: BorderSide(color: context.colorTextoSuave, width: 1.4),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          ),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text(
            'Reintentar',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}
