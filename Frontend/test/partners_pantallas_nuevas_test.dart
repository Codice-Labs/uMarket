// Paso 7: entregar productos, valorar, la bandeja de mensajes, editar el
// perfil, darse de baja y retirar invitaciones. Con el servidor (un
// ControladorPartners sobre un repositorio falso) y con la simulación. Claro y
// Noche, en un teléfono de 320 px.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/configuracion_aplicacion/configuracion_tema.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/comun/avisos_comerciales.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/registro_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/controlador_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/conversaciones_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/hoja_entregar_productos.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_inscripcion_partner.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_jornada.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners_local.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/panel_valorar_jornada.dart';

import 'apoyo_pantallas_partners.dart';

const _productos = [
  ProductoEntregable(
    id: 'p1',
    nombre: 'Salteña',
    emoji: '🥟',
    precioBs: 9,
    stock: 3,
  ),
  ProductoEntregable(
    id: 'p2',
    nombre: 'Agotado',
    emoji: '🍰',
    precioBs: 5,
    stock: 0,
  ),
  ProductoEntregable(
    id: 'p3',
    nombre: 'Jugo',
    emoji: '🧃',
    precioBs: 7,
    stock: 20,
  ),
];

ConversacionPartners _conversacion({
  String id = conversacionAna,
  String partnerId = yoId,
  String partnerNombre = 'Yo Mismo',
  int sinLeer = 2,
  String cuerpo = 'Hola, ¿puedes mañana?',
}) => ConversacionPartners(
  id: id,
  local: localDePrueba,
  partnerId: partnerId,
  partnerNombre: partnerNombre,
  sinLeer: sinLeer,
  ultimoCuerpo: cuerpo,
  ultimoMensajeEn: DateTime.utc(2026, 12, 3, 13),
);

ResumenJornada _resumen({
  String id = jornadaAna,
  String nombre = 'Ana Rojas',
  bool valorable = true,
}) => ResumenJornada(
  jornadaId: id,
  acuerdoId: acuerdoAna,
  fecha: DateTime(2026, 12, 2),
  cerrada: true,
  local: localDePrueba,
  partnerId: anaId,
  partnerNombre: nombre,
  ventasBs: 45,
  qrBs: 18,
  efectivoEsperadoBs: 27,
  autocerrada: false,
  valorable: valorable,
  valorada: !valorable,
);

/// El botón de ícono que tiene ese tooltip.
IconButton _boton(WidgetTester tester, String tooltip) => tester.widget(
  find.ancestor(of: find.byTooltip(tooltip), matching: find.byType(IconButton)),
);

/// Una pantalla de las que viven dentro del Scaffold de la app: aquí se les
/// da uno para que los avisos tengan dónde mostrarse.
Widget _enScaffold(Widget pantalla) => Scaffold(body: pantalla);

/// Un botón que abre la hoja de entregar, como en la app.
Widget _abrirHojaEntregar(ControladorPartners c, Acuerdo a) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: ElevatedButton(
        onPressed: () => mostrarHojaEntregar(context, registro: c, acuerdo: a),
        child: const Text('abrir-hoja'),
      ),
    ),
  ),
);

void main() {
  setUpAll(cargarNunito);

  for (final oscuro in [false, true]) {
    final tema = oscuro ? 'Noche' : 'claro';

    group('con servidor, $tema, 320 px', () {
      // ------------------------------------------------- Entregar productos

      testWidgets('entregar: con stock 3 no se puede elegir 4', (tester) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..productos = _productos;
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(tester, _abrirHojaEntregar(c, a), oscuro: oscuro);
        await tester.tap(find.text('abrir-hoja'));
        await avanzar(tester);

        // Lo agotado no se ofrece.
        expect(find.text('Salteña'), findsOneWidget);
        expect(find.text('Jugo'), findsOneWidget);
        expect(find.text('Agotado'), findsNothing);
        expect(find.text('Elige qué entregar'), findsOneWidget);
        expect(
          find.text('Salen de tu stock ahora; lo que sobre vuelve al cerrar.'),
          findsOneWidget,
        );

        final mas = find.byTooltip('Agregar una Salteña');
        for (var i = 0; i < 3; i++) {
          await tester.tap(mas);
          await tester.pump();
        }
        expect(find.text('Entregar 3 productos'), findsOneWidget);
        // Con las 3 unidades elegidas, el "+" queda sin tocar.
        expect(_boton(tester, 'Agregar una Salteña').onPressed, isNull);
        await tester.tap(mas, warnIfMissed: false);
        await tester.pump();
        expect(find.text('Entregar 3 productos'), findsOneWidget);
        expect(find.text('Entregar 4 productos'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('entregar: manda lo elegido y avisa', (tester) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..productos = _productos;
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(tester, _abrirHojaEntregar(c, a), oscuro: oscuro);
        await tester.tap(find.text('abrir-hoja'));
        await avanzar(tester);

        for (var i = 0; i < 2; i++) {
          await tester.tap(find.byTooltip('Agregar una Salteña'));
          await tester.pump();
        }
        await tester.tap(find.byTooltip('Agregar una Jugo'));
        await tester.pump();
        // Quitar una y volver a poner no deja basura.
        await tester.tap(find.byTooltip('Quitar una Jugo'));
        await tester.pump();
        expect(find.text('Entregar 2 productos'), findsOneWidget);

        await tester.tap(find.text('Entregar 2 productos'));
        await avanzar(tester);

        expect(repo.veces('entregarProductos'), 1);
        final args = repo.argumentos['entregarProductos']!;
        expect(args.first, acuerdoAna);
        final items = args.last! as List<ItemEntrega>;
        expect(items, hasLength(1));
        expect(items.single.productId, 'p1');
        expect(items.single.cantidad, 2);
        expect(find.text('Productos entregados.'), findsOneWidget);
        // La hoja se cerró.
        expect(find.text('Entregar a Ana'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('entregar: botón sin tocar mientras responde', (
        tester,
      ) async {
        final espera = Completer<String>();
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..productos = _productos
          ..alEntregar = (() => espera.future);
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(tester, _abrirHojaEntregar(c, a), oscuro: oscuro);
        await tester.tap(find.text('abrir-hoja'));
        await avanzar(tester);

        await tester.tap(find.byTooltip('Agregar una Salteña'));
        await tester.pump();
        await tester.tap(find.text('Entregar 1 producto'));
        await tester.pump();

        final entregando = find.widgetWithText(FilledButton, 'Entregando…');
        expect(entregando, findsOneWidget);
        expect(tester.widget<FilledButton>(entregando).onPressed, isNull);
        expect(_boton(tester, 'Agregar una Jugo').onPressed, isNull);

        espera.complete(jornadaAna);
        await avanzar(tester);
        expect(repo.veces('entregarProductos'), 1);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('entregar: si el stock cambió, lo dice y vuelve a leer', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..productos = _productos
          ..alEntregar = (() =>
              Future.error(errorDelServidor('STOCK_INSUFICIENTE: quedan 2')));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(tester, _abrirHojaEntregar(c, a), oscuro: oscuro);
        await tester.tap(find.text('abrir-hoja'));
        await avanzar(tester);

        await tester.tap(find.byTooltip('Agregar una Salteña'));
        await tester.pump();
        await tester.tap(find.text('Entregar 1 producto'));
        await avanzar(tester);

        // El servidor dijo cuántas quedan: eso es lo que se ve.
        expect(find.text('Solo te quedan 2.'), findsOne);
        expect(repo.veces('productosParaEntregar'), 2);
        // Sigue abierta, con la selección en cero.
        expect(find.text('Elige qué entregar'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('entregar: sin productos con stock lo dice', (tester) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
          ..productos = [_productos[1]];
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarLocal(localDePrueba);
        final a = c.delLocal(localId).single;
        await montar(tester, _abrirHojaEntregar(c, a), oscuro: oscuro);
        await tester.tap(find.text('abrir-hoja'));
        await avanzar(tester);

        expect(
          find.text('No tienes productos con stock para entregar.'),
          findsOneWidget,
        );
        final boton = find.widgetWithText(FilledButton, 'Elige qué entregar');
        expect(tester.widget<FilledButton>(boton).onPressed, isNull);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      // ---------------------------------------------------------- Valorar

      testWidgets('valorar: pide las tres notas antes de enviar', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas();
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montarEmpujada(
          tester,
          (_) => Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: PanelValorarJornada(
                registro: c,
                jornadaId: jornadaAna,
                partnerNombre: 'Ana Rojas',
              ),
            ),
          ),
          oscuro: oscuro,
        );
        await avanzar(tester);

        expect(find.text('Ana no ve tu valoración.'), findsOneWidget);
        expect(find.text('Puntualidad'), findsOneWidget);
        expect(find.text('Trato'), findsOneWidget);
        expect(find.text('Ventas'), findsOneWidget);
        expect(find.text('Pon las tres notas para enviar.'), findsOneWidget);

        FilledButton boton() => tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Enviar valoración'),
        );
        expect(boton().onPressed, isNull);

        await tester.tap(find.byTooltip('Puntualidad: 4'));
        await tester.pump();
        await tester.tap(find.byTooltip('Trato: 5'));
        await tester.pump();
        expect(boton().onPressed, isNull, reason: 'falta Ventas');

        await tester.tap(find.byTooltip('Ventas: 3'));
        await tester.pump();
        expect(boton().onPressed, isNotNull);
        expect(find.text('Pon las tres notas para enviar.'), findsNothing);

        // Las estrellas puestas van en dorado: 1 del título + 4 + 5 + 3.
        final llenas = tester
            .widgetList<Icon>(find.byIcon(Icons.star_rounded))
            .toList();
        expect(llenas, hasLength(13));
        expect(
          llenas.every((i) => i.color == ConfiguracionTema.amarilloDorado),
          isTrue,
        );

        await tester.tap(
          find.widgetWithText(FilledButton, 'Enviar valoración'),
        );
        await avanzar(tester);
        expect(repo.veces('valorarJornada'), 1);
        expect(repo.argumentos['valorarJornada'], [jornadaAna, 4, 5, 3]);
        expect(find.text('Valoración enviada.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('valorar: botón sin tocar mientras responde', (tester) async {
        final espera = Completer<void>();
        final repo = RepoFalsoPantallas()..alValorar = (() => espera.future);
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montarEmpujada(
          tester,
          (_) => Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: PanelValorarJornada(
                registro: c,
                jornadaId: jornadaAna,
                partnerNombre: 'Ana Rojas',
              ),
            ),
          ),
          oscuro: oscuro,
        );
        await avanzar(tester);
        for (final t in ['Puntualidad: 5', 'Trato: 5', 'Ventas: 5']) {
          await tester.tap(find.byTooltip(t));
          await tester.pump();
        }
        await tester.tap(
          find.widgetWithText(FilledButton, 'Enviar valoración'),
        );
        await tester.pump();
        final enviando = find.widgetWithText(FilledButton, 'Enviando…');
        expect(enviando, findsOneWidget);
        expect(tester.widget<FilledButton>(enviando).onPressed, isNull);

        espera.complete();
        await avanzar(tester);
        expect(repo.veces('valorarJornada'), 1);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('valorar: Mi local ofrece las jornadas por valorar', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..jornadasPasadas = [
            _resumen(),
            _resumen(id: 'otra', nombre: 'Luis Paz', valorable: false),
          ];
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          PantallaPartnersLocal(local: localDePrueba, registro: c),
          oscuro: oscuro,
          tamano: const Size(320, 2000),
        );
        await avanzar(tester);

        expect(find.text('Jornadas por valorar'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Valorar'), findsOneWidget);
        expect(repo.argumentos['misJornadas'], [localId, 14]);

        await tester.tap(find.widgetWithText(TextButton, 'Valorar'));
        await avanzar(tester);
        expect(find.text('Valora la jornada de Ana'), findsOneWidget);
        for (final t in ['Puntualidad: 5', 'Trato: 4', 'Ventas: 5']) {
          await tester.tap(find.byTooltip(t));
          await tester.pump();
        }
        // Ya valorada: la próxima lectura no la trae.
        repo.jornadasPasadas = [_resumen(valorable: false)];
        await tester.tap(
          find.widgetWithText(FilledButton, 'Enviar valoración'),
        );
        await avanzar(tester);

        expect(repo.argumentos['valorarJornada'], [jornadaAna, 5, 4, 5]);
        expect(find.text('Jornadas por valorar'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('valorar: la jornada cerrada la ofrece solo al dueño', (
        tester,
      ) async {
        Future<ControladorPartners> preparar({required bool valorada}) async {
          final repo = RepoFalsoPantallas()
            ..acuerdosDelLocal = [acuerdoDePrueba(jornadaHoyId: jornadaAna)]
            ..alJornada = (() =>
                jornadaDePrueba(abierta: false, valorada: valorada));
          final c = controladorDePrueba(repo);
          addTearDown(c.dispose);
          await c.cargarLocal(localDePrueba);
          return c;
        }

        Future<void> abrir(ControladorPartners c, {required bool dueno}) async {
          await montar(
            tester,
            PantallaJornada(
              jornada: c.jornada(c.delLocal(localId).single),
              partnerNombre: 'Ana Rojas',
              local: localDePrueba.nombre,
              inicio: DateTime(2026, 12, 3, 8),
              esPropietario: dueno,
              registro: c,
              acuerdo: c.delLocal(localId).single,
            ),
            oscuro: oscuro,
            tamano: const Size(320, 2200),
          );
          await avanzar(tester);
        }

        var c = await preparar(valorada: false);
        await abrir(c, dueno: true);
        expect(find.text('Ana no ve tu valoración.'), findsOneWidget);
        await desmontar(tester);

        c = await preparar(valorada: false);
        await abrir(c, dueno: false);
        expect(find.textContaining('no ve tu valoración'), findsNothing);
        await desmontar(tester);

        c = await preparar(valorada: true);
        await abrir(c, dueno: true);
        expect(find.textContaining('no ve tu valoración'), findsNothing);
        expect(find.text('Ya valoraste esta jornada.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      // ------------------------------------------------------------ Bandeja

      testWidgets('bandeja del estudiante: muestra lo no leído', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..conversaciones = [_conversacion()]
          ..alMiEstado = (() async => estadoDePrueba());
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          _enScaffold(PantallaPartners(registro: c)),
          oscuro: oscuro,
          tamano: const Size(320, 2600),
        );
        await avanzar(tester);

        expect(find.text('Mensajes (2 sin leer)'), findsOneWidget);
        expect(find.text('Café Altura'), findsWidgets);
        expect(find.text('Hola, ¿puedes mañana?'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('2 sin leer')), findsWidgets);
        expect(repo.veces('escucharConversaciones'), 1);

        // Llega la lectura en vivo: todo leído.
        repo.bandeja.add([_conversacion(sinLeer: 0)]);
        await avanzar(tester);
        expect(find.text('Mensajes'), findsOneWidget);
        expect(find.textContaining('sin leer'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('bandeja del estudiante vacía: lo dice', (tester) async {
        final repo = RepoFalsoPantallas();
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          _enScaffold(PantallaPartners(registro: c)),
          oscuro: oscuro,
          tamano: const Size(320, 2600),
        );
        await avanzar(tester);

        expect(
          find.text(
            'Cuando un local te escriba, la conversación aparece aquí.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('bandeja del local: ícono con contador y pantalla', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..conversaciones = [
            _conversacion(
              partnerId: anaId,
              partnerNombre: 'Ana Rojas',
              sinLeer: 3,
              cuerpo: 'Sí, voy',
            ),
            _conversacion(
              id: 'otra',
              partnerId: luisId,
              partnerNombre: 'Luis Paz',
              sinLeer: 0,
              cuerpo: 'Gracias',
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

        final boton = find.byTooltip('Mensajes de Partners, 3 sin leer');
        expect(boton, findsOneWidget);
        expect(
          find.descendant(of: find.byType(Badge), matching: find.text('3')),
          findsOneWidget,
        );

        await tester.tap(boton);
        await avanzar(tester);
        expect(find.text('Mensajes de Partners'), findsOneWidget);
        expect(find.text('Ana Rojas'), findsOneWidget);
        expect(find.text('Sí, voy'), findsOneWidget);
        expect(find.text('Luis Paz'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('bandeja del local sin conversaciones: lo dice', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas();
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          PantallaConversacionesPartners(registro: c, local: localDePrueba),
          oscuro: oscuro,
        );
        await avanzar(tester);

        expect(find.textContaining('Todavía no hay conversaciones'), findsOne);
        expect(find.byType(Badge), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      // ----------------------------------------------------- Editar perfil

      testWidgets('editar perfil: llega escrito y conserva la foto', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas();
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await c.cargarEstudiante();
        await montarEmpujada(
          tester,
          (_) => PantallaInscripcionPartner(registro: c, editar: true),
          oscuro: oscuro,
          tamano: const Size(320, 2600),
        );
        await avanzar(tester);

        expect(find.text('Editar mi perfil'), findsOneWidget);
        expect(find.text('Falta tu foto.'), findsNothing);
        expect(find.text('Me gusta vender.'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Me gusta vender.'),
          'Vendo con una sonrisa.',
        );
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Guardar cambios'));
        await avanzar(tester);

        expect(repo.veces('inscribirme'), 1);
        final args = repo.argumentos['inscribirme']!;
        expect(args[0], 'x/carnet_1.jpg', reason: 'no sube otra foto');
        expect(args[1], 'Vendo con una sonrisa.');
        expect(find.text('Perfil guardado.'), findsOneWidget);
        expect(find.text('Editar mi perfil'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      // ----------------------------------------------------------- Baja

      testWidgets('darme de baja: con colaboraciones vigentes lo dice', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..alMiEstado = (() async => estadoDePrueba(
            acuerdos: [
              acuerdoDePrueba(
                partnerId: yoId,
                dias: {1, 2, 3, 4, 5, 6, 7},
                fin: DateTime(2026, 12, 31),
              ),
            ],
          ))
          ..alBaja = (() => Future.error(
            errorDelServidor('TIENE_ACUERDOS_VIGENTES: hay acuerdos'),
          ));
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          _enScaffold(PantallaPartners(registro: c)),
          oscuro: oscuro,
          tamano: const Size(320, 2800),
        );
        await avanzar(tester);

        await tester.tap(find.text('Darme de baja de Partners'));
        await avanzar(tester);
        expect(find.text('¿Darte de baja de Partners?'), findsOneWidget);
        await tester.tap(find.text('Darme de baja'));
        await avanzar(tester);

        expect(repo.veces('darmeDeBaja'), 1);
        expect(
          find.text(ProblemaAcuerdo.tieneAcuerdosVigentes.texto),
          findsOneWidget,
        );
        // Sigue inscrito.
        expect(find.text('Mis colaboraciones'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      testWidgets('darme de baja: cancelar no llama al servidor', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas();
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          _enScaffold(PantallaPartners(registro: c)),
          oscuro: oscuro,
          tamano: const Size(320, 2800),
        );
        await avanzar(tester);

        await tester.tap(find.text('Darme de baja de Partners'));
        await avanzar(tester);
        await tester.tap(find.text('Cancelar'));
        await avanzar(tester);
        expect(repo.veces('darmeDeBaja'), 0);
        expect(find.text('¿Darte de baja de Partners?'), findsNothing);
        await desmontar(tester);
      });

      testWidgets('darme de baja y volver: el perfil queda guardado', (
        tester,
      ) async {
        final repo = RepoFalsoPantallas()
          ..alBaja = (() async => EstadoPartner(
            inscrito: false,
            hoy: hoyDePrueba,
            perfil: perfilDePrueba(yoId, nombre: 'Yo Mismo'),
            acuerdos: const [],
          ))
          ..alReactivar = (() async => estadoDePrueba());
        final c = controladorDePrueba(repo);
        addTearDown(c.dispose);
        await montar(
          tester,
          _enScaffold(PantallaPartners(registro: c)),
          oscuro: oscuro,
          tamano: const Size(320, 2800),
        );
        await avanzar(tester);

        await tester.tap(find.text('Darme de baja de Partners'));
        await avanzar(tester);
        await tester.tap(find.text('Darme de baja'));
        await avanzar(tester);

        expect(find.textContaining('Te diste de baja de Partners'), findsOne);
        expect(find.text('Inscribirme'), findsNothing);
        await tester.tap(find.text('Volver a Partners'));
        await avanzar(tester);

        expect(repo.veces('reactivar'), 1);
        expect(find.text('Mis colaboraciones'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });

      // -------------------------------------------- Retirar una invitación

      testWidgets('retirar una invitación sin respuesta', (tester) async {
        final repo = RepoFalsoPantallas()
          ..acuerdosDelLocal = [
            acuerdoDePrueba(estado: EstadoAcuerdo.invitada),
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

        expect(find.text('Esperando respuesta'), findsWidgets);
        await tester.tap(find.text('Ana Rojas'));
        await avanzar(tester);
        await tester.tap(find.text('Retirar invitación'));
        await avanzar(tester);

        expect(repo.veces('retirarInvitacion'), 1);
        expect(repo.argumentos['retirarInvitacion'], [acuerdoAna]);
        expect(find.text('Invitación retirada.'), findsOneWidget);
        expect(find.text('Esperando respuesta'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      });
    });
  }

  // ===================================================== Con la simulación

  group('con la simulación (sin servidor)', () {
    // Jueves 3 de diciembre de 2026, 10:00.
    final reloj = DateTime(2026, 12, 3, 10);
    const local = LocalContratante('local-1', 'Salteñas Doña Rosa');
    const otroLocal = LocalContratante('local-2', 'Café Altura');

    late RegistroPartners r;
    setUp(() {
      r = RegistroPartners(
        reloj: () => reloj,
        avisador: AvisadorEnMemoria(),
        respuestaSimulada: null,
      )..prepararLocal(local);
    });
    tearDown(() => r.dispose());

    Acuerdo contratar(DateTime dia) {
      expect(
        r.invitar(
          local: otroLocal,
          partnerId: 'lucia',
          inicio: dia,
          fin: null,
          dias: {dia.weekday},
          horario: const Intervalo(9, 11),
          pagoDiarioBs: 45,
        ),
        isNull,
      );
      final a = r.delPartner('lucia').last;
      expect(r.responder(a.id, acepta: true, autorId: 'lucia'), isNull);
      return r.acuerdo(a.id)!;
    }

    test('entregar productos: baja el stock y llega a la jornada', () async {
      final a = contratar(DateTime(2026, 12, 7));
      expect(r.esSimulado, isTrue);
      final antes = await r.productosParaEntregar(local.id);
      final empanada = antes.firstWhere((p) => p.id == 'j4');
      expect(empanada.stock, 3);
      // La jornada de ejemplo ya trae unas salteñas: se suma, no se pisa.
      final salteniasAntes = r
          .jornada(a)
          .productos
          .where((p) => p.id == 'j1')
          .fold(0, (s, p) => s + p.entregadas);

      expect(
        await r.entregarProductos(a, [
          const ItemEntrega(productId: 'j4', cantidad: 3),
          const ItemEntrega(productId: 'j1', cantidad: 5),
        ]),
        isNull,
      );
      final despues = await r.productosParaEntregar(local.id);
      expect(despues.any((p) => p.id == 'j4'), isFalse, reason: 'sin stock');
      expect(despues.firstWhere((p) => p.id == 'j1').stock, 35);
      final entregadas = {
        for (final p in r.jornada(a).productos) p.nombre: p.entregadas,
      };
      expect(entregadas['Empanada de queso'], 3);
      expect(entregadas['Salteña de pollo'], salteniasAntes + 5);

      // Más de lo que queda, no.
      expect(
        await r.entregarProductos(a, [
          const ItemEntrega(productId: 'j4', cantidad: 1),
        ]),
        ProblemaAcuerdo.stockInsuficiente,
      );
    });

    test('darse de baja con colaboraciones vigentes no deja', () async {
      r.inscribir(
        PerfilPartner(
          id: RegistroPartners.yoId,
          nombre: 'Yo',
          carrera: 'Derecho',
          foto: const FotoPartner.demo(Color(0xFF8D6E63)),
          presentacion: 'Hola',
          experiencia: '',
          habilidades: const {Habilidad.ventas},
          disponibilidad: const {
            1: [Intervalo(8, 12)],
          },
          pagoDiarioBs: 50,
        ),
      );
      final inv = r.delPartner(RegistroPartners.yoId).single;
      expect(r.responder(inv.id, acepta: true), isNull);
      expect(await r.darmeDeBaja(), ProblemaAcuerdo.tieneAcuerdosVigentes);
      expect(r.estoyInscrito, isTrue);

      r.cancelar(inv.id);
      expect(await r.darmeDeBaja(), isNull);
      expect(r.deBaja, isTrue);
      expect(r.estoyInscrito, isFalse);
      expect(r.miPerfil, isNotNull, reason: 'el perfil se conserva');

      expect(await r.reactivar(), isNull);
      expect(r.deBaja, isFalse);
      expect(r.estoyInscrito, isTrue);
    });
  });
}
