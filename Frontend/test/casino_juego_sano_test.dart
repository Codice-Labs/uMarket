import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/frases_casino.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/frases_crupier.dart';

/// Todas las frases que puede decir MacIAs en las mesas.
Iterable<String> _todas() => [
  for (final lista in FrasesRuleta.frases.values) ...lista,
  for (final lista in FrasesPesca.frases.values) ...lista,
  for (final lista in FrasesLobby.frases.values) ...lista,
  for (final lista in FrasesCrupier.frases.values) ...lista,
];

void main() {
  group('juego sano', () {
    test('al perder no dice "casi" (no se mide cuan cerca estuvo) ni '
        'apura otra vuelta', () {
      for (final lista in [
        FrasesRuleta.frases[MomentoRuleta.perdiste]!,
        FrasesRuleta.frases[MomentoRuleta.cero]!,
        FrasesPesca.frases[MomentoPesca.perdiste]!,
        FrasesCrupier.frases[MomentoCrupier.perdiste]!,
      ]) {
        for (final frase in lista) {
          expect(frase.toLowerCase(), isNot(contains('casi')), reason: frase);
          expect(
            frase.toLowerCase(),
            isNot(contains('otra vuelta')),
            reason: frase,
          );
        }
      }
    });

    test('nunca empuja a recuperar lo perdido', () {
      final empujones = RegExp(
        r'revancha|remontar|recuperar lo|no ibas a aguantar',
        caseSensitive: false,
      );
      for (final frase in _todas()) {
        expect(empujones.hasMatch(frase), isFalse, reason: frase);
      }
    });

    test('cada momento tiene algo que decir, la pausa incluida', () {
      for (final momento in MomentoRuleta.values) {
        expect(FrasesRuleta.frases[momento], isNotEmpty, reason: '$momento');
      }
      for (final momento in MomentoPesca.values) {
        expect(FrasesPesca.frases[momento], isNotEmpty, reason: '$momento');
      }
      for (final momento in MomentoCrupier.values) {
        expect(FrasesCrupier.frases[momento], isNotEmpty, reason: '$momento');
      }
    });
  });

  group('la invitación a descansar', () {
    setUp(SesionCasino.reiniciar);
    final inicio = DateTime(2026, 11, 26, 15);

    test('llega una sola vez, en la primera ronda pasados 45 minutos', () {
      expect(SesionCasino.tocaPausa(inicio), isFalse);
      for (var minuto = 5; minuto < 45; minuto += 5) {
        expect(
          SesionCasino.tocaPausa(inicio.add(Duration(minutes: minuto))),
          isFalse,
          reason: 'minuto $minuto',
        );
      }
      expect(
        SesionCasino.tocaPausa(inicio.add(const Duration(minutes: 46))),
        isTrue,
      );
      expect(
        SesionCasino.tocaPausa(inicio.add(const Duration(minutes: 50))),
        isFalse,
      );
    });

    test('un descanso de 15 minutos empieza otra sesión', () {
      SesionCasino.tocaPausa(inicio);
      expect(
        SesionCasino.tocaPausa(inicio.add(const Duration(minutes: 40))),
        isFalse,
      );
      // Se fue a clases y volvió: sin el descanso ya tocaria la pausa.
      final vuelta = inicio.add(const Duration(minutes: 70));
      expect(SesionCasino.tocaPausa(vuelta), isFalse);
      for (var minuto = 5; minuto < 45; minuto += 5) {
        expect(
          SesionCasino.tocaPausa(vuelta.add(Duration(minutes: minuto))),
          isFalse,
          reason: 'minuto $minuto de la segunda sesion',
        );
      }
      expect(
        SesionCasino.tocaPausa(vuelta.add(const Duration(minutes: 45))),
        isTrue,
      );
    });
  });
}
