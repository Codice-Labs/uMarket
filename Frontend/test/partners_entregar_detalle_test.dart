// "Solo te quedan N": el servidor dice cuántas unidades quedan cuando el stock
// no alcanza para lo que el dueño quiere entregar, y la hoja de entregar lo
// muestra y se actualiza con el stock real.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/errores_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/problema_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/acciones_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/hoja_entregar_productos.dart';

import 'apoyo_pantallas_partners.dart';

ProductoEntregable _producto(int stock) => ProductoEntregable(
  id: 'p1',
  nombre: 'Salteña',
  emoji: '🥟',
  precioBs: 9,
  stock: stock,
);

const _items = [ItemEntrega(productId: 'p1', cantidad: 3)];

Widget _abrirHoja(Object registro, Acuerdo a) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: ElevatedButton(
        onPressed: () => mostrarHojaEntregar(
          context,
          registro: registro as dynamic,
          acuerdo: a,
        ),
        child: const Text('abrir-hoja'),
      ),
    ),
  ),
);

void main() {
  setUpAll(cargarNunito);

  group('el controlador de la jornada', () {
    test(
      'STOCK_INSUFICIENTE con la cantidad llega como "Solo te quedan 2."',
      () async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba()]
          ..alEntregar = (() =>
              Future.error(errorDelServidor('STOCK_INSUFICIENTE: quedan 2')));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;

        await expectLater(
          Future.sync(() => c.entregarProductos(a, _items)),
          throwsA(
            isA<FalloPartners>()
                .having((f) => f.mensaje, 'mensaje', 'Solo te quedan 2.')
                .having(
                  (f) => f.problema,
                  'problema',
                  ProblemaAcuerdo.stockInsuficiente,
                ),
          ),
        );
        expect(repo.veces('entregarProductos'), 1);
      },
    );

    test('sin la cantidad se devuelve el problema de siempre', () async {
      final repo = RepoFalsoPantallas()
        ..acuerdosDelLocal = [acuerdoDePrueba()]
        ..alEntregar = (() =>
            Future.error(errorDelServidor('STOCK_INSUFICIENTE')));
      final c = controladorDePrueba(repo);
      addTearDown(c.dispose);
      await c.cargarLocal(localDePrueba);
      final a = c.delLocal(localId).single;

      expect(
        await c.entregarProductos(a, _items),
        ProblemaAcuerdo.stockInsuficiente,
      );
    });

    test('lo demás se devuelve como problema, sin lanzar', () async {
      final repo = RepoFalsoPantallas()
        ..acuerdosDelLocal = [acuerdoDePrueba()]
        ..alEntregar = (() =>
            Future.error(errorDelServidor('ITEMS_INVALIDOS')));
      final c = controladorDePrueba(repo);
      addTearDown(c.dispose);
      await c.cargarLocal(localDePrueba);
      final a = c.delLocal(localId).single;

      expect(
        await c.entregarProductos(a, _items),
        ProblemaAcuerdo.itemsInvalidos,
      );
    });

    test('el doble toque sigue siendo una sola llamada', () async {
      final repo = RepoFalsoPantallas()
        ..acuerdosDelLocal = [acuerdoDePrueba()]
        ..alEntregar = (() =>
            Future.error(errorDelServidor('STOCK_INSUFICIENTE: quedan 2')));
      final c = controladorDePrueba(repo);
      addTearDown(c.dispose);
      await c.cargarLocal(localDePrueba);
      final a = c.delLocal(localId).single;

      final dos = [
        Future.sync(
          () => c.entregarProductos(a, _items),
        ).then<Object?>((_) => null, onError: (Object e) => e),
        Future.sync(
          () => c.entregarProductos(a, _items),
        ).then<Object?>((_) => null, onError: (Object e) => e),
      ];
      final r = await Future.wait(dos);
      expect(r.every((e) => e is FalloPartners), isTrue);
      expect(repo.veces('entregarProductos'), 1);
    });
  });

  group('accionPartners', () {
    testWidgets('con alFallar el mensaje va ahí y no a un aviso', (
      tester,
    ) async {
      String? recibido;
      late bool ok;
      await montar(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                ok = await accionPartners(
                  context,
                  () => throw const FalloPartners(
                    ErrorPartners(
                      ProblemaAcuerdo.stockInsuficiente,
                      detalle: 'Solo te quedan 2.',
                    ),
                  ),
                  alFallar: (m) => recibido = m,
                );
              },
              child: const Text('hacer'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('hacer'));
      await tester.pump();
      expect(ok, isFalse);
      expect(recibido, 'Solo te quedan 2.');
      expect(find.byType(SnackBar), findsNothing);
      await desmontar(tester);
    });

    testWidgets('sin alFallar sigue mostrando el aviso de siempre', (
      tester,
    ) async {
      await montar(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  accionPartners(context, () => ProblemaAcuerdo.choca),
              child: const Text('hacer'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('hacer'));
      await tester.pump();
      expect(find.text(ProblemaAcuerdo.choca.texto), findsOneWidget);
      await desmontar(tester);
    });
  });

  for (final oscuro in [false, true]) {
    final tema = oscuro ? 'Noche' : 'claro';

    group('la hoja de entregar, $tema, 320 px', () {
      testWidgets('muestra "Solo te quedan 2." dentro de la hoja y se '
          'actualiza con el stock real', (tester) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..productos = [_producto(3)];
        // Otro pedido se llevó una unidad mientras se elegía: al fallar, el
        // servidor ya tiene 2.
        repo.alEntregar = () {
          repo.productos = [_producto(2)];
          return Future.error(errorDelServidor('STOCK_INSUFICIENTE: quedan 2'));
        };
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(tester, _abrirHoja(c, a), oscuro: oscuro);
        await tester.tap(find.text('abrir-hoja'));
        await avanzar(tester);
        expect(find.textContaining('stock 3'), findsOneWidget);

        for (var i = 0; i < 3; i++) {
          await tester.tap(find.byTooltip('Agregar una Salteña'));
          await tester.pump();
        }
        await tester.tap(find.text('Entregar 3 productos'));
        await avanzar(tester);

        // El mensaje del servidor, dentro de la hoja y no tapado por ella.
        expect(find.text('Solo te quedan 2.'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        // La hoja sigue abierta y relee el stock: ahora dice 2.
        expect(find.textContaining('stock 2'), findsOneWidget);
        expect(find.textContaining('stock 3'), findsNothing);
        expect(repo.veces('productosParaEntregar'), 2);
        expect(find.text('Elige qué entregar'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Y no se puede elegir más de lo que queda.
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.byTooltip('Agregar una Salteña'));
          await tester.pump();
        }
        expect(find.text('Entregar 2 productos'), findsOneWidget);
        // Cambiar la cantidad borra el mensaje viejo.
        expect(find.text('Solo te quedan 2.'), findsNothing);
        await desmontar(tester);
      });
    });
  }
}
