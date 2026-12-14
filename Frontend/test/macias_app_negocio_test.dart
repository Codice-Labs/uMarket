import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/cerebro_macias.dart';
import 'package:upsa_eat/funcionalidades/asistente_macias/logica/conocimiento_macias.dart';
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

String _texto(RespuestaMacias r) => r.burbujas.map((b) => b.texto).join('\n');

void main() {
  group('la app al dia: Pro, Partners, Publicidad y lo demas', () {
    const temas = {
      'qué es U market Pro': 'pro',
      'por qué veo PRO arriba': 'pro',
      'cómo me hago Pro': 'pro',
      'qué es Partners': 'partners',
      'qué es una jornada': 'partners',
      'quiero trabajar con un local': 'partners',
      'cómo acepto una invitación de un local': 'partners',
      'cómo pongo publicidad de mi local': 'publicidad',
      'qué es una campaña': 'publicidad',
      'qué es la billetera': 'billetera',
      'cómo recargo saldo': 'billetera',
      'cómo funcionan los créditos de publicidad': 'billetera',
      'cómo destaco mi producto': 'destacar',
      'hasta cuándo dura mi publicación': 'vencimiento',
      'mi publicación venció, qué hago': 'vencimiento',
      'qué es la venta rápida': 'venta_rapida',
      'cómo registro una venta en mano': 'venta_rapida',
      'dónde veo mis finanzas del local': 'finanzas_local',
      'qué son las pestañas de abajo': 'barra',
      'qué es el directorio de proveedores': 'proveedores',
    };
    temas.forEach((mensaje, tema) {
      test(mensaje, () => expect(_r(mensaje).temaId, tema));
    });

    test('Pro es solo para creadores y no se compra', () {
      final t = _texto(_r('quién puede ser pro'));
      expect(t, contains('creadores'));
      expect(t, contains('PRO'));
    });

    test('Partners explica jornadas, invitacion y que no procesa pagos', () {
      final t = _texto(_r('qué es partners'));
      expect(t, contains('jornadas'));
      expect(t, contains('invitación'));
      expect(t, contains('no procesa pagos'));
    });

    test('los creditos de anuncios no son las fichas del casino', () {
      final t = _texto(_r('qué es la billetera')).toLowerCase();
      expect(t, contains('fichas del casino'));
      expect(t, contains('no tienen nada que ver'));
    });

    test('Publicidad se paga con creditos que MacIAs regala', () {
      final t = _texto(_r('cómo pongo publicidad de mi local'));
      expect(t, contains('Pedir créditos'));
      expect(t, isNot(contains('vista previa')));
    });

    test('Partners no se lleva "tengo un local" de la carrera', () {
      expect(_r('trabajo medio tiempo para un local').temaId, 'partners');
    });
  });

  group('sin WhatsApp: los pedidos se coordinan por el chat de la app', () {
    test('ninguna respuesta de la app ofrece WhatsApp entre las personas', () {
      final c = ContextoMacias(
        nombre: 'Juan',
        ahora: DateTime(2026, 10, 7, 15, 30),
        version: '1.0',
      );
      for (final tema in ConocimientoMacias.temas) {
        for (final texto in [
          tema.respuesta(c),
          if (tema.ampliacion != null) tema.ampliacion!(c),
          tema.pregunta,
        ]) {
          expect(
            texto.toLowerCase(),
            isNot(contains('whatsapp')),
            reason: tema.id,
          );
        }
      }
    });

    test('el vendedor que no contesta se resuelve dentro de la app', () {
      final t = _texto(_r('el vendedor no me contesta'));
      expect(t, contains('chat de la app'));
    });
  });

  group('Codice Labs', () {
    test('el estudio se llama Codice Labs, no CDLJ Studio', () {
      for (final p in [
        'quién te hizo',
        'quién te creó',
        'cuál es tu historia',
      ]) {
        final t = _texto(_r(p));
        expect(t, contains('Códice Labs'), reason: p);
        expect(t, isNot(contains('CDLJ')), reason: p);
      }
    });
  });

  group('lo que cambia a diario no se inventa', () {
    const preguntas = [
      'a cuánto está el dólar hoy',
      'qué clima hace hoy',
      'últimas noticias',
      'resultado de Bolívar contra Always Ready',
      'está abierta la cafetería en este momento',
      'cuántos likes tiene mi publicación',
    ];
    for (final p in preguntas) {
      test(p, () {
        final r = _r(p);
        final t = _texto(r).toLowerCase();
        expect(
          t.contains('no tengo') || t.contains('no sé') || t.contains('no se'),
          isTrue,
          reason: t,
        );
      });
    }

    test('pero una pregunta de la app con "hoy" sigue siendo de la app', () {
      expect(_r('cómo instalo en iphone hoy').temaId, 'instalar_iphone');
    });
  });
}
