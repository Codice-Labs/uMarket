import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/almacen_casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/sonidos_casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/pantalla/pantalla_blackjack.dart';

/// Anota lo que suena y lo que se manda a callar.
class _Grabador implements SonidosMesa {
  final sonando = <SonidoMesa>{};

  @override
  Future<void> preparar() async {}

  @override
  Future<void> liberar() async {}

  @override
  void tocar(SonidoMesa sonido, {double volumen = 1}) => sonando.add(sonido);

  @override
  void detener(SonidoMesa sonido) => sonando.remove(sonido);
}

void main() {
  testWidgets('al silenciar, lo que ya sonaba se apaga en el momento', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final audio = _Grabador();
    final almacen = AlmacenCasinoEnMemoria();
    await tester.pumpWidget(
      MaterialApp(
        home: PantallaBlackjack(
          nombre: 'Ana',
          almacen: almacen,
          sonidos: audio,
        ),
      ),
    );

    // MacIAs saluda al sentarse: su voz empieza a sonar.
    bool hablando() => audio.sonando.any((s) => s.name.startsWith('voz'));
    for (var i = 0; i < 30 && !hablando(); i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(hablando(), isTrue, reason: 'El saludo tiene que haber empezado.');

    await tester.tap(find.byTooltip('Más opciones'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Sonido'));
    await tester.pump();

    expect(await almacen.conSonido(), isFalse);
    expect(audio.sonando, isEmpty, reason: 'Nada sigue sonando en silencio.');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 18));
  });
}
