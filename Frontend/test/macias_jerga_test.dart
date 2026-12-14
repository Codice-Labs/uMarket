import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/cerebro_macias.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/conocimiento_macias.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/lenguaje_macias.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/modelos/mensaje_macias.dart';

CerebroMacias _cerebro() => CerebroMacias(
  contexto: () => ContextoMacias(
    nombre: 'Juan',
    ahora: DateTime(2026, 10, 7, 15, 30),
    version: '1.0',
  ),
  azar: Random(7),
);

RespuestaMacias _r(String mensaje) => _cerebro().escribir(mensaje);

void main() {
  group(
    'jerga boliviana: se sigue la conversacion, no se dice "no te entendi"',
    () {
      const frases = [
        'me da paja ir a la u hoy',
        'qué paja levantarme temprano',
        'me voy de farra con los changos este finde',
        'vamos al boliche el sábado',
        'ese cunumi no me deja estudiar en paz',
        'qué sonso fui, me olvidé el carnet',
        'quiero una salteña bien jugosa',
        'estoy con un guayabo terrible',
        'ya pues no seas malito conmigo',
        'me mandé una macana con mi amigo',
        'ando yesca hasta fin de mes',
      ];
      for (final frase in frases) {
        test(frase, () {
          final r = _r(frase);
          expect(r.intencion, isNot('no_entendi'));
          expect(r.intencion, isNot('parecidos'));
        });
      }

      test('del trufi no inventa rutas', () {
        final r = _r('como llego en trufi a la upsa');
        final t = r.burbujas.map((b) => b.texto).join(' ');
        expect(t, contains('no sé nada'));
      });
    },
  );

  group('faltas de tipeo: se corrigen con una sola letra mal', () {
    test('letras cambiadas de lugar', () {
      expect(_r('pulbicar algo').temaId, 'como_publicar');
      expect(_r('coom ser mas disciplinado').intencion, isNot('no_entendi'));
    });

    test('la k por c o qu', () {
      expect(LenguajeMacias.corregir('komo'), 'como');
      expect(LenguajeMacias.corregir('kuanto'), 'cuanto');
      expect(LenguajeMacias.corregir('publiko'), 'publico');
      expect(LenguajeMacias.corregir('kiero'), 'quiero');
    });

    test('una palabra de verdad no se toca', () {
      for (final p in ['hola', 'como', 'quiero', 'pedido', 'casino']) {
        expect(LenguajeMacias.corregir(p), p);
      }
    });

    test('lo ambiguo se deja como esta', () {
      expect(LenguajeMacias.corregir('xqzwv'), 'xqzwv');
    });

    test('un nombre propio no se corrige', () {
      final fichas = LenguajeMacias.fichas('me llamo Kevin');
      expect(fichas.last.normal, 'kevin');
    });

    test('las cuentas leen la palabra corregida', () {
      expect(_r('kuanto es 5 x 6').intencion, 'cuenta');
    });

    test('abreviaturas de chat', () {
      expect(_r('bno chau').intencion, 'charla:despedida');
      expect(_r('tngo hambre').intencion, 'charla:hambre');
    });
  });

  group('sinsentidos: se les sigue el juego', () {
    const rarezas = [
      'blablabla',
      'ewrt vbn kjhgf',
      'lalalalalala',
      'zapato nube cuchara',
      'mi tostadora canta en la lavadora',
      'el pingüino lava la luna',
    ];
    for (final frase in rarezas) {
      test(frase, () {
        final r = _r(frase);
        expect(r.intencion, anyOf('charla:tecleo', 'charla:sinsentido'));
      });
    }

    test('una pregunta de verdad no es un sinsentido', () {
      final r = _r('¿cuál es la capital de Narnia?');
      expect(r.intencion, isNot('charla:sinsentido'));
    });

    test('a la segunda rareza seguida ofrece una persona', () {
      final cerebro = _cerebro()
        ..escribir('zxqw plorf')
        ..escribir('blorf zxqw');
      final r = cerebro.escribir('si');
      expect(r.temaId, ConocimientoMacias.humano);
    });
  });
}
