import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/diseno/selector_apuestas_ruleta.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/almacen_casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/sonidos_casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/pantalla/pantalla_casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/pantalla/pantalla_ruleta.dart';

void main() {
  testWidgets('un lector puede entrar a pesca, apostar y girar a 360 dp', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: PantallaCasino(
          almacen: AlmacenCasinoEnMemoria(),
          sonidos: const SonidosMesa.mudos(),
          sonidosDeMesas: const SonidosMesa.mudos(),
        ),
      ),
    );

    Future<void> avanzar(int ms) async {
      for (var t = 0; t < ms; t += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    void activar(Pattern nombre) {
      final nodo = tester.getSemantics(find.bySemanticsLabel(nombre));
      expect(nodo.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(nodo.rect.width, greaterThanOrEqualTo(48));
      expect(nodo.rect.height, greaterThanOrEqualTo(48));
      nodo.owner!.performAction(nodo.id, SemanticsAction.tap);
    }

    await avanzar(1500);
    activar('Jugar a la pesca en el hielo');
    await avanzar(1200);
    final girar = find.bySemanticsLabel(RegExp('^Girar'));
    expect(
      tester
          .getSemantics(girar)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    for (final etiqueta in [
      'Hielo blanco',
      'Hielo azul',
      'Azulitos',
      'Naranjotes',
      'Rojazos',
      'Todos los peces',
    ]) {
      final nodo = tester.getSemantics(
        find.bySemanticsLabel(RegExp('^$etiqueta')),
      );
      expect(
        nodo.rect.shortestSide,
        greaterThanOrEqualTo(48),
        reason: etiqueta,
      );
      expect(nodo.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    }
    activar(RegExp('^Hielo azul'));
    await avanzar(700);
    expect(find.bySemanticsLabel('Tus fichas: 990'), findsOneWidget);
    activar(RegExp('^Girar'));
    await avanzar(200);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel(RegExp('^Hielo azul')))
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await avanzar(18000);
  });

  testWidgets('en la ruleta, un lector elige el pleno de una lista y cobra', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    final almacen = AlmacenCasinoEnMemoria();
    await tester.pumpWidget(
      MaterialApp(
        home: PantallaRuleta(
          nombre: 'Ana',
          almacen: almacen,
          sonidos: const SonidosMesa.mudos(),
          numeros: const [17],
        ),
      ),
    );

    Future<void> avanzar(int ms) async {
      for (var t = 0; t < ms; t += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await avanzar(400);
    await tester.tap(find.bySemanticsLabel('Ficha de 100'));
    await avanzar(200);
    final pano = tester.getSemantics(
      find.bySemanticsLabel('El paño de la ruleta'),
    );
    expect(pano.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    pano.owner!.performAction(pano.id, SemanticsAction.tap);
    await avanzar(500);

    await tester.tap(find.text('Plenos'));
    await avanzar(300);
    await tester.scrollUntilVisible(
      find.text('Pleno al 17'),
      200,
      scrollable: find.descendant(
        of: find.byType(SelectorApuestasRuleta),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('Pleno al 17'));
    await avanzar(600);
    expect(find.bySemanticsLabel('Tus fichas: 900'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(RegExp('^Girar')));
    await avanzar(16000);
    expect(find.bySemanticsLabel('Tus fichas: 4500'), findsOneWidget);
    expect(await almacen.fichas(), 4500);
    await avanzar(6000);
  });
}
