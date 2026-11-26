import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/configuracion_aplicacion/configuracion_tema.dart';
import 'package:upsa_eat/elementos_compartidos/estados_aplicacion/mensaje_fallo.dart';
import 'package:upsa_eat/elementos_compartidos/insignias/insignia_egresado.dart';
import 'package:upsa_eat/elementos_compartidos/insignias/insignia_pro.dart';
import 'package:upsa_eat/funcionalidades/negocio_pro/datos/fuente_ejemplo_pro.dart';
import 'package:upsa_eat/funcionalidades/negocio_pro/diseno/acceso_pro_mi_local.dart';
import 'package:upsa_eat/funcionalidades/negocio_pro/diseno/marca_pro.dart';
import 'package:upsa_eat/funcionalidades/negocio_pro/logica/exportar_ventas.dart';
import 'package:upsa_eat/funcionalidades/negocio_pro/modelos/modelos_pro.dart';
import 'package:upsa_eat/funcionalidades/negocio_pro/pantalla/pantalla_pro.dart';
import 'package:upsa_eat/funcionalidades/negocio_pro/pantalla/pestana_ganancias_pro.dart';

/// Un jueves a media tarde: mañana es viernes.
final _ahora = DateTime(2026, 11, 26, 16, 30);

Widget _app(Widget pantalla, {ThemeMode modo = ThemeMode.light}) => MaterialApp(
  theme: ConfiguracionTema.temaClaro,
  darkTheme: ConfiguracionTema.temaOscuro,
  themeMode: modo,
  home: pantalla,
);

void main() {
  group('lo que llega de la base', () {
    final json = {
      'totales': {
        'ingresos': 91,
        'ingresos_sin_costo': 10,
        'costo': 36.75,
        'ganancia': 44.25,
        'ventas': 7,
        'unidades': 20,
        'costos_estimados': false,
      },
      'anterior': {'ingresos': 40, 'ganancia': 20, 'ventas': 3},
      'por_dia': [
        {'fecha': '2026-11-24', 'ingresos': 50, 'ganancia': 20},
        {'fecha': '2026-11-26', 'ingresos': 41, 'ganancia': 24.25},
      ],
      'por_hora': [
        {'dia': 2, 'hora': 10, 'ingresos': 50, 'ventas': 3},
        {'dia': 4, 'hora': 16, 'ingresos': 41, 'ventas': 4},
      ],
      'por_producto': [
        {
          'id': 'a',
          'nombre': 'Cuñapé',
          'emoji': '🧀',
          'unidades': 11,
          'ingresos': 39,
          'costo': 19.25,
          'ganancia': 19.75,
          'con_costo': true,
        },
        {
          'id': 'b',
          'nombre': 'Jugo',
          'emoji': '🧃',
          'unidades': 2,
          'ingresos': 10,
          'costo': null,
          'ganancia': null,
          'con_costo': false,
        },
      ],
      'por_canal': {'pedidos': 16, 'en_mano': 75},
    };

    test('el resumen se lee entero', () {
      final resumen = ResumenPro.desdeJson(json);
      expect(resumen.totales.ingresos, 91);
      expect(resumen.totales.ingresosConCosto, 81);
      expect(resumen.totales.margen, closeTo(44.25 / 81, 1e-9));
      expect(resumen.totales.ticketPromedio, 13);
      expect(resumen.productos.last.ganancia, isNull);
      expect(resumen.productos.first.margen, closeTo(19.75 / 39, 1e-9));
      expect(resumen.ingresosEnMano, 75);
    });

    test('los días sin ventas se rellenan con cero', () {
      final resumen = ResumenPro.desdeJson(json);
      final dias = resumen.diasCompletos(
        DateTime(2026, 11, 23),
        DateTime(2026, 11, 26, 18),
      );
      expect(dias.map((dia) => dia.fecha.day), [23, 24, 25, 26]);
      expect(dias.map((dia) => dia.ingresos), [0, 50, 0, 41]);
    });

    test('el mejor momento es el de más ingresos', () {
      final mejor = ResumenPro.desdeJson(json).mejorMomento!;
      expect((mejor.dia, mejor.hora), (2, 10));
    });

    test('un resumen vacío no revienta', () {
      final vacio = ResumenPro.desdeJson(const {});
      expect(vacio.vacio, isTrue);
      expect(vacio.mejorMomento, isNull);
      expect(vacio.totales.margen, isNull);
    });

    test('un producto con receta usa el costo de la receta', () {
      final producto = ProductoPro.desdeJson({
        'id': 'x',
        'nombre': 'Cuñapé',
        'precio': 3,
        'stock': 10,
        'costo_manual': 1.5,
        'costo': 1.75,
        'minimo': 10,
        'rinde': 40,
        'receta': [
          {
            'insumo_id': 'q',
            'nombre': 'Queso',
            'unidad': 'kg',
            'cantidad': 1,
            'disponible': 2,
            'costo_por_unidad': 60,
          },
        ],
        'tandas_posibles': 2,
      });
      expect(producto.tieneReceta, isTrue);
      expect(producto.stockBajo, isTrue);
      expect(producto.ganancia, 1.25);
      expect(producto.margen, closeTo(1.25 / 3, 1e-9));
      expect(producto.costoTanda, 60);
    });
  });

  group('formatos', () {
    test('cantidades sin ceros de más', () {
      expect(formatearCantidad(2), '2');
      expect(formatearCantidad(.5), '0.5');
      expect(formatearCantidad(1.25), '1.25');
      expect(formatearCantidad(10), '10');
    });

    test('los periodos empiezan al inicio del día', () {
      final semana = PeriodoPro.semana.rango(_ahora);
      expect(semana.desde, DateTime(2026, 11, 20));
      expect(semana.hasta.isAfter(_ahora), isTrue);
      expect(PeriodoPro.hoy.rango(_ahora).desde, DateTime(2026, 11, 26));
      expect(PeriodoPro.todo.comparaConAnterior, isFalse);
    });

    test('la planilla se abre bien en Excel en español', () {
      final csv = ventasACsv(const [
        LineaVentaPro(
          fecha: '2026-11-26 16:05',
          canal: 'en_mano',
          producto: 'Cuñapé; doble',
          variante: null,
          cantidad: 3,
          precio: 3,
          ingresos: 9,
          costo: 5.25,
          ganancia: 3.75,
        ),
        LineaVentaPro(
          fecha: '2026-11-26 17:00',
          canal: 'pedido',
          producto: 'Jugo',
          variante: 'Grande',
          cantidad: 1,
          precio: 5,
          ingresos: 5,
          costo: null,
          ganancia: null,
        ),
      ]);
      final filas = csv.substring(1).trim().split('\r\n');
      expect(csv.startsWith('﻿'), isTrue);
      expect(filas.first.split(';').first, 'Fecha');
      expect(
        filas[1],
        '2026-11-26 16:05;En mano;"Cuñapé; doble";;3;3,00;9,00;5,25;3,75',
      );
      expect(filas[2], '2026-11-26 17:00;App;Jugo;Grande;1;5,00;5,00;;');
    });

    test('el nombre del archivo no lleva acentos ni espacios', () {
      expect(
        nombreArchivoVentas(
          'Cuñapés de Ana',
          DateTime(2026, 10, 28),
          DateTime(2026, 11, 26),
        ),
        'ventas-cu-ap-s-de-ana-2026-10-28-al-2026-11-26.csv',
      );
    });

    test('los errores de Pro se dicen en castellano', () {
      const fallo =
          'PostgrestException(message: INSUMOS_INSUFICIENTES: Queso, Harina, '
          'code: 22023, details: null, hint: null)';
      expect(
        mensajeDeFallo(fallo, porDefecto: 'x'),
        'No te alcanza: falta queso, harina.',
      );
      expect(
        mensajeDeFallo('SIN_PRO', porDefecto: 'x'),
        contains('U market Pro'),
      );
      expect(
        mensajeDeFallo('STOCK_INSUFICIENTE: quedan 2', porDefecto: 'x'),
        contains('unidades'),
      );
    });
  });

  group('el gráfico', () {
    test('seis meses va por semana y todo va por mes', () async {
      final fuente = FuenteEjemploPro(ahora: _ahora);
      final rango = PeriodoPro.seisMeses.rango(_ahora);
      final resumen = await fuente.resumen('l', rango.desde, rango.hasta);
      final semanas = tramosDelPeriodo(resumen, PeriodoPro.seisMeses, rango);
      expect(semanas.length, inInclusiveRange(26, 28));
      final todo = PeriodoPro.todo.rango(_ahora);
      final meses = tramosDelPeriodo(
        await fuente.resumen('l', todo.desde, todo.hasta),
        PeriodoPro.todo,
        todo,
      );
      expect(meses.length, inInclusiveRange(4, 6));
      expect(meses.last.etiqueta, 'nov');
    });
  });

  group('la pastilla PRO', () {
    Widget pastillas({bool menosMovimiento = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: menosMovimiento),
        child: const Scaffold(
          body: Row(
            children: [
              PastillaPro(),
              AnilloPro(activo: true, child: SizedBox.square(dimension: 40)),
            ],
          ),
        ),
      ),
    );

    testWidgets('gira como las cartas legendarias', (tester) async {
      await tester.pumpWidget(pastillas());
      await tester.pump(const Duration(milliseconds: 500));
      // Sigue pidiendo cuadros: el borde da vueltas.
      expect(tester.binding.hasScheduledFrame, isTrue);
      // Sin pumpAndSettle: una animacion sin fin no se asienta nunca.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('se queda quieta si el telefono pide menos movimiento', (
      tester,
    ) async {
      await tester.pumpWidget(pastillas(menosMovimiento: true));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byType(PastillaPro), findsOneWidget);
    });
  });

  group('las pantallas', () {
    // Quietas: con la pastilla girando, pumpAndSettle no termina nunca.
    setUp(() => PastillaPro.animada = false);
    tearDown(() => PastillaPro.animada = true);

    testWidgets('Pro muestra ganancias, inventario e insumos', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _app(
          PantallaPro(
            localId: 'demo',
            nombreLocal: 'Cuñapés de Ana',
            fuente: FuenteEjemploPro(ahora: _ahora),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('GANANCIA · 30 DÍAS'), findsOneWidget);
      expect(find.text('Cuándo vendes'), findsOneWidget);
      expect(find.textContaining('Tu mejor momento'), findsOneWidget);

      await tester.tap(find.text('Inventario'));
      await tester.pumpAndSettle();
      expect(find.text('Para mañana, viernes'), findsOneWidget);
      expect(find.text('Cuñapé'), findsWidgets);

      await tester.tap(find.text('Insumos'));
      await tester.pumpAndSettle();
      expect(find.textContaining('en insumos'), findsOneWidget);
      expect(find.text('Queso'), findsOneWidget);
    });

    testWidgets('vender en mano descuenta y avisa', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fuente = FuenteEjemploPro(ahora: _ahora);

      await tester.pumpWidget(
        _app(
          PantallaPro(
            localId: 'demo',
            nombreLocal: 'Cuñapés de Ana',
            fuente: fuente,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Vendí en mano'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Jugo de maracuyá').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_rounded).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anotar venta'));
      await tester.pumpAndSettle();

      expect(
        find.text('Anotado: 2 × Jugo de maracuyá · Bs 10.00'),
        findsOneWidget,
      );
      final jugo = (await fuente.productos(
        'demo',
      )).firstWhere((producto) => producto.nombre == 'Jugo de maracuyá');
      expect(jugo.stock, 18);
    });

    testWidgets('una tanda suma stock y gasta insumos', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fuente = FuenteEjemploPro(ahora: _ahora);

      await tester.pumpWidget(
        _app(
          PantallaPro(
            localId: 'demo',
            nombreLocal: 'Cuñapés de Ana',
            fuente: fuente,
            pestanaInicial: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tarjeta = find.ancestor(
        of: find.text('Cuñapé'),
        matching: find.byType(TarjetaPro),
      );
      final preparar = find
          .descendant(of: tarjeta.first, matching: find.text('Preparé'))
          .first;
      await tester.ensureVisible(preparar);
      await tester.pumpAndSettle();
      await tester.tap(preparar);
      await tester.pumpAndSettle();
      expect(find.text('+40 cuñapé'), findsOneWidget);
      await tester.tap(find.text('Anotar tanda'));
      await tester.pumpAndSettle();

      final cunape = (await fuente.productos(
        'demo',
      )).firstWhere((producto) => producto.nombre == 'Cuñapé');
      expect(cunape.stock, 74);
      final queso = (await fuente.insumos(
        'demo',
      )).firstWhere((insumo) => insumo.nombre == 'Queso');
      expect(queso.cantidad, 2.5);
    });

    testWidgets('quien no tiene Pro ve la tarjeta de siempre', (tester) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: AccesoProMiLocal(
              localId: 'l',
              nombreLocal: 'Local',
              sinPro: const Text('Mis finanzas de siempre'),
              consultar: () async => false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mis finanzas de siempre'), findsOneWidget);
      expect(find.byType(PastillaPro), findsNothing);
    });

    testWidgets('quien tiene Pro ve la entrada y entra', (tester) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: AccesoProMiLocal(
              localId: 'l',
              nombreLocal: 'Local',
              consultar: () async => true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mis finanzas'), findsOneWidget);
      expect(find.byType(PastillaPro), findsOneWidget);
      expect(find.text('Ganancias, inventario e insumos'), findsOneWidget);
    });

    testWidgets('el nombre de quien es Pro lleva la pastilla', (tester) async {
      InsigniasPro.instancia.fijar(['ana']);
      await tester.pumpWidget(
        _app(
          const Scaffold(
            body: Column(
              children: [
                NombreConInsignia(
                  'Ana Pérez',
                  egresado: true,
                  usuarioId: 'ana',
                  maxLines: 1,
                ),
                // En dos renglones la pastilla va pegada a la última palabra.
                SizedBox(
                  width: 120,
                  child: NombreConInsignia(
                    'Ana Pérez',
                    egresado: false,
                    usuarioId: 'ana',
                  ),
                ),
                NombreConInsignia(
                  'Lucas Tejerina',
                  egresado: false,
                  usuarioId: 'lucas',
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PastillaPro), findsNWidgets(2));
      expect(find.byType(InsigniaEgresado), findsOneWidget);
      // Ancha como "PRO", no como el renglón.
      for (final pastilla in tester.widgetList(find.byType(PastillaPro))) {
        expect(tester.getSize(find.byWidget(pastilla)).width, lessThan(60));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('en modo oscuro también se arma', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          PantallaPro(
            localId: 'demo',
            nombreLocal: 'Cuñapés de Ana',
            fuente: FuenteEjemploPro(ahora: _ahora),
          ),
          modo: ThemeMode.dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('GANANCIA · 30 DÍAS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
