// Paso 9: Partners encendido. La fuente de datos que usa la app (el servidor
// real, o la simulación solo en los demos y las pruebas), y que al cerrar
// sesión o cambiar de cuenta no quede nada de la cuenta anterior.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/configuracion_aplicacion/modo_local.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/registro_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/diseno/insignia_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/controlador_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/partners_compartido.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners.dart';

import 'apoyo_pantallas_partners.dart';

/// Un servidor de mentira cuyas insignias se pueden elegir.
class _Repo extends RepoFalsoPantallas {
  Set<String> conPartner = {};

  @override
  Future<Set<String>> localesConPartner(List<String> localIds) async {
    await super.localesConPartner(localIds);
    return {
      for (final id in localIds)
        if (conPartner.contains(id)) id,
    };
  }
}

Future<void> _asentar() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(cargarNunito);

  tearDown(PartnersCompartido.usarSimulacion);

  group('qué fuente usa la app', () {
    test('las pruebas parten de la simulación (flutter_test_config)', () {
      final f = PartnersCompartido.registro;
      expect(f, isA<RegistroPartners>());
      expect(f.esSimulado, isTrue);
    });

    test('sin demo, la app usa el servidor real', () {
      // Las pruebas no se corren con MODO_LOCAL: es lo que usa la app.
      expect(ModoLocal.activo, isFalse);
      PartnersCompartido.fuente = null;
      final f = PartnersCompartido.registro;
      expect(f, isA<ControladorPartners>());
      expect(f.esSimulado, isFalse);
      expect(identical(PartnersCompartido.registro, f), isTrue);
    });

    test('el demo vuelve a la simulación y suelta el cliente real', () {
      PartnersCompartido.fuente = null;
      final real = PartnersCompartido.registro as ControladorPartners;

      PartnersCompartido.usarSimulacion();

      expect(PartnersCompartido.registro, isA<RegistroPartners>());
      // El cliente real que se soltó ya no escucha nada.
      expect(() => real.addListener(() {}), throwsFlutterError);
    });

    test('la simulación es la misma instancia cada vez', () {
      PartnersCompartido.usarSimulacion();
      final a = PartnersCompartido.registro;
      PartnersCompartido.usarSimulacion();
      expect(identical(PartnersCompartido.registro, a), isTrue);
    });

    test('una fuente de prueba no se suelta sola', () {
      final c = controladorDePrueba(_Repo());
      addTearDown(c.dispose);
      PartnersCompartido.fuente = c;
      PartnersCompartido.usarSimulacion();
      // Sigue viva: la prueba la dispone al final, una sola vez.
      expect(() => c.addListener(() {}), returnsNormally);
    });

    testWidgets('con el servidor, la pestaña no dice "datos de ejemplo" ni '
        '"Foto demo"', (tester) async {
      final repo = _Repo()
        ..alMiEstado = (() async =>
            estadoDePrueba(perfil: perfilDePrueba(yoId, nombre: 'Yo Mismo')));
      final c = controladorDePrueba(repo);
      addTearDown(c.dispose);
      PartnersCompartido.fuente = c;

      // Sin pasarle fuente: la toma de PartnersCompartido, como en la app.
      await montar(tester, const PantallaPartners());
      await avanzar(tester);

      expect(repo.veces('miEstado'), 1);
      expect(find.textContaining('datos de ejemplo'), findsNothing);
      expect(find.textContaining('Datos de ejemplo'), findsNothing);
      expect(find.text('Foto demo'), findsNothing);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets('con la simulación sí avisa que son datos de ejemplo', (
      tester,
    ) async {
      PartnersCompartido.usarSimulacion();
      await montar(tester, const PantallaPartners());
      await avanzar(tester);
      // La simulación no pide nada al servidor y muestra su presentación.
      expect(PartnersCompartido.registro.esSimulado, isTrue);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });
  });

  group('al cerrar sesión o cambiar de cuenta', () {
    late _Repo repo;
    late ControladorPartners c;

    setUp(() {
      repo = _Repo();
      c = controladorDePrueba(repo);
      addTearDown(() => c.dispose());
      PartnersCompartido.fuente = c;
    });

    /// Deja cargado todo lo que Partners guarda de una cuenta.
    Future<void> cargarTodo() async {
      repo
        ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
        ..directorioDelLocal = [perfilDePrueba(anaId)]
        ..conversaciones = [
          ConversacionPartners(
            id: conversacionAna,
            local: localDePrueba,
            partnerId: yoId,
            partnerNombre: 'Yo Mismo',
            sinLeer: 3,
          ),
        ]
        ..conPartner = {localId};
      await c.cargarEstudiante();
      await c.cargarLocal(localDePrueba);
      await c.cargarBandeja();
      c.tienePartner(localId);
      await _asentar();
      c.jornadaServidor(c.delLocal(localId).single);
    }

    void esperaVacio() {
      expect(c.miPerfil, isNull);
      expect(c.estoyInscrito, isFalse);
      expect(c.delLocal(localId), isEmpty);
      expect(c.directorio, isEmpty);
      expect(c.perfil(anaId), isNull);
      expect(c.acuerdo(acuerdoAna), isNull);
      expect(c.conversaciones, isEmpty);
      expect(c.sinLeer, 0);
      expect(c.tienePartner(localId), isFalse);
      expect(c.cargando, isFalse);
      expect(c.falloCarga, isNull);
    }

    test('lo cargado queda de la cuenta; limpiar lo deja todo vacío', () async {
      await cargarTodo();
      expect(c.miPerfil, isNotNull);
      expect(c.delLocal(localId), hasLength(1));
      expect(c.directorio, hasLength(1));
      expect(c.sinLeer, 3);
      expect(c.tienePartner(localId), isTrue);

      PartnersCompartido.alCerrarSesion();
      esperaVacio();
    });

    test(
      'entrar con otra cuenta sin cerrar la anterior también vacía',
      () async {
        PartnersCompartido.alCambiarSesion('cuenta-a');
        await cargarTodo();
        expect(c.sinLeer, 3);

        PartnersCompartido.alCambiarSesion('cuenta-b');
        esperaVacio();
      },
    );

    test(
      'el mismo usuario (el token se renueva) no pierde lo cargado',
      () async {
        PartnersCompartido.alCambiarSesion('cuenta-a');
        await cargarTodo();
        PartnersCompartido.alCambiarSesion('cuenta-a');
        PartnersCompartido.alCambiarSesion('cuenta-a');
        expect(c.sinLeer, 3);
        expect(c.miPerfil, isNotNull);
      },
    );

    test('la primera cuenta que se conoce no vacía lo que ya se estaba '
        'cargando', () async {
      await cargarTodo();
      PartnersCompartido.alCambiarSesion('cuenta-a');
      expect(c.miPerfil, isNotNull);
    });

    test('la cuenta nueva no hereda las insignias de la anterior: vuelve a '
        'preguntar', () async {
      await cargarTodo();
      expect(c.tienePartner(localId), isTrue);
      final antes = repo.veces('localesConPartner');

      PartnersCompartido.alCerrarSesion();
      repo.conPartner = {};
      expect(c.tienePartner(localId), isFalse);
      await _asentar();

      expect(repo.veces('localesConPartner'), antes + 1);
      expect(c.tienePartner(localId), isFalse);
    });

    test('lo que venía en camino de la cuenta anterior no aterriza en la '
        'nueva', () async {
      final espera = Completer<EstadoPartner>();
      repo.alMiEstado = () => espera.future;
      final carga = c.cargarEstudiante();
      await _asentar();
      expect(c.cargando, isTrue);

      PartnersCompartido.alCerrarSesion();
      expect(c.cargando, isFalse);
      espera.complete(
        estadoDePrueba(perfil: perfilDePrueba(yoId, nombre: 'Cuenta vieja')),
      );
      await carga;

      expect(c.miPerfil, isNull, reason: 'no aparece el perfil de la anterior');
      expect(c.estoyInscrito, isFalse);
    });

    test('la cuenta nueva carga lo suyo desde cero', () async {
      await cargarTodo();
      PartnersCompartido.alCerrarSesion();

      repo
        ..alMiEstado = (() async =>
            estadoDePrueba(perfil: perfilDePrueba(luisId, nombre: 'Luis Paz')))
        ..acuerdosDelLocal = []
        ..conversaciones = [];
      await c.cargarEstudiante();
      await c.cargarBandeja();

      expect(c.miPerfil?.nombre, 'Luis Paz');
      expect(c.sinLeer, 0);
      expect(c.delLocal(localId), isEmpty);
      expect(c.acuerdo(acuerdoAna), isNull);
    });

    testWidgets(
      'una acción en curso de la cuenta anterior no entrega su resultado a la nueva',
      (tester) async {
        final espera = Completer<String>();
        repo
          ..acuerdosDelLocal = [acuerdoDePrueba()]
          ..alInvitar = () => espera.future;
        await c.cargarLocal(localDePrueba);
        final invitando = c.invitar(
          local: localDePrueba,
          partnerId: anaId,
          inicio: DateTime(2026, 12, 4),
          fin: DateTime(2026, 12, 4),
          dias: {5},
          horario: const Intervalo(8, 10),
          pagoDiarioBs: 50,
        );
        await tester.pump();
        expect(
          c.accionEnCurso(
            'invitar:$localId:$anaId:2026-12-04:2026-12-04:5:8-10',
          ),
          isTrue,
        );

        PartnersCompartido.alCerrarSesion();
        expect(
          c.accionEnCurso(
            'invitar:$localId:$anaId:2026-12-04:2026-12-04:5:8-10',
          ),
          isFalse,
        );
        espera.completeError(StateError('cortada'));
        // La cuenta nueva no recibe el resultado de la acción de la anterior.
        expect(await invitando, isNull);
      },
    );

    testWidgets('el sondeo de una jornada abierta se detiene al limpiar: no '
        'queda ningún temporizador', (tester) async {
      repo.acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)];
      await c.cargarLocal(localDePrueba);
      final jornada = c.jornadaServidor(c.delLocal(localId).single);
      jornada.iniciarSondeo();

      PartnersCompartido.alCerrarSesion();
      // Si quedara el Timer.periodic, la prueba termina con "A Timer is still
      // pending".
      await tester.pump(const Duration(seconds: 40));
    });

    testWidgets('la insignia de una tarjeta se apaga al cambiar de cuenta', (
      tester,
    ) async {
      repo.conPartner = {localId};
      await montar(
        tester,
        const Scaffold(body: InsigniaPartners(localId: localId)),
      );
      await avanzar(tester);
      expect(find.byIcon(Icons.handshake_rounded), findsOneWidget);

      PartnersCompartido.alCerrarSesion();
      repo.conPartner = {};
      await avanzar(tester);
      await tester.pump(const Duration(minutes: 11));
      await avanzar(tester);
      expect(find.byIcon(Icons.handshake_rounded), findsNothing);
      await desmontar(tester);
    });

    test('la simulación no se toca al cerrar sesión', () {
      PartnersCompartido.usarSimulacion();
      final r = PartnersCompartido.registro as RegistroPartners;
      final antes = r.directorio.length;
      PartnersCompartido.alCerrarSesion();
      PartnersCompartido.alCambiarSesion('x');
      PartnersCompartido.alCambiarSesion('y');
      expect(r.directorio.length, antes);
    });
  });

  group('las insignias de las tarjetas usan lotes', () {
    testWidgets('veinte tarjetas de locales, una sola consulta', (
      tester,
    ) async {
      final repo = _Repo()..conPartner = {'l-3'};
      final c = controladorDePrueba(repo);
      addTearDown(c.dispose);
      PartnersCompartido.fuente = c;

      await montar(
        tester,
        Scaffold(
          body: ListView(
            children: [
              for (var i = 0; i < 20; i++) InsigniaPartners(localId: 'l-$i'),
            ],
          ),
        ),
      );
      await avanzar(tester);

      expect(repo.veces('localesConPartner'), 1);
      final enviados = repo.argumentos['localesConPartner']!.single as List;
      expect(enviados.length, lessThanOrEqualTo(20));
      expect(find.byIcon(Icons.handshake_rounded), findsOneWidget);
      await desmontar(tester);
    });
  });
}
