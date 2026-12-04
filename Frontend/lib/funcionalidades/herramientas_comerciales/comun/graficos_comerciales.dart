import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Barras con una etiqueta debajo de cada una. La más alta va en [color];
/// las demás en un tono suave, para que el pico se lea de un vistazo. Si se
/// pasa [comparacion], cada barra lleva detrás una sombra con ese valor (la
/// semana anterior, por ejemplo).
///
/// Un solo `CustomPaint` en un `RepaintBoundary`: crece una vez al aparecer
/// y no vuelve a pintarse mientras no cambien los datos.
class GraficoBarras extends StatelessWidget {
  const GraficoBarras({
    required this.valores,
    required this.etiquetas,
    required this.color,
    required this.descripcion,
    this.comparacion,
    this.alto = 150,
    super.key,
  }) : assert(valores.length == etiquetas.length);

  final List<double> valores;
  final List<String> etiquetas;
  final List<double>? comparacion;
  final Color color;
  final double alto;

  /// Lo que lee un lector de pantalla.
  final String descripcion;

  @override
  Widget build(BuildContext context) {
    final suave = context.colorTexto.withValues(alpha: .13);
    final sombra = context.colorTexto.withValues(alpha: .06);
    final letra = context.colorTextoSuave;
    return Semantics(
      label: descripcion,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            height: alto,
            child: TweenAnimationBuilder<double>(
              // La clave reinicia el crecimiento cuando cambian los datos
              // (semana ↔ mes), sin animar nada más.
              key: ValueKey(Object.hashAll(valores)),
              tween: Tween(begin: 0, end: 1),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, avance, _) => CustomPaint(
                size: Size.infinite,
                painter: _PintorBarras(
                  valores: valores,
                  etiquetas: etiquetas,
                  comparacion: comparacion,
                  avance: avance,
                  color: color,
                  suave: suave,
                  sombra: sombra,
                  letra: letra,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PintorBarras extends CustomPainter {
  _PintorBarras({
    required this.valores,
    required this.etiquetas,
    required this.comparacion,
    required this.avance,
    required this.color,
    required this.suave,
    required this.sombra,
    required this.letra,
  });

  final List<double> valores;
  final List<String> etiquetas;
  final List<double>? comparacion;
  final double avance;
  final Color color;
  final Color suave;
  final Color sombra;
  final Color letra;

  static const _altoLetra = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final n = valores.length;
    if (n == 0) return;
    final maximo = [...valores, ...?comparacion].fold<double>(1, math.max);
    final pico = valores.indexOf(valores.fold<double>(0, math.max));
    final paso = size.width / n;
    final ancho = math.min(paso * .56, 34.0);
    final altoUtil = size.height - _altoLetra;
    final radio = Radius.circular(ancho * .32);

    for (var i = 0; i < n; i++) {
      final x = paso * i + (paso - ancho) / 2;
      if (comparacion case final antes?) {
        final alto = math.max(altoUtil * antes[i] / maximo * avance, 3.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 3, altoUtil - alto, ancho + 6, alto),
            radio,
          ),
          Paint()..color = sombra,
        );
      }
      final alto = math.max(altoUtil * valores[i] / maximo * avance, 4.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, altoUtil - alto, ancho, alto),
          radio,
        ),
        Paint()..color = i == pico ? color : suave,
      );
      final texto = TextPainter(
        text: TextSpan(
          text: etiquetas[i],
          style: TextStyle(
            color: i == pico ? color : letra,
            fontSize: 11,
            fontWeight: i == pico ? FontWeight.w900 : FontWeight.w600,
            fontFamily: 'Nunito',
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: paso);
      texto.paint(
        canvas,
        Offset(paso * i + (paso - texto.width) / 2, size.height - texto.height),
      );
    }
  }

  @override
  bool shouldRepaint(_PintorBarras antes) =>
      antes.avance != avance ||
      antes.valores != valores ||
      antes.comparacion != comparacion ||
      antes.color != color ||
      antes.suave != suave;
}

/// Leyenda de dos marcas: "esta semana" y "la anterior".
class LeyendaComparacion extends StatelessWidget {
  const LeyendaComparacion({
    required this.actual,
    required this.anterior,
    required this.color,
    super.key,
  });

  final String actual;
  final String anterior;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final estilo = TextStyle(
      color: context.colorTextoSuave,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    Widget marca(Color c) => Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(4),
      ),
    );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            marca(color),
            const SizedBox(width: 6),
            Text(actual, style: estilo),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            marca(context.colorTexto.withValues(alpha: .1)),
            const SizedBox(width: 6),
            Text(anterior, style: estilo),
          ],
        ),
      ],
    );
  }
}
