import 'package:flutter/material.dart';

import '../../../elementos_compartidos/campos_aplicacion/campo_busqueda.dart';
import '../../asistente_macias/pantalla/pantalla_chat_macias.dart';

/// Especializa el buscador compartido para el marketplace.
class BarraBusquedaMarketplace extends StatelessWidget {
  const BarraBusquedaMarketplace({
    required this.alCambiar,
    this.compactProgress = 0,
    this.altura,
    this.estiloReferencia = false,
    this.sugerenciasAnimadas = false,
    super.key,
  });
  final ValueChanged<String> alCambiar;
  final double compactProgress;
  final double? altura;
  final bool estiloReferencia;
  final bool sugerenciasAnimadas;

  @override
  Widget build(BuildContext context) => CampoBusqueda(
    alCambiar: alCambiar,
    texto: estiloReferencia ? 'Search' : 'Buscar locales, productos o personas',
    iconoIzquierda: estiloReferencia,
    compactProgress: compactProgress,
    altura: altura,
    colorFondo: Colors.white,
    sugerenciasAnimadas: sugerenciasAnimadas,
    trailing: estiloReferencia
        ? Padding(
            padding: const EdgeInsets.only(right: 6),
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PantallaChatMacias(
                    saludoDesdeBuscador: 'Dime, ¿de qué tienes deseo hoy?',
                  ),
                ),
              ),
              borderRadius: BorderRadius.circular(18),
              child: Image.asset(
                'assets/animations/burbuja_transparente.webp',
                width: 39,
                height: 39,
                fit: BoxFit.contain,
                gaplessPlayback: true,
              ),
            ),
          )
        : null,
  );
}
