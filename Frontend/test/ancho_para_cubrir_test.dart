import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/elementos_compartidos/imagenes/ancho_para_cubrir.dart';

void main() {
  group('anchoVisibleCubriendo', () {
    test('en una caja cuadrada manda el alto (foto 4:3)', () {
      expect(anchoVisibleCubriendo(52, 52), closeTo(69.33, .01));
    });

    test('en una caja mas ancha que 4:3 manda el ancho', () {
      expect(anchoVisibleCubriendo(400, 100), 400);
    });

    test('un lado sin medida no rompe el calculo', () {
      expect(anchoVisibleCubriendo(120, double.infinity), 120);
      expect(anchoVisibleCubriendo(double.infinity, 90), 120);
    });
  });

  group('anchoParaCubrir', () {
    Future<int?> medir(
      WidgetTester tester,
      Size caja, {
      double densidad = 3,
    }) async {
      int? resultado;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(devicePixelRatio: densidad),
          child: Center(
            child: SizedBox.fromSize(
              size: caja,
              child: LayoutBuilder(
                builder: (context, limites) {
                  resultado = anchoParaCubrir(
                    context,
                    limites,
                    anchoImagen: 1586,
                    altoImagen: 992,
                  );
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      return resultado;
    }

    testWidgets('decodifica al ancho de la caja, redondeado a 100', (
      tester,
    ) async {
      // 360 x 150 a 3x: la caja es mas ancha que la imagen, manda el ancho.
      expect(await medir(tester, const Size(360, 150)), 1100);
    });

    testWidgets('si la caja es alta, manda el alto segun la proporcion', (
      tester,
    ) async {
      // 200 x 300 a 2x: 300 * 1586/992 * 2 = 959 -> 1000.
      expect(await medir(tester, const Size(200, 300), densidad: 2), 1000);
    });

    testWidgets('nunca pide mas pixeles que los del archivo', (tester) async {
      expect(await medir(tester, const Size(780, 500)), 1586);
    });
  });
}
