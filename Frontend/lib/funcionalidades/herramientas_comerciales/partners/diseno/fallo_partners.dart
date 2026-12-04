import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../comun/componentes_comerciales.dart';
import '../logica/errores_partners.dart';

/// El motivo en español de un fallo de carga.
String textoDeFalloPartners(Object? error) => switch (error) {
  FalloPartners(:final mensaje) => mensaje,
  _ => 'No se pudieron cargar los datos.',
};

/// Lo que se muestra cuando no se pudieron cargar los datos de Partners:
/// el motivo en español y "Reintentar". Mismo aspecto que el panel de fallo
/// de las demás herramientas comerciales.
class FalloPartnersPanel extends StatelessWidget {
  const FalloPartnersPanel({required this.alReintentar, this.error, super.key});

  /// Lo que falló (un `FalloPartners` trae su mensaje); sin él, el genérico.
  final Object? error;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) => PanelComercial(
    child: Semantics(
      liveRegion: true,
      child: Column(
        children: [
          Text(
            textoDeFalloPartners(error),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.colorTexto,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: alReintentar,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(120, 48),
              foregroundColor: context.colorTexto,
            ),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );
}
