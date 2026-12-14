import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/frases_casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/frases_crupier.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/sonidos_casino.dart';

/// Cada momento, sesenta veces seguidas: nunca la misma frase dos veces.
void _sinRepetirLaUltima<T extends Enum>(
  String Function(T) decir,
  Map<T, List<String>> frases,
) {
  for (final MapEntry(key: momento, value: lista) in frases.entries) {
    if (lista.length < 2) continue;
    String? antes;
    for (var i = 0; i < 60; i++) {
      final frase = decir(momento);
      expect(frase, isNot(antes), reason: '$momento, vez $i');
      antes = frase;
    }
  }
}

void main() {
  test('ningún sonido repite la misma grabación dos veces seguidas', () {
    final variantes = VariantesSonido(Random(7));
    for (final sonido in SonidoMesa.values) {
      if (sonido.archivos.length < 2) continue;
      final usadas = <String>{};
      String? antes;
      for (var i = 0; i < 2000; i++) {
        final archivo = variantes.elegir(sonido);
        expect(archivo, isNot(antes), reason: '$sonido, vez $i');
        usadas.add(archivo);
        antes = archivo;
      }
      expect(usadas, sonido.archivos.toSet(), reason: 'Suenan todas: $sonido');
    }
  });

  test('MacIAs no repite la última frase aunque ya haya dicho todas', () {
    _sinRepetirLaUltima(
      FrasesRuleta(azar: Random(3), nombre: 'Ana').decir,
      FrasesRuleta.frases,
    );
    _sinRepetirLaUltima(
      FrasesPesca(azar: Random(4), nombre: 'Ana').decir,
      FrasesPesca.frases,
    );
    _sinRepetirLaUltima(
      FrasesCrupier(azar: Random(5), nombre: 'Ana').decir,
      FrasesCrupier.frases,
    );
  });
}
