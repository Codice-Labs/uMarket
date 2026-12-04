// Paso 8: los avisos de Partners dentro de la app. El modelo `Notificacion`
// con su `acuerdo_id`, a dónde lleva cada tipo, que un aviso nuevo vuelva a
// leer los acuerdos, y tocar el aviso en la lista de notificaciones.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/controlador_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/errores_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/recarga_por_avisos.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/problema_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/partners_compartido.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/destino_aviso_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners_local.dart';
import 'package:upsa_eat/funcionalidades/notificaciones/logica/controlador_notificaciones.dart';
import 'package:upsa_eat/funcionalidades/notificaciones/modelos/notificacion.dart';
import 'package:upsa_eat/funcionalidades/notificaciones/pantalla/pantalla_notificaciones.dart';
import 'package:upsa_eat/funcionalidades/pedidos/pantalla/pantalla_chat_pedido.dart';

import 'apoyo_pantallas_partners.dart';

/// El servidor de mentira que además tiene el chat vacío (para abrirlo).
class _Repo extends RepoFalsoPantallas {
  Object? falloAlPedirAcuerdo;

  @override
  Future<Acuerdo> acuerdo(String acuerdoId) async {
    final fallo = falloAlPedirAcuerdo;
    if (fallo != null) throw fallo;
    return super.acuerdo(acuerdoId);
  }

  @override
  Future<List<MensajePartners>> leerChat(String conversacionId) async => [];
}

/// La lista de avisos de mentira, con lo que hace la campana: reemplazar la
/// lista entera y avisar.
class _Avisos extends ChangeNotifier {
  var lista = <Notificacion>[];

  void poner(List<Notificacion> nueva) {
    lista = nueva;
    notifyListeners();
  }
}

Map<String, dynamic> _fila(
  String tipo, {
  String id = 'n1',
  String? acuerdoId,
  String? leidaEn,
}) => {
  'id': id,
  'type': tipo,
  'title': 'Título de $tipo',
  'body': 'Cuerpo',
  'created_at': '2026-12-03T14:00:00+00:00',
  'order_id': null,
  'store_id': null,
  'product_id': null,
  'acuerdo_id': acuerdoId,
  'read_at': leidaEn,
};

Notificacion _aviso(
  String tipo, {
  String id = 'n1',
  String? acuerdoId = acuerdoAna,
}) => Notificacion.desdeMapa(_fila(tipo, id: id, acuerdoId: acuerdoId));

const _tiposDePartners = [
  'partners_invitacion',
  'partners_respuesta',
  'partners_jornada',
  'partners_mensaje',
];
const _tiposDeAnuncio = [
  'anuncio_proximo',
  'anuncio_inicio',
  'anuncio_resultados',
];

void main() {
  setUpAll(cargarNunito);

  group('Notificacion.desdeMapa', () {
    test('lee acuerdo_id y lo conserva al marcarla leída', () {
      final n = Notificacion.desdeMapa(
        _fila('partners_invitacion', acuerdoId: acuerdoAna),
      );
      expect(n.acuerdoId, acuerdoAna);
      expect(n.tipo, 'partners_invitacion');
      expect(n.pedidoId, isNull);
      expect(n.localId, isNull);
      expect(n.productoId, isNull);

      final leida = n.comoLeida(DateTime.utc(2026, 12, 3, 15));
      expect(leida.acuerdoId, acuerdoAna);
      expect(leida.leida, isTrue);
    });

    test('sin acuerdo_id (un mensaje de antes de invitar) queda en null', () {
      final n = Notificacion.desdeMapa(_fila('partners_mensaje'));
      expect(n.acuerdoId, isNull);
    });

    test('las filas viejas, sin la columna, siguen leyéndose', () {
      final fila = _fila('pedido_recibido')..remove('acuerdo_id');
      final n = Notificacion.desdeMapa(fila);
      expect(n.acuerdoId, isNull);
      expect(n.tipo, 'pedido_recibido');
    });

    for (final tipo in [..._tiposDePartners, ..._tiposDeAnuncio]) {
      test('$tipo se lee y tiene su ícono', () {
        final n = Notificacion.desdeMapa(
          _fila(
              tipo,
              acuerdoId: tipo.startsWith('partners') ? acuerdoAna : null,
            )
            ..['title'] = null
            ..['body'] = null,
        );
        expect(n.tipo, tipo);
        // Título y cuerpo vacíos, nunca nulos.
        expect(n.titulo, '');
        expect(n.cuerpo, '');
        expect(
          n.icono,
          isNot(Icons.notifications_none_rounded),
          reason: 'el tipo nuevo no cae en el ícono genérico',
        );
      });
    }

    test(
      'el mensaje tiene un ícono propio, distinto de los demás de Partners',
      () {
        final iconos = {for (final t in _tiposDePartners) _aviso(t).icono};
        expect(iconos.length, _tiposDePartners.length);
      },
    );

    test('un tipo desconocido no rompe el ícono', () {
      expect(
        Notificacion.desdeMapa(_fila('algo_que_no_existe')).icono,
        Icons.notifications_none_rounded,
      );
    });
  });

  group('llevaAAlgunSitio', () {
    for (final tipo in _tiposDePartners) {
      test('$tipo lleva a algún sitio, con o sin acuerdo', () {
        expect(_aviso(tipo).llevaAAlgunSitio, isTrue);
        expect(_aviso(tipo, acuerdoId: null).llevaAAlgunSitio, isTrue);
        expect(_aviso(tipo).esDePartners, isTrue);
      });
    }

    test('un acuerdo solo ya es un destino', () {
      expect(_aviso('otro_tipo').llevaAAlgunSitio, isTrue);
    });

    for (final tipo in _tiposDeAnuncio) {
      test('$tipo no es de Partners y sin destino no lleva a ningún sitio', () {
        final n = _aviso(tipo, acuerdoId: null);
        expect(n.esDePartners, isFalse);
        expect(n.llevaAAlgunSitio, isFalse);
      });
    }

    test('lo de siempre sigue igual', () {
      expect(
        _aviso('pedido_recibido', acuerdoId: null).llevaAAlgunSitio,
        isFalse,
      );
      expect(
        _aviso('egresado_por_verificar', acuerdoId: null).llevaAAlgunSitio,
        isTrue,
      );
      final conPedido = Notificacion.desdeMapa(
        _fila('pedido_recibido')..['order_id'] = 'p1',
      );
      expect(conPedido.llevaAAlgunSitio, isTrue);
    });
  });

  group('a dónde lleva cada aviso', () {
    late _Repo repo;
    late ControladorPartners c;

    setUp(() {
      repo = _Repo();
      c = controladorDePrueba(repo);
      addTearDown(c.dispose);
    });

    test(
      'un mensaje de un acuerdo abre su chat, como dueño del local',
      () async {
        repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba()};
        final d = await resolverDestinoAvisoPartners(
          c,
          _aviso('partners_mensaje'),
        );
        expect(d, isA<ChatDeAviso>());
        final chat = d as ChatDeAviso;
        expect(chat.comoLocal, isTrue, reason: 'yo no soy el Partner de Ana');
        expect(chat.partnerId, anaId);
        expect(chat.conversacionId, conversacionAna);
        expect(chat.local.id, localId);
      },
    );

    test('un mensaje de un acuerdo abre su chat, como Partner', () async {
      repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba(partnerId: yoId)};
      final d = await resolverDestinoAvisoPartners(
        c,
        _aviso('partners_mensaje'),
      );
      final chat = d as ChatDeAviso;
      expect(chat.comoLocal, isFalse);
      expect(chat.partnerId, yoId);
      expect(chat.conversacionId, conversacionAna);
    });

    test('el Partner sin conversación conocida va a su pestaña, no a un chat '
        'que no puede abrir', () async {
      repo.acuerdoPorId = {
        acuerdoAna: acuerdoDePrueba(partnerId: yoId, conversacionId: null),
      };
      final d = await resolverDestinoAvisoPartners(
        c,
        _aviso('partners_mensaje'),
      );
      expect(d, isA<PestanaEstudianteDeAviso>());
    });

    test('una invitación lleva a la pestaña del estudiante', () async {
      repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba(partnerId: yoId)};
      final d = await resolverDestinoAvisoPartners(
        c,
        _aviso('partners_invitacion'),
      );
      expect(d, isA<PestanaEstudianteDeAviso>());
    });

    test(
      'la respuesta a una invitación lleva a Partners de Mi local',
      () async {
        repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba()};
        final d = await resolverDestinoAvisoPartners(
          c,
          _aviso('partners_respuesta'),
        );
        expect(d, isA<PestanaLocalDeAviso>());
        expect((d as PestanaLocalDeAviso).local.id, localId);
      },
    );

    test('el aviso de una jornada va según el papel en el acuerdo', () async {
      repo.acuerdoPorId = {
        acuerdoAna: acuerdoDePrueba(),
        acuerdoLuis: acuerdoDePrueba(id: acuerdoLuis, partnerId: yoId),
      };
      expect(
        await resolverDestinoAvisoPartners(c, _aviso('partners_jornada')),
        isA<PestanaLocalDeAviso>(),
      );
      expect(
        await resolverDestinoAvisoPartners(
          c,
          _aviso('partners_jornada', acuerdoId: acuerdoLuis),
        ),
        isA<PestanaEstudianteDeAviso>(),
      );
    });

    test('lo ya cargado no se vuelve a pedir', () async {
      repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba()};
      await resolverDestinoAvisoPartners(c, _aviso('partners_respuesta'));
      await resolverDestinoAvisoPartners(c, _aviso('partners_respuesta'));
      expect(repo.veces('acuerdo'), 1);
    });

    test('un mensaje sin acuerdo abre la conversación con mensajes sin leer '
        'de la bandeja', () async {
      repo.conversaciones = [
        ConversacionPartners(
          id: 'c-leida',
          local: localDePrueba,
          partnerId: luisId,
          partnerNombre: 'Luis Paz',
          sinLeer: 0,
        ),
        ConversacionPartners(
          id: conversacionAna,
          local: localDePrueba,
          partnerId: yoId,
          partnerNombre: 'Yo Mismo',
          sinLeer: 2,
        ),
      ];
      final d = await resolverDestinoAvisoPartners(
        c,
        _aviso('partners_mensaje', acuerdoId: null),
      );
      final chat = d as ChatDeAviso;
      expect(chat.conversacionId, conversacionAna);
      expect(
        chat.comoLocal,
        isFalse,
        reason: 'el Partner de esa conversación soy yo',
      );
    });

    test('un mensaje sin acuerdo ni nada sin leer va a la pestaña', () async {
      final d = await resolverDestinoAvisoPartners(
        c,
        _aviso('partners_mensaje', acuerdoId: null),
      );
      expect(d, isA<PestanaEstudianteDeAviso>());
    });

    test('un aviso de un acuerdo que ya no se puede ver no lleva a ningún '
        'sitio', () async {
      repo.falloAlPedirAcuerdo = errorDelServidor('SIN_PERMISO');
      final d = await resolverDestinoAvisoPartners(
        c,
        _aviso('partners_respuesta'),
      );
      expect(d, isA<AvisoSinDestinoPartners>());
    });

    test('sin red lanza el fallo, no lo confunde con un aviso viejo', () async {
      repo.falloAlPedirAcuerdo = TimeoutException('lento');
      await expectLater(
        resolverDestinoAvisoPartners(c, _aviso('partners_respuesta')),
        throwsA(
          isA<FalloPartners>().having(
            (f) => f.problema,
            'problema',
            ProblemaAcuerdo.sinConexion,
          ),
        ),
      );
    });
  });

  group('un aviso nuevo vuelve a leer lo cargado', () {
    late _Repo repo;
    late _Avisos avisos;
    late ControladorPartners c;

    ControladorPartners armar() => ControladorPartners(
      repositorio: repo,
      fotos: fotosDePrueba(),
      reloj: relojDePrueba,
      avisos: avisos,
      leerAvisos: () => avisos.lista,
    );

    setUp(() {
      repo = _Repo();
      avisos = _Avisos();
      c = armar();
      addTearDown(() => c.dispose());
    });

    Future<void> asentar() async {
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('el estudiante y el local cargados se leen otra vez', () async {
      await c.cargarEstudiante();
      await c.cargarLocal(localDePrueba);
      expect(repo.veces('miEstado'), 1);
      expect(repo.veces('delLocal'), 1);

      avisos.poner([_aviso('partners_invitacion')]);
      await asentar();

      expect(repo.veces('miEstado'), 2);
      expect(repo.veces('delLocal'), 2);
    });

    test(
      'el mismo aviso no recarga dos veces, aunque la lista se reemplace',
      () async {
        await c.cargarEstudiante();
        avisos.poner([_aviso('partners_respuesta')]);
        await asentar();
        expect(repo.veces('miEstado'), 2);

        // La campana vuelve a pedir la lista (ahora el aviso figura leído).
        avisos.poner([
          Notificacion.desdeMapa(
            _fila(
              'partners_respuesta',
              acuerdoId: acuerdoAna,
              leidaEn: '2026-12-03T15:00:00+00:00',
            ),
          ),
        ]);
        await asentar();
        expect(repo.veces('miEstado'), 2);

        // Otro aviso, otra lectura.
        avisos.poner([
          _aviso('partners_respuesta'),
          _aviso('partners_jornada', id: 'n2'),
        ]);
        await asentar();
        expect(repo.veces('miEstado'), 3);
      },
    );

    test('lo que no es de Partners, y los avisos de vista previa, no '
        'recargan', () async {
      await c.cargarEstudiante();
      avisos.poner([
        _aviso('pedido_recibido', id: 'a', acuerdoId: null),
        _aviso('anuncio_inicio', id: 'b', acuerdoId: null),
        _aviso('partners_respuesta', id: 'sim:partners:1'),
      ]);
      await asentar();
      expect(repo.veces('miEstado'), 1);
    });

    test('sin nada cargado no pide nada', () async {
      avisos.poner([_aviso('partners_invitacion')]);
      await asentar();
      expect(repo.veces('miEstado'), 0);
      expect(repo.veces('delLocal'), 0);
      expect(repo.veces('misConversaciones'), 0);
    });

    test(
      'un mensaje relee la bandeja solo si alguien ya la había abierto',
      () async {
        avisos.poner([_aviso('partners_mensaje')]);
        await asentar();
        expect(repo.veces('misConversaciones'), 0);

        await c.cargarBandeja();
        expect(repo.veces('misConversaciones'), 1);
        avisos.poner([
          _aviso('partners_mensaje'),
          _aviso('partners_mensaje', id: 'n2'),
        ]);
        await asentar();
        expect(repo.veces('misConversaciones'), 2);
      },
    );

    test('un fallo al releer no deja error ni rompe nada', () async {
      await c.cargarEstudiante();
      repo.alMiEstado = () => Future.error(TimeoutException('lento'));
      avisos.poner([_aviso('partners_invitacion')]);
      await asentar();
      expect(c.falloCarga, isNull);
      expect(c.estoyInscrito, isTrue, reason: 'lo que había sigue ahí');
    });

    test('al cambiar de cuenta los avisos de antes vuelven a contar', () async {
      await c.cargarEstudiante();
      avisos.poner([_aviso('partners_invitacion')]);
      await asentar();
      expect(repo.veces('miEstado'), 2);

      c.limpiar();
      await c.cargarEstudiante();
      expect(repo.veces('miEstado'), 3);
      avisos.poner([_aviso('partners_invitacion')]);
      await asentar();
      expect(repo.veces('miEstado'), 4);
    });

    test('tras dispose ya no escucha los avisos', () async {
      await c.cargarEstudiante();
      c.dispose();
      avisos.poner([_aviso('partners_invitacion')]);
      await asentar();
      expect(repo.veces('miEstado'), 1);
      // El addTearDown vuelve a llamar a dispose: la segunda no debe fallar
      // aquí, así que se arma otro para el resto.
      c = armar();
    });
  });

  group('RecargaPorAvisos', () {
    test('cuenta cada aviso una vez y avisa si hay un mensaje', () {
      final avisos = _Avisos();
      final llegadas = <bool>[];
      final r = RecargaPorAvisos(
        avisos: avisos,
        leer: () => avisos.lista,
        alLlegar: ({required hayMensaje}) => llegadas.add(hayMensaje),
      );
      avisos.poner([_aviso('partners_invitacion')]);
      avisos.poner([_aviso('partners_invitacion')]);
      avisos.poner([
        _aviso('partners_invitacion'),
        _aviso('partners_mensaje', id: 'm'),
      ]);
      expect(llegadas, [false, true]);

      r.limpiar();
      avisos.poner([_aviso('partners_invitacion')]);
      expect(llegadas, [false, true, false]);

      r.dispose();
      avisos.poner([_aviso('partners_jornada', id: 'z')]);
      expect(llegadas.length, 3);
    });
  });

  group('tocar el aviso en la lista de notificaciones', () {
    late _Repo repo;
    late ControladorPartners c;
    final notificaciones = ControladorNotificaciones.instancia;

    setUpAll(() async {
      // Sin sesión: la lista no pide nada al servidor.
      SharedPreferences.setMockInitialValues({});
      try {
        await Supabase.initialize(
          url: 'https://ejemplo.supabase.co',
          publishableKey: 'clave-de-prueba',
          authOptions: const FlutterAuthClientOptions(
            autoRefreshToken: false,
            detectSessionInUri: false,
          ),
        );
      } catch (_) {
        // Ya estaba iniciado.
      }
    });

    setUp(() {
      repo = _Repo();
      c = controladorDePrueba(repo);
      PartnersCompartido.fuente = c;
      addTearDown(() {
        notificaciones.notificaciones = const [];
        PartnersCompartido.usarSimulacion();
        c.dispose();
      });
    });

    for (final oscuro in [false, true]) {
      final tema = oscuro ? 'Noche' : 'claro';

      testWidgets('un mensaje abre el chat del acuerdo, $tema', (tester) async {
        repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba()};
        notificaciones.notificaciones = [_aviso('partners_mensaje')];
        await montar(tester, const PantallaNotificaciones(), oscuro: oscuro);
        await avanzar(tester);

        await tester.tap(find.text('Título de partners_mensaje'));
        await avanzar(tester);

        expect(find.byType(PantallaChatPedido), findsOneWidget);
        expect(repo.veces('escucharChat'), greaterThan(0));
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('una invitación abre la pestaña del estudiante, $tema', (
        tester,
      ) async {
        repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba(partnerId: yoId)};
        notificaciones.notificaciones = [_aviso('partners_invitacion')];
        await montar(tester, const PantallaNotificaciones(), oscuro: oscuro);
        await avanzar(tester);

        await tester.tap(find.text('Título de partners_invitacion'));
        await avanzar(tester);

        expect(find.byType(PantallaPartners), findsOneWidget);
        expect(find.text('Umarket Partners'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('la respuesta abre Partners de Mi local, $tema', (
        tester,
      ) async {
        repo.acuerdoPorId = {acuerdoAna: acuerdoDePrueba()};
        notificaciones.notificaciones = [_aviso('partners_respuesta')];
        await montar(tester, const PantallaNotificaciones(), oscuro: oscuro);
        await avanzar(tester);

        await tester.tap(find.text('Título de partners_respuesta'));
        await avanzar(tester);

        expect(find.byType(PantallaPartnersLocal), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });
    }

    testWidgets('si no hay red lo dice y no abre nada', (tester) async {
      repo.falloAlPedirAcuerdo = TimeoutException('lento');
      notificaciones.notificaciones = [_aviso('partners_respuesta')];
      await montar(tester, const PantallaNotificaciones());
      await avanzar(tester);

      await tester.tap(find.text('Título de partners_respuesta'));
      await avanzar(tester);

      expect(find.byType(PantallaPartnersLocal), findsNothing);
      expect(find.text(ProblemaAcuerdo.sinConexion.texto), findsOneWidget);
      await desmontar(tester);
    });

    testWidgets('un acuerdo que ya no existe dice que no está disponible', (
      tester,
    ) async {
      repo.falloAlPedirAcuerdo = errorDelServidor('ACUERDO_INEXISTENTE');
      notificaciones.notificaciones = [_aviso('partners_jornada')];
      await montar(tester, const PantallaNotificaciones());
      await avanzar(tester);

      await tester.tap(find.text('Título de partners_jornada'));
      await avanzar(tester);

      expect(find.text('Esto ya no está disponible.'), findsOneWidget);
      await desmontar(tester);
    });
  });
}
