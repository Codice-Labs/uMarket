// Paso 6: las pantallas de Partners con el servidor (un ControladorPartners
// sobre un repositorio falso). Claro y Noche, en un teléfono de 320 px.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/elementos_compartidos/estados_aplicacion/esqueleto_carga.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/diseno/fallo_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/errores_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/problema_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/acciones_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/chat_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_jornada.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners_local.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/piezas_partners.dart';

import 'apoyo_pantallas_partners.dart';

const _sinConexion = 'Sin conexión. Revisa tu internet e intenta de nuevo.';

void main() {
  setUpAll(cargarNunito);

  for (final oscuro in [false, true]) {
    final tema = oscuro ? 'Noche' : 'claro';

    group('con servidor, $tema, 320 px', () {
      testWidgets('el estudiante no ve "Foto demo" ni "datos de ejemplo"', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() async => estadoDePrueba(
            acuerdos: [
              acuerdoDePrueba(
                partnerId: yoId,
                estado: EstadoAcuerdo.aceptada,
                dias: {1, 2, 3, 4, 5, 6, 7},
                fin: DateTime(2026, 12, 31),
              ),
            ],
          ));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(tester, PantallaPartners(registro: c), oscuro: oscuro);
        await avanzar(tester);

        expect(find.text('Mis colaboraciones'), findsOneWidget);
        expect(find.text('Foto demo'), findsNothing);
        expect(find.textContaining('ejemplo'), findsNothing);
        expect(find.byType(FotoCarnet), findsWidgets);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('sin inscribir: presentación sin aviso de ejemplo', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() async => EstadoPartner(
            inscrito: false,
            hoy: hoyDePrueba,
            acuerdos: const [],
          ));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(tester, PantallaPartners(registro: c), oscuro: oscuro);
        await avanzar(tester);

        expect(find.text('Inscribirme'), findsOneWidget);
        expect(find.textContaining('ejemplo'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('Mi local: directorio con fotos del servidor, sin demo', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..directorioDelLocal = [
            perfilDePrueba(anaId, valoraciones: _valoraciones),
            perfilDePrueba(luisId, nombre: 'Luis Paz'),
          ]
          ..acuerdosDelLocal = [
            // Una invitación vencida: se ve cancelada, no "esperando".
            acuerdoDePrueba(
              estado: EstadoAcuerdo.invitada,
              visible: EstadoAcuerdo.cancelada,
            ),
          ];
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          PantallaPartnersLocal(local: localDePrueba, registro: c),
          oscuro: oscuro,
          tamano: const Size(320, 2600),
        );
        await avanzar(tester);

        expect(find.text('Buscar Partners'), findsOneWidget);
        expect(find.text('Ana Rojas'), findsOneWidget);
        expect(find.text('Luis Paz'), findsOneWidget);
        expect(find.text('Foto demo'), findsNothing);
        expect(find.textContaining('ejemplo'), findsNothing);
        expect(find.text('Esperando respuesta'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('Mi local sin estudiantes: lo dice', (tester) async {
        final repo = RepoFalsoPantallas();
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          PantallaPartnersLocal(local: localDePrueba, registro: c),
          oscuro: oscuro,
        );
        await avanzar(tester);

        expect(find.text('Todavía no hay estudiantes inscritos.'), findsOne);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('Mi local: una jornada por Partner, no solo la primera', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [
            acuerdoDePrueba(),
            acuerdoDePrueba(
              id: acuerdoLuis,
              partnerId: luisId,
              partnerNombre: 'Luis Paz',
              horario: const Intervalo(14, 18),
            ),
          ];
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          PantallaPartnersLocal(local: localDePrueba, registro: c),
          oscuro: oscuro,
          tamano: const Size(320, 1800),
        );
        await avanzar(tester);

        expect(find.text('Ana Rojas vende hoy'), findsOneWidget);
        expect(find.text('Luis Paz vende hoy'), findsOneWidget);
        // Sin productos entregados, el dueño lo ve y puede entregar.
        expect(
          find.text('Sin productos entregados. Toca para entregar.'),
          findsNWidgets(2),
        );
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('invitación vencida: no se ve ni se puede aceptar', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() async => estadoDePrueba(
            acuerdos: [
              acuerdoDePrueba(
                partnerId: yoId,
                estado: EstadoAcuerdo.invitada,
                visible: EstadoAcuerdo.cancelada,
              ),
            ],
          ));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(tester, PantallaPartners(registro: c), oscuro: oscuro);
        await avanzar(tester);
        expect(find.text('Una invitación'), findsNothing);
        expect(find.text('Aceptar'), findsNothing);

        // Y en el chat, la tarjeta figura cancelada, sin botones.
        await montar(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: TarjetaInvitacion(
                registro: c,
                acuerdoId: acuerdoAna,
                comoLocal: false,
              ),
            ),
          ),
          oscuro: oscuro,
        );
        await avanzar(tester);
        expect(find.text('Invitación a colaborar'), findsOneWidget);
        expect(find.text(EstadoAcuerdo.cancelada.etiqueta), findsOneWidget);
        expect(find.text('Aceptar'), findsNothing);
        expect(find.text('Rechazar'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('aceptar: los botones quedan sin tocar mientras responde', (
        tester,
      ) async {
        final espera = Completer<Acuerdo>();
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() async => estadoDePrueba(
            acuerdos: [
              acuerdoDePrueba(partnerId: yoId, estado: EstadoAcuerdo.invitada),
            ],
          ))
          ..alResponder = ((_) => espera.future);
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarEstudiante();
        await montar(
          tester,
          Scaffold(
            body: SingleChildScrollView(
              child: TarjetaInvitacion(
                registro: c,
                acuerdoId: acuerdoAna,
                comoLocal: false,
              ),
            ),
          ),
          oscuro: oscuro,
        );
        await avanzar(tester);

        final aceptar = find.widgetWithText(FilledButton, 'Aceptar');
        final rechazar = find.widgetWithText(OutlinedButton, 'Rechazar');
        expect(tester.widget<FilledButton>(aceptar).onPressed, isNotNull);

        await tester.tap(aceptar);
        await tester.pump();
        expect(tester.widget<FilledButton>(aceptar).onPressed, isNull);
        expect(tester.widget<OutlinedButton>(rechazar).onPressed, isNull);

        // Un segundo toque no manda otra respuesta.
        await tester.tap(aceptar, warnIfMissed: false);
        await tester.pump();
        expect(repo.veces('responder'), 1);

        repo.alMiEstado = () async => estadoDePrueba(
          acuerdos: [
            acuerdoDePrueba(partnerId: yoId, estado: EstadoAcuerdo.aceptada),
          ],
        );
        espera.complete(
          acuerdoDePrueba(partnerId: yoId, estado: EstadoAcuerdo.aceptada),
        );
        await avanzar(tester);
        expect(find.text('Aceptar'), findsNothing);
        expect(find.text(EstadoAcuerdo.aceptada.etiqueta), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('un fallo de red al aceptar se dice en español', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() async => estadoDePrueba(
            acuerdos: [
              acuerdoDePrueba(partnerId: yoId, estado: EstadoAcuerdo.invitada),
            ],
          ))
          ..alResponder = ((_) => Future.error(const SocketException('x')));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarEstudiante();
        await montar(
          tester,
          Scaffold(
            body: TarjetaInvitacion(
              registro: c,
              acuerdoId: acuerdoAna,
              comoLocal: false,
            ),
          ),
          oscuro: oscuro,
        );
        await avanzar(tester);
        await tester.tap(find.text('Aceptar'));
        await avanzar(tester);

        expect(find.text(_sinConexion), findsOneWidget);
        // Y se puede volver a intentar.
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Aceptar'),
              )
              .onPressed,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('la hoja de invitación ofrece solo los próximos 7 días', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..directorioDelLocal = [perfilDePrueba(anaId)];
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        await montar(
          tester,
          Scaffold(
            body: HojaInvitacion(
              registro: c,
              local: localDePrueba,
              partner: c.directorio.single,
            ),
          ),
          oscuro: oscuro,
          tamano: const Size(2400, 1400),
        );
        await avanzar(tester);

        expect(find.byType(ChoiceChip), findsNWidgets(7));
        expect(find.text('Hoy'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('enviar la invitación: botón sin tocar mientras responde', (
        tester,
      ) async {
        final espera = Completer<String>();
        final repo = RepoFalsoPantallas()
          ..directorioDelLocal = [perfilDePrueba(anaId)]
          ..alInvitar = (() => espera.future);
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        await montarEmpujada(
          tester,
          (_) => Scaffold(
            body: HojaInvitacion(
              registro: c,
              local: localDePrueba,
              partner: c.directorio.single,
            ),
          ),
          oscuro: oscuro,
          tamano: const Size(320, 1600),
        );
        await avanzar(tester);

        final boton = find.widgetWithText(FilledButton, 'Enviar invitación');
        await tester.ensureVisible(boton);
        await tester.tap(boton);
        await tester.pump();
        final enviando = find.widgetWithText(FilledButton, 'Enviando…');
        expect(enviando, findsOneWidget);
        expect(tester.widget<FilledButton>(enviando).onPressed, isNull);
        expect(repo.veces('invitar'), 1);

        espera.complete(acuerdoAna);
        await avanzar(tester);
        expect(find.text('Enviando…'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('vender: botón sin tocar y reintento con la misma clave', (
        tester,
      ) async {
        final espera = Completer<String>();
        var intento = 0;
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..alRegistrarVenta = ((p, cantidad, metodo, clave) {
            intento++;
            if (intento == 1) {
              return Future.error(const SocketException('se cayó'));
            }
            return espera.future;
          });
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montarEmpujada(
          tester,
          (_) => PantallaJornada(
            jornada: c.jornada(a),
            partnerNombre: 'Ana Rojas',
            local: localDePrueba.nombre,
            inicio: DateTime(2026, 12, 3, 8),
            esPropietario: false,
          ),
          oscuro: oscuro,
        );
        await avanzar(tester);

        await tester.tap(find.text('Salteña'));
        await avanzar(tester);
        final registrar = find.widgetWithText(FilledButton, 'Registrar Bs 9');
        await tester.tap(registrar);
        await avanzar(tester);

        // Primer intento: se cayó la red. Se dice y se puede reintentar.
        expect(find.text(_sinConexion), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Registrar Bs 9'), findsOne);

        await tester.tap(find.widgetWithText(FilledButton, 'Registrar Bs 9'));
        await tester.pump();
        final registrando = find.widgetWithText(FilledButton, 'Registrando…');
        expect(registrando, findsOneWidget);
        expect(tester.widget<FilledButton>(registrando).onPressed, isNull);

        espera.complete('venta-1');
        await avanzar(tester);
        expect(find.text('Venta registrada.'), findsOneWidget);
        expect(repo.clavesDeVenta, hasLength(2));
        expect(
          repo.clavesDeVenta.first,
          repo.clavesDeVenta.last,
          reason: 'el reintento usa la misma clave: no duplica la venta',
        );
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('cerrar caja: botón sin tocar mientras responde', (
        tester,
      ) async {
        final espera = Completer<JornadaPartners>();
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..alCerrar = (() => espera.future);
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        final j = c.jornadaServidor(a);
        await j.cargar();
        await montarEmpujada(
          tester,
          (_) => PantallaCierreJornada(jornada: j),
          oscuro: oscuro,
        );
        await avanzar(tester);

        await tester.enterText(find.byType(TextField), '0');
        await tester.pump();
        final cerrar = find.widgetWithText(FilledButton, 'Cerrar jornada');
        await tester.ensureVisible(cerrar);
        await tester.tap(cerrar);
        await tester.pump();
        final cerrando = find.widgetWithText(FilledButton, 'Cerrando…');
        expect(cerrando, findsOneWidget);
        expect(tester.widget<FilledButton>(cerrando).onPressed, isNull);

        espera.complete(jornadaDePrueba(abierta: false));
        await avanzar(tester);
        expect(repo.veces('cerrarJornada'), 1);
        expect(find.text('Cerrar jornada'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('jornada cerrada sola: no inventa un efectivo contado', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..alJornada = (() => jornadaDePrueba(
            abierta: false,
            cierre: const CierreJornada(
              efectivoEsperadoBs: 40,
              efectivoContadoBs: 40,
              qrBs: 10,
              devueltas: {'jp1': 4},
              autocerrada: true,
            ),
          ));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(
          tester,
          PantallaJornada(
            jornada: c.jornada(a),
            partnerNombre: 'Ana Rojas',
            local: localDePrueba.nombre,
            inicio: DateTime(2026, 12, 3, 8),
            esPropietario: false,
          ),
          oscuro: oscuro,
          tamano: const Size(320, 1600),
        );
        await avanzar(tester);

        expect(
          find.text('Se cerró sola a medianoche; nadie contó el efectivo.'),
          findsOneWidget,
        );
        expect(find.text('La caja cuadra'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('una venta de un producto borrado no rompe la jornada', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..alJornada = (() => jornadaDePrueba(
            ventas: [
              VentaJornada(
                productoId: null,
                productoNombre: 'Pastel viejo',
                cantidad: 2,
                totalBs: 20,
                metodo: MetodoPago.efectivo,
                hora: DateTime(2026, 12, 3, 9),
              ),
            ],
          ));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(
          tester,
          PantallaJornada(
            jornada: c.jornada(a),
            partnerNombre: 'Ana Rojas',
            local: localDePrueba.nombre,
            inicio: DateTime(2026, 12, 3, 8),
            esPropietario: true,
          ),
          oscuro: oscuro,
          tamano: const Size(320, 1600),
        );
        await avanzar(tester);

        expect(find.text('2 Pastel viejo'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('el Partner sin productos: esperando al local', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() async =>
              estadoDePrueba(acuerdos: [acuerdoDePrueba(partnerId: yoId)]));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarEstudiante();
        final a = c.delPartner(yoId).single;
        await montar(
          tester,
          PantallaJornada(
            jornada: c.jornada(a),
            partnerNombre: 'Yo Mismo',
            local: localDePrueba.nombre,
            inicio: DateTime(2026, 12, 3, 8),
            esPropietario: false,
          ),
          oscuro: oscuro,
        );
        await avanzar(tester);

        expect(
          find.text('Esperando que el local te entregue los productos'),
          findsOneWidget,
        );
        expect(find.text('Cerrar jornada'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('carga: esqueleto; fallo: mensaje y Reintentar', (
        tester,
      ) async {
        final lenta = Completer<EstadoPartner>();
        var falla = true;
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() {
            if (falla) return lenta.future;
            return Future.value(estadoDePrueba());
          });
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(tester, PantallaPartners(registro: c), oscuro: oscuro);
        await tester.pump();
        await tester.pump();

        // Mientras responde, no hay presentación ni error: la carga.
        expect(find.text('Inscribirme'), findsNothing);
        expect(find.text('Reintentar'), findsNothing);
        expect(find.byType(EsqueletoCarga), findsWidgets);

        lenta.completeError(const SocketException('sin red'));
        await avanzar(tester);
        expect(find.text(_sinConexion), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);

        falla = false;
        await tester.tap(find.text('Reintentar'));
        await avanzar(tester);
        expect(find.text('Reintentar'), findsNothing);
        expect(find.text('Mis colaboraciones'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });
    });
  }

  testWidgets('accionPartners dice el fallo del camino y revisa mounted', (
    tester,
  ) async {
    late BuildContext contexto;
    await montar(
      tester,
      Builder(
        builder: (context) {
          contexto = context;
          return const Scaffold(body: SizedBox());
        },
      ),
    );

    var hecho = await accionPartners(
      contexto,
      () => throw const FalloPartners(
        ErrorPartners(ProblemaAcuerdo.sesionVencida),
      ),
    );
    await tester.pump();
    expect(hecho, isFalse);
    expect(find.text('Tu sesión venció. Vuelve a entrar.'), findsOneWidget);

    hecho = await accionPartners(contexto, () => ProblemaAcuerdo.choca);
    await tester.pump();
    expect(hecho, isFalse);
    expect(find.text(ProblemaAcuerdo.choca.texto), findsOneWidget);

    hecho = await accionPartners(contexto, () => null, exito: 'Listo.');
    await tester.pump();
    expect(hecho, isTrue);
    expect(find.text('Listo.'), findsOneWidget);

    // Si la pantalla ya no está, no se muestra nada ni se lanza nada.
    await tester.pumpWidget(const SizedBox.shrink());
    final tarde = await accionPartners(contexto, () => ProblemaAcuerdo.choca);
    expect(tarde, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el panel de fallo usa el motivo y Reintentar', (tester) async {
    var veces = 0;
    await montar(
      tester,
      Scaffold(
        body: FalloPartnersPanel(
          error: const FalloPartners(
            ErrorPartners(ProblemaAcuerdo.noDisponible),
          ),
          alReintentar: () => veces++,
        ),
      ),
    );
    expect(find.text('Partners aún no está disponible.'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    expect(veces, 1);
    expect(
      tester.getSize(find.byType(OutlinedButton)).height,
      greaterThanOrEqualTo(48),
    );
  });
}

const _valoraciones = Valoraciones(
  puntualidad: 4.5,
  trato: 4.5,
  ventas: 4.5,
  cantidad: 3,
);
