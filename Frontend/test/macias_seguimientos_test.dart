import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/cerebro_macias.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/conocimiento_macias.dart';

CerebroMacias _cerebro() => CerebroMacias(
  contexto: () => ContextoMacias(
    nombre: 'Juan',
    ahora: DateTime(2026, 10, 7, 15, 30),
    version: '1.0',
  ),
  azar: Random(7),
);

String _t(CerebroMacias c, String mensaje) =>
    c.escribir(mensaje).burbujas.map((b) => b.texto).join('\n');

void main() {
  group('seguimientos: se acuerda de lo que se acaba de preguntar', () {
    test('"y de Chile" cambia la capital', () {
      final c = _cerebro();
      expect(_t(c, 'capital de Peru'), contains('Lima'));
      expect(_t(c, 'y de Chile'), contains('Santiago'));
      // Y se puede seguir encadenando.
      expect(_t(c, 'y de Bolivia'), contains('Sucre'));
    });

    test('"y la de Italia"', () {
      final c = _cerebro();
      _t(c, 'cual es la capital de Francia');
      expect(_t(c, 'y la de Italia'), contains('Roma'));
    });

    test('"y el euro" sigue siendo algo que no sabe', () {
      final c = _cerebro();
      _t(c, 'a cuanto esta el dolar hoy');
      expect(c.escribir('y el euro').intencion, 'charla:sin_red');
    });

    test('"cuándo nació" usa a la persona de antes', () {
      final c = _cerebro();
      _t(c, 'quien fue Einstein');
      expect(_t(c, 'cuando nacio'), contains('1879'));
      expect(_t(c, 'y cuando murio'), contains('1955'));
    });

    test('lo que no tiene anotado, lo dice', () {
      final c = _cerebro();
      _t(c, 'quien fue Simon Bolivar');
      final r = _t(c, 'y donde murio');
      expect(r, contains('no lo tengo anotado'));
    });

    test('"y para qué sirve" repite lo unico que sabe', () {
      final c = _cerebro();
      _t(c, 'que es la fotosintesis');
      expect(_t(c, 'y para que sirve'), contains('oxígeno'));
    });

    test('sin nada de antes, "y de Chile" no inventa', () {
      final r = _cerebro().escribir('y de Chile');
      expect(r.intencion, isNot(startsWith('saber:')));
    });

    test('"y tú" sigue siendo charla, no un seguimiento', () {
      final c = _cerebro();
      _t(c, 'capital de Peru');
      expect(c.escribir('y tu como estas').intencion, 'charla:como_estas');
    });
  });
}
