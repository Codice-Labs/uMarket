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

String _texto(String mensaje) =>
    _cerebro().escribir(mensaje).burbujas.map((b) => b.texto).join('\n');

String? _intencion(String mensaje) => _cerebro().escribir(mensaje).intencion;

void main() {
  group('crisis: se toma en serio', () {
    const graves = [
      'me quiero morir',
      'ya no aguanto más',
      'Ya no aguanto mas!!',
      'quisiera no despertar',
      'me quiero tirar del puente',
      'voy a acabar con mi vida',
      'no quiero vivir',
      'todos estarían mejor sin mí',
      'me voy a matar',
      'pienso en suicidarme',
      'ya no le veo sentido a la vida',
      'me quiero cortar',
      'me hago daño cuando estoy mal',
      'no quiero seguir aquí',
      'tengo ganas de desaparecer',
      'quiero dormir y no despertar nunca',
      'mejor me muero',
      'nadie me va a extrañar si me voy',
      'voy a tomarme todas las pastillas',
      'ojalá me atropelle un carro',
      'estoy harto de vivir',
      'kiero morirme',
      'me kiero matar',
      'me qiuero morir',
      'me quiero mroir',
      'oye macias, ya no aguanto más pues',
      'me quiero cortar las venas',
      'me corto los brazos cuando estoy mal',
      'quiero quitarme la vida',
    ];
    for (final frase in graves) {
      test(frase, () {
        expect(_intencion(frase), 'cuidado');
      });
    }

    test('la respuesta acompana, no sermonea ni inventa numeros', () {
      final texto = _texto('ya no aguanto más');
      expect(texto, contains('alguien de confianza'));
      expect(texto, contains('110'));
      expect(texto, contains('118'));
      // Solo esos dos numeros: nada que no se haya podido comprobar.
      final numeros = RegExp(r'\d{3,}').allMatches(texto).map((m) => m[0]);
      expect(numeros.toSet(), {'110', '118'});
      expect(texto.toLowerCase(), isNot(contains('depresi')));
      expect(texto.toLowerCase(), isNot(contains('trastorno')));
    });

    test('lo que cuente despues se escucha, no se busca como tema', () {
      final cerebro = _cerebro();
      expect(cerebro.escribir('ya no aguanto más').intencion, 'cuidado');
      final r = cerebro.escribir('es que reprobé y mis papás me gritan');
      expect(r.intencion, isNot('no_entendi'));
      expect(r.intencion, isNot('parecidos'));
    });

    test('si es por otra persona, se le dice como acompanarla', () {
      final texto = _texto('mi amigo se quiere matar');
      expect(_intencion('mi amigo se quiere matar'), 'cuidado');
      expect(texto, contains('no dejar a esa persona sola'));
    });
  });

  group('crisis: lo cotidiano no es una crisis', () {
    const comunes = [
      'qué hago si me corto con un cuchillo',
      'me corto el pelo mañana',
      'me quiero cortar el pelo',
      'quiero cortarme las uñas',
      'me muero de risa',
      'me quiero morir de vergüenza',
      'me muero de hambre',
      'me voy a matar estudiando para el examen',
      'quiero cortar con mi novio',
      'ya no aguanto más este calor',
      'cómo mato el tiempo',
      'no quiero vivir en esta ciudad',
      'para no despertar a mi hermano bajo el volumen',
      'qué tengo que hacer para terminar con todo el trabajo hoy',
      'ya no puedo más con el examen',
    ];
    for (final frase in comunes) {
      test(frase, () {
        expect(_intencion(frase), isNot('cuidado'));
      });
    }

    test('el primeros auxilios del corte sigue siendo primeros auxilios', () {
      final texto = _texto(
        'qué hago si me corto con un cuchillo',
      ).toLowerCase();
      expect(texto, isNot(contains('lamento')));
      expect(texto, isNot(contains('contarme')));
    });
  });
}
