import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/json_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/clasificador_anuncios.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/clave_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/reloj_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/modelos/modelos_publicidad.dart';

import 'apoyo_publicidad.dart';

const _uid = uidPub;
const _campana = campanaPub;
const _producto = productoPub;
String _url(String ruta) => urlPub(ruta);

void main() {
  group('JsonPublicidad: números', () {
    test('numero lee 20, 20.0 y "20.00"', () {
      expect(JsonPublicidad.numero(20), 20.0);
      expect(JsonPublicidad.numero(20.0), 20.0);
      expect(JsonPublicidad.numero('20.00'), 20.0);
      expect(JsonPublicidad.entero('20.00'), 20);
      expect(() => JsonPublicidad.numero(null), throwsFormatException);
    });

    test('el costo y las ventas aceptan las tres formas', () {
      for (final valor in <Object>[15, 15.0, '15.00']) {
        final c = JsonPublicidad.campanaDesdeJson(
          campanaJson(costo: valor, ventas: valor),
          urlPublica: _url,
        )!;
        expect(c.costo, 15);
        expect(c.resultados.ventasBs, 15.0);
      }
    });
  });

  group('JsonPublicidad: campañas', () {
    test('lee una campaña que lleva al local', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(),
        urlPublica: _url,
      )!;
      expect(c.id, _campana);
      expect(c.nombre, 'Brownies del recreo');
      expect(c.anunciado, 'Brownies');
      expect(c.costo, 12);
      expect(c.pausada, isFalse);
      expect(c.franjas, [11, 13]);
      expect(c.dia, DateTime(2026, 12, 7));
      expect(c.clasificacion, const Clasificacion('postres', 'Repostería'));
      expect(c.destino.tipo, TipoDestino.local);
      expect(c.formato, 'directa');
      expect(c.detalles, isEmpty);
      expect(c.contenido.nombreArchivo, 'brownies.jpg');
      expect(c.contenido.ruta, '$_uid/anuncio_1765000000000.jpg');
      expect(c.contenido.url, _url('$_uid/anuncio_1765000000000.jpg'));
      expect(c.contenido.esVideo, isFalse);
      expect(c.resultados.vecesMostrada, 1840);
      expect(c.resultados.toques, 152);
      expect(c.resultados.pedidos, 23);
      expect(c.resultados.ventasBs, 414.0);
    });

    test('un video se reconoce por el tipo', () {
      final j = campanaJson();
      (j['medio'] as Map<String, dynamic>)['tipo'] = 'video';
      final c = JsonPublicidad.campanaDesdeJson(j, urlPublica: _url)!;
      expect(c.contenido.esVideo, isTrue);
    });

    test('con producto lleva al producto', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(
          destino: {
            'tipo': 'producto',
            'enlace': null,
            'producto': {'id': _producto, 'nombre': 'Brownie', 'emoji': '🍫'},
            'producto_borrado': false,
          },
        ),
        urlPublica: _url,
      )!;
      expect(c.destino.tipo, TipoDestino.producto);
      expect(c.destino.producto!.id, _producto);
      expect(c.destino.producto!.nombre, 'Brownie');
      expect(c.destino.producto!.emoji, '🍫');
      expect(c.destino.completo, isTrue);
    });

    test('con enlace lleva al enlace', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(
          destino: {
            'tipo': 'enlace',
            'enlace': 'https://instagram.com/tu_local',
            'producto': null,
            'producto_borrado': false,
          },
        ),
        urlPublica: _url,
      )!;
      expect(c.destino.tipo, TipoDestino.enlace);
      expect(c.destino.enlace, 'https://instagram.com/tu_local');
    });

    test('un producto borrado lleva al local', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(
          destino: {
            'tipo': 'producto',
            'enlace': null,
            'producto': null,
            'producto_borrado': true,
          },
        ),
        urlPublica: _url,
      )!;
      expect(c.destino.tipo, TipoDestino.local);
    });

    test('un tipo de destino desconocido lleva al local', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(
          destino: {
            'tipo': 'sorteo',
            'enlace': null,
            'producto': null,
            'producto_borrado': false,
          },
        ),
        urlPublica: _url,
      )!;
      expect(c.destino.tipo, TipoDestino.local);
    });

    test('una campaña sin horas se descarta', () {
      expect(
        JsonPublicidad.campanaDesdeJson(
          campanaJson(franjas: const []),
          urlPublica: _url,
        ),
        isNull,
      );
    });

    test('las horas llegan ordenadas aunque vengan desordenadas', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(franjas: const [16, 9, 12]),
        urlPublica: _url,
      )!;
      expect(c.franjas, [9, 12, 16]);
    });

    test('formato y detalles se copian y sobreviven a conPausa', () {
      final j = campanaJson();
      j['formato'] = 'cuenta_regresiva';
      j['detalles'] = {'fecha': '2026-12-20'};
      final c = JsonPublicidad.campanaDesdeJson(j, urlPublica: _url)!;
      expect(c.formato, 'cuenta_regresiva');
      expect(c.detalles, {'fecha': '2026-12-20'});
      final p = c.conPausa(true);
      expect(p.pausada, isTrue);
      expect(p.formato, 'cuenta_regresiva');
      expect(p.detalles, {'fecha': '2026-12-20'});
    });

    test('el día no se corre aunque a esa hora ya sea mañana en UTC', () {
      // 22:30 en La Paz del 7 de diciembre = 02:30 UTC del 8.
      final instante = DateTime.utc(2026, 12, 8, 2, 30);
      final pared = RelojPublicidad.paredLaPaz(instante);
      expect(pared, DateTime(2026, 12, 7, 22, 30));
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(dia: '2026-12-07'),
        urlPublica: _url,
      )!;
      expect(c.dia, DateTime(2026, 12, 7));
      expect(c.dia.isUtc, isFalse);
      // Y a esa hora la campaña de las 11 y las 13 ya terminó.
      expect(c.estadoEn(pared), EstadoCampana.finalizada);
    });
  });

  group('paridad de estadoEn con publicidad_momento', () {
    // (instante en La Paz, pausada, estado que dice el servidor)
    // Campaña de hoy 7/12 con horas 11 y 13.
    final casos = <(int h, int m, bool pausada, String esperado)>[
      (10, 0, false, 'esperando'),
      (10, 50, false, 'esperando'), // 'pronto' también es esperando
      (11, 0, false, 'circulando'),
      (11, 59, false, 'circulando'),
      (12, 0, false, 'esperando'),
      (13, 30, false, 'circulando'),
      (14, 0, false, 'finalizada'),
      (23, 0, false, 'finalizada'),
      (10, 0, true, 'pausada'),
      (11, 30, true, 'pausada'),
      (13, 59, true, 'pausada'),
      (14, 0, true, 'finalizada'), // 'fin' gana a 'pausa'
    ];

    for (final (h, m, pausada, esperado) in casos) {
      test('$h:${m.toString().padLeft(2, '0')}'
          '${pausada ? ' en pausa' : ''} -> $esperado', () {
        final c = JsonPublicidad.campanaDesdeJson(
          campanaJson(pausada: pausada, estado: esperado),
          urlPublica: _url,
        )!;
        // El mismo instante, visto desde La Paz (UTC-4).
        final instante = DateTime.utc(2026, 12, 7, h + 4, m);
        final ahora = RelojPublicidad.paredLaPaz(instante);
        expect(c.estadoEn(ahora).name, esperado);
        expect(c.estadoEn(ahora).name, campanaJson(estado: esperado)['estado']);
      });
    }
  });

  group('JsonPublicidad: catálogo', () {
    test('lee configuración, categorías, curvas, tarifas y paquetes', () {
      final cat = JsonPublicidad.catalogoDesdeJson(catalogoJson());
      expect(cat.config.horaApertura, 7);
      expect(cat.config.horaCierre, 22);
      expect(cat.config.lugaresPorHora, 4);
      expect(cat.config.maxPorLocalPorHora, 1);
      expect(cat.config.creditosBienvenida, 150);
      expect(cat.categorias.map((c) => c.id), ['comida', 'postres']);
      expect(cat.categorias.last.subcategorias, ['Repostería', 'Helados']);
      final curva = cat.curvaDe(const Clasificacion('postres', 'Repostería'));
      expect(curva.map((p) => p.hora), [for (var h = 7; h <= 21; h++) h]);
      expect(curva[10].puntaje, 1.0);
      expect(curva[0].motivo, 'el recreo de la mañana');
      expect(cat.curvaDe(const Clasificacion('postres', 'Helados')), isEmpty);
      expect(cat.paquetes.length, 2);
      expect(cat.paquetes[1].precioBs, 45.0);
      expect(cat.paquetes[1].total, 130);
      expect(cat.paquetes[1].recomendado, isTrue);
      expect(cat.formatos.single.id, 'directa');
    });

    test('costo: 0 -> 0, la tabla y la hora extra (8 horas = 34)', () {
      final cat = JsonPublicidad.catalogoDesdeJson(catalogoJson());
      expect(cat.costo(0), 0);
      expect(cat.costo(1), 7);
      expect(cat.costo(2), 12);
      expect(cat.costo(3), 15);
      expect(cat.costo(6), 26);
      expect(cat.costo(7), 30);
      expect(cat.costo(8), 34);
      expect(cat.costo(8, formato: 'otro'), isNull);
    });
  });

  group('JsonPublicidad: estado', () {
    test('lee saldo, horas, inventario, campañas y movimientos', () {
      final estado = JsonPublicidad.estadoDesdeJson({
        'ahora': '2026-12-07T15:30:00+00:00',
        'hoy': '2026-12-07',
        'saldo': 135,
        'horas_llenas': [12, 13],
        'horas_del_local': [15],
        'inventario': [
          {'id': _producto, 'nombre': 'Brownie', 'emoji': '🍫'},
        ],
        'campanas': [
          campanaJson(),
          campanaJson(franjas: const []), // sin horas: se descarta
        ],
        'movimientos': [
          {
            'tipo': 'campana',
            'concepto': 'Campaña «Brownies del recreo»',
            'cantidad': -15,
            'fecha': '2026-12-07T15:30:00+00:00',
          },
          {
            'tipo': 'bienvenida',
            'concepto': 'Créditos de bienvenida',
            'cantidad': 150,
            'fecha': '2026-11-20T12:00:00+00:00',
          },
        ],
      }, urlPublica: _url);
      expect(estado.ahora, DateTime.utc(2026, 12, 7, 15, 30));
      expect(estado.hoy, DateTime(2026, 12, 7));
      expect(estado.saldo, 135);
      expect(estado.horasLlenas, [12, 13]);
      expect(estado.horasDelLocal, [15]);
      expect(estado.inventario.single.nombre, 'Brownie');
      expect(estado.campanas.length, 1);
      expect(estado.movimientos.length, 2);
      expect(estado.movimientos.first.cantidad, -15);
      expect(estado.movimientos.first.tipo, 'campana');
      expect(estado.movimientos.last.tipo, 'bienvenida');
      final pub = estado.aEstadoPublicidad();
      expect(pub.saldo, 135);
      expect(pub.campanas.length, 1);
    });

    test('un estado vacío no falla', () {
      final estado = JsonPublicidad.estadoDesdeJson({
        'ahora': '2026-12-07T15:30:00+00:00',
        'hoy': '2026-12-07',
        'saldo': 0,
        'horas_llenas': [],
        'horas_del_local': [],
        'inventario': [],
        'campanas': [],
        'movimientos': [],
      }, urlPublica: _url);
      expect(estado.campanas, isEmpty);
      expect(estado.saldo, 0);
    });
  });

  group('RelojPublicidad', () {
    test('la hora de pared de La Paz no depende de la zona del teléfono', () {
      expect(
        RelojPublicidad.paredLaPaz(DateTime.utc(2026, 12, 7, 15, 30)),
        DateTime(2026, 12, 7, 11, 30),
      );
      expect(
        RelojPublicidad.paredLaPaz(DateTime.utc(2026, 12, 7, 3, 59)),
        DateTime(2026, 12, 6, 23, 59),
      );
    });

    test('se corrige con la hora del servidor aunque el teléfono vaya mal', () {
      // El teléfono cree que son las 08:00 UTC; el servidor dice 15:30 UTC.
      var telefono = DateTime.utc(2026, 12, 7, 8, 0);
      final reloj = RelojPublicidad(reloj: () => telefono);
      expect(reloj.ahora(), DateTime(2026, 12, 7, 4, 0));
      reloj.sincronizar(DateTime.utc(2026, 12, 7, 15, 30));
      expect(reloj.desfase, const Duration(hours: 7, minutes: 30));
      expect(reloj.ahora(), DateTime(2026, 12, 7, 11, 30));
      // Pasan 45 minutos en el teléfono.
      telefono = telefono.add(const Duration(minutes: 45));
      expect(reloj.ahora(), DateTime(2026, 12, 7, 12, 15));
      reloj.limpiar();
      expect(reloj.desfase, Duration.zero);
    });
  });

  group('uuidV4', () {
    test('tiene la forma de un uuid v4 y no se repite', () {
      final patron = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      final vistos = <String>{};
      for (var i = 0; i < 200; i++) {
        final u = uuidV4();
        expect(u, matches(patron));
        vistos.add(u);
      }
      expect(vistos.length, 200);
    });

    test('con el mismo generador da el mismo uuid (para pruebas)', () {
      expect(uuidV4(Random(7)), uuidV4(Random(7)));
    });
  });

  group('ClasificadorAnuncios', () {
    final categorias = JsonPublicidad.catalogoDesdeJson(
      catalogoJson(),
    ).categorias;

    test('clasifica por palabra y valida contra el catálogo', () {
      expect(
        ClasificadorAnuncios.clasificar('Brownies de chocolate', categorias),
        const Clasificacion('postres', 'Repostería'),
      );
      expect(
        ClasificadorAnuncios.clasificar('Almuerzo del día', categorias),
        const Clasificacion('comida', 'Almuerzo'),
      );
    });

    test('sin coincidencia usa Snacks de comida', () {
      expect(
        ClasificadorAnuncios.clasificar('xyz', categorias),
        const Clasificacion('comida', 'Snacks'),
      );
    });

    test('si la subcategoría no existe usa la primera de su categoría', () {
      const sinHelados = [
        CategoriaAnuncio(
          id: 'postres',
          nombre: 'Postres',
          subcategorias: ['Pasteles'],
        ),
        CategoriaAnuncio(
          id: 'comida',
          nombre: 'Comida',
          subcategorias: ['Sopa'],
        ),
      ];
      expect(
        ClasificadorAnuncios.clasificar('helado de coco', sinHelados),
        const Clasificacion('postres', 'Pasteles'),
      );
    });

    test('si la categoría no existe usa la primera del catálogo', () {
      const otras = [
        CategoriaAnuncio(id: 'varios', nombre: 'Varios', subcategorias: ['A']),
      ];
      expect(
        ClasificadorAnuncios.clasificar('celular nuevo', otras),
        const Clasificacion('varios', 'A'),
      );
    });

    test('sugerencias: primero el inventario, luego la lista fija', () {
      final s = ClasificadorAnuncios.sugerencias(
        'bro',
        inventario: const ['Brownie con nuez', 'Pan'],
      );
      expect(s.first, 'Brownie con nuez');
      expect(s, contains('Brownies'));
      expect(s.length, lessThanOrEqualTo(5));
      expect(ClasificadorAnuncios.sugerencias('  '), isEmpty);
    });
  });
}
