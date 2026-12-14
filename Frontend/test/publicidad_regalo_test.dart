import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/json_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/medios_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_simulado.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_supabase.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad_servidor.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/errores_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/reloj_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/modelos/modelos_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/flujo_crear_campana.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/hoja_pedir_creditos.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/pantalla_publicidad.dart';

import 'apoyo_publicidad.dart';

/// "Pedir créditos": el regalo diario de MacIAs (15 créditos, una vez al día
/// por local, solo con menos de 30). Las formas salen de
/// `20261213120000_publicidad_pedir_creditos.sql`.

class _Llamada {
  _Llamada(this.ruta, this.cuerpo);

  final String ruta;
  final String cuerpo;

  String? get rpc =>
      ruta.startsWith('/rest/v1/rpc/') ? ruta.substring(13) : null;

  Map<String, dynamic> get json => jsonDecode(cuerpo) as Map<String, dynamic>;
}

http.Response _json(Object? cuerpo, [int estado = 200]) => http.Response(
  jsonEncode(cuerpo),
  estado,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _rechazo(String mensaje) =>
    _json({'code': '22023', 'message': mensaje}, 400);

/// El servidor de mentira del regalo, con sus reglas.
class _Mundo {
  int saldo = 10;
  DateTime? pidioHoy;

  /// Si la próxima llamada a pedir no llega (sin red).
  bool sinRed = false;
  final llamadas = <_Llamada>[];
  final clavesVistas = <String>{};

  /// Lo que contesta publicidad_programar (null: programa bien).
  http.Response Function(_Llamada l)? alProgramar;

  static const proximo = '2026-12-08T04:00:00Z';

  int veces(String rpc) => llamadas.where((l) => l.rpc == rpc).length;

  SupabaseClient cliente() => SupabaseClient(
    'https://ejemplo.supabase.co',
    'clave-de-prueba',
    httpClient: MockClient((pedido) async {
      final l = _Llamada(pedido.url.path, utf8.decode(pedido.bodyBytes));
      llamadas.add(l);
      if (sinRed && l.rpc == 'publicidad_pedir_creditos') {
        throw TimeoutException('sin red');
      }
      final r = _responder(l);
      return http.Response.bytes(
        r.bodyBytes,
        r.statusCode,
        headers: r.headers,
        request: pedido,
      );
    }),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  http.Response _responder(_Llamada l) {
    if (l.ruta.startsWith('/storage/v1/object/anuncios/')) {
      return _json({'Key': 'anuncios/x'});
    }
    switch (l.rpc) {
      case 'publicidad_programar':
        return alProgramar?.call(l) ??
            _json({
              'campana': campanaJson(
                franjas: (l.json['p_horas'] as List).cast<int>(),
                costo: l.json['p_costo_esperado'],
              ),
              'saldo': saldo - (l.json['p_costo_esperado'] as int),
              'repetida': false,
            });
      case 'publicidad_catalogo':
        return _json(catalogoJson());
      case 'publicidad_estado':
        return _json({
          ...estadoJson(saldo: saldo),
          'puede_pedir_creditos': pidioHoy == null && saldo < 30,
          'proximo_pedido': pidioHoy == null ? null : proximo,
          'regalo_creditos': 15,
          'regalo_saldo_maximo': 30,
        });
      case 'publicidad_pedir_creditos':
        final clave = l.json['p_clave'] as String;
        if (clavesVistas.contains(clave)) {
          return _json({
            'regalo': 15,
            'saldo': saldo,
            'repetida': true,
            'proximo_en': proximo,
          });
        }
        if (pidioHoy != null) return _rechazo('YA_PEDIDO_HOY:$proximo');
        if (saldo >= 30) return _rechazo('SALDO_SUFICIENTE');
        clavesVistas.add(clave);
        saldo += 15;
        pidioHoy = DateTime.utc(2026, 12, 7);
        return _json({
          'regalo': 15,
          'saldo': saldo,
          'repetida': false,
          'proximo_en': proximo,
        });
    }
    return _json(null);
  }
}

void main() {
  late _Mundo mundo;
  late ControladorPublicidadServidor c;
  var clave = 0;

  ControladorPublicidadServidor armar() {
    final cliente = mundo.cliente();
    return ControladorPublicidadServidor(
      repositorio: RepositorioPublicidadSupabase(
        cliente: cliente,
        idDeUsuario: () => uidPub,
        reloj: RelojPublicidad(reloj: () => DateTime.utc(2026, 12, 7, 14)),
        medios: MediosPublicidad(
          cliente: cliente,
          idDeUsuario: () => uidPub,
          reencodar: (b) async => b,
        ),
      ),
      reloj: () => DateTime.utc(2026, 12, 7, 14),
      resolverLocal: () async => localPub,
      generarClave: () =>
          '00000000-0000-4000-8000-${(++clave).toString().padLeft(12, '0')}',
    );
  }

  setUp(() {
    mundo = _Mundo();
    clave = 0;
    c = armar();
    addTearDown(() => c.dispose());
  });

  group('errores', () {
    ErrorPublicidad t(String mensaje) => traducirErrorPublicidad(
      PostgrestException(message: mensaje, code: '22023'),
    );

    test('cada código del regalo se traduce a algo claro', () {
      expect(
        t('SALDO_SUFICIENTE').problema,
        ProblemaPublicidad.saldoSuficiente,
      );
      expect(
        t('SALDO_SUFICIENTE').texto,
        'Todavía tienes créditos para anunciar.',
      );
      expect(
        t('REGALO_NO_DISPONIBLE').problema,
        ProblemaPublicidad.regaloNoDisponible,
      );
      expect(t('NO_AUTENTICADO').problema, ProblemaPublicidad.sesionVencida);
      expect(t('LOCAL_AJENO').problema, ProblemaPublicidad.localAjeno);
    });

    test('YA_PEDIDO_HOY trae cuándo puede volver (medianoche de La Paz)', () {
      final e = t('YA_PEDIDO_HOY:2026-12-08T04:00:00Z');
      expect(e.problema, ProblemaPublicidad.yaPedidoHoy);
      expect(e.texto, 'Hoy ya recibiste tus créditos. Vuelve mañana.');
      // 04:00 UTC es 00:00 en La Paz (hora de pared, como las campañas).
      expect(e.fecha, DateTime(2026, 12, 8));
      expect(e.esDeNegocio, isTrue);
    });

    test('YA_PEDIDO_HOY sin fecha legible sigue siendo YA_PEDIDO_HOY', () {
      final e = t('YA_PEDIDO_HOY:cualquier cosa');
      expect(e.problema, ProblemaPublicidad.yaPedidoHoy);
      expect(e.fecha, isNull);
    });

    test('los códigos nuevos están entre los conocidos', () {
      expect(
        codigosConocidosPublicidad,
        containsAll([
          'YA_PEDIDO_HOY',
          'SALDO_SUFICIENTE',
          'REGALO_NO_DISPONIBLE',
        ]),
      );
    });
  });

  group('estado: campos opcionales', () {
    test('se leen si vienen', () {
      final e = JsonPublicidad.estadoDesdeJson({
        ...estadoJson(saldo: 10),
        'puede_pedir_creditos': true,
        'proximo_pedido': null,
        'regalo_creditos': 15,
        'regalo_saldo_maximo': '30',
      }, urlPublica: urlPub);
      expect(e.puedePedirCreditos, isTrue);
      expect(e.proximoPedido, isNull);
      expect(e.regaloCreditos, 15);
      expect(e.regaloSaldoMaximo, 30);
    });

    test('un servidor sin la migración no los manda: quedan ausentes', () {
      final e = JsonPublicidad.estadoDesdeJson(
        estadoJson(),
        urlPublica: urlPub,
      );
      expect(e.puedePedirCreditos, isNull);
      expect(e.proximoPedido, isNull);
      expect(e.regaloCreditos, isNull);
      expect(e.regaloSaldoMaximo, isNull);
    });

    test('proximo_pedido llega como hora de pared de La Paz', () {
      final e = JsonPublicidad.estadoDesdeJson({
        ...estadoJson(),
        'proximo_pedido': '2026-12-08T04:00:00+00:00',
      }, urlPublica: urlPub);
      expect(e.proximoPedido, DateTime(2026, 12, 8));
    });
  });

  group('repositorio', () {
    test('llama a publicidad_pedir_creditos con p_local y p_clave', () async {
      final repo = RepositorioPublicidadSupabase(
        cliente: mundo.cliente(),
        idDeUsuario: () => uidPub,
      );
      final r = await repo.pedirCreditos(localId: localPub, clave: clavePub);
      expect(r.regalo, 15);
      expect(r.saldo, 25);
      expect(r.repetida, isFalse);
      expect(r.proximoEn, DateTime(2026, 12, 8));
      final llamada = mundo.llamadas.single;
      expect(llamada.rpc, 'publicidad_pedir_creditos');
      expect(llamada.json, {'p_local': localPub, 'p_clave': clavePub});
    });
  });

  group('controlador del servidor', () {
    test('pide, suma el saldo del servidor y anota el movimiento', () async {
      await c.cargar();
      expect(c.saldo, 10);
      expect(c.puedePedirCreditos, isTrue);
      expect(c.regaloCreditos, 15);
      expect(c.regaloSaldoMaximo, 30);

      final r = await c.pedirCreditos();
      expect(r.regalo, 15);
      expect(c.saldo, 25);
      expect(c.movimientos.first.tipo, 'regalo');
      expect(c.movimientos.first.cantidad, 15);
      expect(c.puedePedirCreditos, isFalse);
      expect(c.proximoPedido, DateTime(2026, 12, 8));
    });

    test('doble toque: una sola llamada', () async {
      await c.cargar();
      final a = c.pedirCreditos();
      final b = c.pedirCreditos();
      await Future.wait([a, b]);
      expect(mundo.veces('publicidad_pedir_creditos'), 1);
      expect(c.saldo, 25);
    });

    test('un rechazo por YA_PEDIDO_HOY recuerda cuándo vuelve', () async {
      await c.cargar();
      mundo.pidioHoy = DateTime.utc(2026, 12, 7);
      await expectLater(
        c.pedirCreditos(),
        throwsA(
          isA<FalloPublicidad>()
              .having(
                (f) => f.problema,
                'problema',
                ProblemaPublicidad.yaPedidoHoy,
              )
              .having(
                (f) => f.mensaje,
                'mensaje',
                'Hoy ya recibiste tus créditos. Vuelve mañana.',
              ),
        ),
      );
      expect(c.puedePedirCreditos, isFalse);
      expect(c.proximoPedido, DateTime(2026, 12, 8));
      expect(c.saldo, 10);
    });

    test(
      'con 150 créditos (local nuevo) el servidor dice SALDO_SUFICIENTE',
      () async {
        mundo.saldo = 150;
        await c.cargar();
        expect(c.puedePedirCreditos, isFalse);
        await expectLater(
          c.pedirCreditos(),
          throwsA(
            isA<FalloPublicidad>().having(
              (f) => f.mensaje,
              'mensaje',
              'Todavía tienes créditos para anunciar.',
            ),
          ),
        );
        expect(c.saldo, 150);
        // El rechazo cierra el intento: el siguiente usa otra clave.
        mundo.saldo = 5;
        await c.cargar();
        await c.pedirCreditos();
        expect(mundo.clavesVistas.length, 1);
      },
    );

    test(
      'sin red, el reintento usa la MISMA clave y no regala dos veces',
      () async {
        await c.cargar();
        mundo.sinRed = true;
        await expectLater(
          c.pedirCreditos(),
          throwsA(
            isA<FalloPublicidad>().having(
              (f) => f.error.esDeConexion,
              'de conexión',
              isTrue,
            ),
          ),
        );
        expect(c.saldo, 10);
        mundo.sinRed = false;
        final r = await c.pedirCreditos();
        expect(r.regalo, 15);
        final claves = [
          for (final l in mundo.llamadas)
            if (l.rpc == 'publicidad_pedir_creditos') l.json['p_clave'],
        ];
        expect(claves.length, 2);
        expect(claves.toSet().length, 1);
        expect(mundo.saldo, 25);
      },
    );

    test('una respuesta repetida no duplica el movimiento', () async {
      await c.cargar();
      // El servidor ya tenía esa clave (el primer intento sí llegó).
      mundo.clavesVistas.add('00000000-0000-4000-8000-000000000001');
      mundo.pidioHoy = DateTime.utc(2026, 12, 7);
      mundo.saldo = 25;
      final r = await c.pedirCreditos();
      expect(r.repetida, isTrue);
      expect(c.saldo, 25);
      expect(c.movimientos.where((m) => m.tipo == 'regalo'), isEmpty);
    });

    test(
      'sin los campos opcionales se calcula con las reglas de siempre',
      () async {
        // Un servidor sin la migración: nada de puede_pedir_creditos.
        final cliente = SupabaseClient(
          'https://ejemplo.supabase.co',
          'clave-de-prueba',
          httpClient: MockClient((p) async {
            final ruta = p.url.path;
            final cuerpo = ruta.endsWith('publicidad_catalogo')
                ? catalogoJson()
                : estadoJson(saldo: 20);
            return http.Response(
              jsonEncode(cuerpo),
              200,
              headers: {'content-type': 'application/json'},
              request: p,
            );
          }),
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
        final sin = ControladorPublicidadServidor(
          repositorio: RepositorioPublicidadSupabase(
            cliente: cliente,
            idDeUsuario: () => uidPub,
          ),
          resolverLocal: () async => localPub,
        );
        addTearDown(sin.dispose);
        await sin.cargar();
        expect(sin.puedePedirCreditos, isTrue); // 20 < 30
        expect(sin.regaloCreditos, 15);
        expect(sin.regaloSaldoMaximo, 30);
      },
    );

    test('cambiar de cuenta olvida lo del regalo', () async {
      await c.cargar();
      await c.pedirCreditos();
      c.limpiar();
      expect(c.proximoPedido, isNull);
      expect(c.puedePedirCreditos, isFalse); // sin local no hay qué pedir
    });
  });

  group('simulación: las mismas reglas', () {
    late ControladorPublicidad sim;
    late DateTime ahora;
    setUp(() {
      ahora = DateTime(2026, 12, 7, 10);
      sim = ControladorPublicidad(
        RepositorioPublicidadSimulado(reloj: () => ahora),
      );
      addTearDown(sim.dispose);
    });

    test('con 150 de ejemplo no se puede pedir', () async {
      await sim.cargar();
      expect(sim.saldo, greaterThanOrEqualTo(30));
      expect(sim.puedePedirCreditos, isFalse);
      expect(
        sim.pedirCreditos,
        throwsA(
          isA<FalloPublicidad>().having(
            (f) => f.problema,
            'problema',
            ProblemaPublicidad.saldoSuficiente,
          ),
        ),
      );
    });

    test('con poco saldo regala 15 una vez al día y vuelve mañana', () async {
      await sim.cargar();
      sim.saldo = 10;
      expect(sim.puedePedirCreditos, isTrue);
      final r = sim.pedirCreditos();
      expect(r.regalo, 15);
      expect(sim.saldo, 25);
      expect(sim.movimientos.first.tipo, 'regalo');
      expect(sim.proximoPedido, DateTime(2026, 12, 8));

      sim.saldo = 5;
      expect(sim.puedePedirCreditos, isFalse);
      expect(
        sim.pedirCreditos,
        throwsA(
          isA<FalloPublicidad>().having(
            (f) => f.problema,
            'problema',
            ProblemaPublicidad.yaPedidoHoy,
          ),
        ),
      );

      ahora = DateTime(2026, 12, 8, 0, 1);
      expect(sim.puedePedirCreditos, isTrue);
      expect(sim.pedirCreditos().saldo, 20);
    });
  });

  group('la hoja y la pantalla', () {
    Future<void> abrirHoja(
      WidgetTester tester,
      ControladorPublicidadServidor f,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => mostrarHojaPedirCreditos(context, f),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('explica la regla, pide y confirma con el saldo nuevo', (
      tester,
    ) async {
      await tester.runAsync(c.cargar);
      await abrirHoja(tester, c);
      expect(find.textContaining('15 créditos'), findsWidgets);
      expect(find.textContaining('una vez al día'), findsOneWidget);
      expect(find.textContaining('menos de 30'), findsOneWidget);
      expect(find.textContaining('no se cobra nada'), findsOneWidget);
      expect(find.textContaining('WhatsApp'), findsNothing);

      await tester.tap(find.text('Pedir 15 créditos'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('MacIAs te regaló 15 créditos.'), findsOneWidget);
      expect(find.text('Ahora tienes 25 créditos.'), findsOneWidget);
      expect(mundo.veces('publicidad_pedir_creditos'), 1);
    });

    testWidgets('con saldo de sobra lo dice y no deja pedir', (tester) async {
      mundo.saldo = 150;
      await tester.runAsync(c.cargar);
      await abrirHoja(tester, c);
      expect(find.textContaining('Todavía tienes créditos'), findsOneWidget);
      expect(find.text('Pedir 15 créditos'), findsNothing);
      expect(find.text('Entendido'), findsOneWidget);
    });

    testWidgets('si ya pidió hoy, dice que vuelva mañana', (tester) async {
      mundo.pidioHoy = DateTime.utc(2026, 12, 7);
      await tester.runAsync(c.cargar);
      await abrirHoja(tester, c);
      expect(
        find.text('Hoy ya recibiste tus créditos. Vuelve mañana.'),
        findsOneWidget,
      );
      expect(find.text('Pedir 15 créditos'), findsNothing);
    });

    testWidgets('la pantalla ofrece "Pedir créditos" y no "Recargar"', (
      tester,
    ) async {
      await tester.runAsync(c.cargar);
      await tester.pumpWidget(
        MaterialApp(home: PantallaPublicidad(controlador: c, refresco: null)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pedir créditos'), findsOneWidget);
      expect(find.text('Recargar'), findsNothing);
      expect(find.text('Tus créditos'), findsOneWidget);
    });

    testWidgets('en modo oscuro la hoja se arma sin errores', (tester) async {
      await tester.runAsync(c.cargar);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: HojaPedirCreditos(fuente: c)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Pedir créditos'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('el flujo de crear publicidad con el servidor', () {
    Future<void> hastaConfirmar(WidgetTester tester) async {
      await tester.runAsync(c.cargar);
      await tester.pumpWidget(
        MaterialApp(
          home: FlujoCrearCampana(
            controlador: c,
            contenido: ContenidoAnuncio(
              nombreArchivo: 'brownies.jpg',
              bytes: Uint8List.fromList([1, 2, 3]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Brownies');
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Continuar'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Revisa y confirma'), findsOneWidget);
    }

    Future<void> programar(WidgetTester tester) async {
      await tester.tap(find.text('Programar campaña'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('programa y muestra que quedó lista', (tester) async {
      mundo.saldo = 150;
      await hastaConfirmar(tester);
      await programar(tester);
      expect(find.text('Campaña programada'), findsOneWidget);
      expect(mundo.veces('publicidad_programar'), 1);
    });

    testWidgets('sin créditos lleva a la duración y ofrece Pedir créditos', (
      tester,
    ) async {
      mundo.saldo = 150;
      await hastaConfirmar(tester);
      mundo.saldo = 3; // mientras tanto se quedó sin créditos
      mundo.alProgramar = (_) => _rechazo('SALDO_INSUFICIENTE');
      await programar(tester);
      expect(find.text('Campaña programada'), findsNothing);
      expect(find.textContaining('Te faltan'), findsWidgets);
      expect(find.text('¿Cuántas horas hoy?'), findsOneWidget);
      expect(find.text('Recargar créditos'), findsNothing);
    });

    testWidgets('una hora que se llenó lleva a Smart Timing', (tester) async {
      mundo.saldo = 150;
      await hastaConfirmar(tester);
      mundo.alProgramar = (_) => _rechazo('HORA_LLENA:11');
      await programar(tester);
      expect(find.text('Tus horas de hoy'), findsOneWidget);
      expect(find.textContaining('11:00 se llenaron'), findsOneWidget);
    });

    testWidgets('no habla de precios de prueba ni de WhatsApp', (tester) async {
      mundo.saldo = 150;
      await tester.runAsync(c.cargar);
      await tester.pumpWidget(
        MaterialApp(
          home: FlujoCrearCampana(
            controlador: c,
            contenido: ContenidoAnuncio(
              nombreArchivo: 'b.jpg',
              bytes: Uint8List.fromList([1]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Brownies');
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Continuar'));
        await tester.pumpAndSettle();
      }
      expect(find.text('¿Cuántas horas hoy?'), findsOneWidget);
      expect(find.textContaining('Precios de prueba'), findsNothing);
      expect(find.textContaining('WhatsApp'), findsNothing);
    });
  });
}
