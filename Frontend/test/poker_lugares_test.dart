import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/diseno/geometria_mesa_poker.dart';

void main() {
  const telefono = Size(360, 640);

  test('en la mesa de dos, el otro queda enfrente y no al lado', () {
    final geo = GeometriaMesa(telefono, yo: 0, ocupados: {0, 1});
    expect(geo.lugar(0), 0);
    expect(geo.lugar(1), 3);
    final mio = geo.cajaAsiento(0);
    final suyo = geo.cajaAsiento(1);
    expect(suyo.center.dy, lessThan(mio.center.dy - 200));
    expect((suyo.center.dx - mio.center.dx).abs(), lessThan(1));
  });

  test('sentados en cualquier lugar, se reparten igual', () {
    final geo = GeometriaMesa(telefono, yo: 4, ocupados: {4, 2});
    expect(geo.lugar(4), 0);
    expect(geo.lugar(2), 3);
  });

  test('con tres, un triángulo; con cinco, nadie arriba', () {
    final tres = GeometriaMesa(telefono, yo: 0, ocupados: {0, 1, 2});
    expect([tres.lugar(0), tres.lugar(1), tres.lugar(2)], [0, 2, 4]);
    final cinco = GeometriaMesa(telefono, yo: 0, ocupados: {0, 1, 2, 3, 4});
    expect([for (var p = 0; p < 5; p++) cinco.lugar(p)], [0, 1, 2, 4, 5]);
  });

  test('los lugares libres no se pisan con los ocupados', () {
    for (var n = 1; n <= 6; n++) {
      final geo = GeometriaMesa(
        telefono,
        yo: 2,
        ocupados: [for (var k = 0; k < n; k++) (2 + k) % 6],
      );
      final cajas = {for (var p = 0; p < 6; p++) geo.cajaAsiento(p).center};
      expect(cajas, hasLength(6), reason: '$n sentados');
    }
  });

  test('sin saber quién está sentado, queda como antes', () {
    final geo = GeometriaMesa(telefono, yo: 3);
    expect([for (var p = 0; p < 6; p++) geo.lugar(p)], [3, 4, 5, 0, 1, 2]);
  });
}
