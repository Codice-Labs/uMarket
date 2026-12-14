import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/configuracion_aplicacion/configuracion_tema.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/comun/avisos_comerciales.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/finanzas/datos_finanzas_simuladas.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/finanzas/pestanas_finanzas.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/registro_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/diseno/insignia_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/controlador_jornada.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_inscripcion_partner.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/pantalla/pantalla_partners_local.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_simulado.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/selector_contenido.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/modelos/modelos_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/pantalla_publicidad.dart';
import 'package:upsa_eat/funcionalidades/navegacion_principal/logica/controlador_navegacion_principal.dart';
import 'package:upsa_eat/funcionalidades/navegacion_principal/pantalla/pantalla_navegacion_principal.dart';

/// La galería de mentira: devuelve lo que se le diga.
class _SelectorFalso implements SelectorContenido {
  _SelectorFalso(this.respuesta);

  final ContenidoAnuncio? respuesta;
  var veces = 0;

  @override
  Future<ContenidoAnuncio?> elegir() async {
    veces++;
    return respuesta;
  }
}

/// Un PNG de 1×1, para la foto del currículum.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Publicidad, Partners, Mis finanzas y la barra. Todo con datos de
/// ejemplo: nada cobra, envía ni guarda.
void main() {
  // La letra real: con la de las pruebas todo desborda y no se sabría qué
  // desborda de verdad en un teléfono chico.
  setUpAll(() async {
    final nunito = FontLoader('Nunito');
    for (final peso in [
      'Regular',
      'Medium',
      'SemiBold',
      'Bold',
      'ExtraBold',
      'Black',
    ]) {
      nunito.addFont(rootBundle.load('assets/fonts/Nunito-$peso.ttf'));
    }
    await nunito.load();
  });

  // Jueves 3 de diciembre de 2026, 10:00.
  final reloj = DateTime(2026, 12, 3, 10);
  DateTime dia(int d) => DateTime(2026, 12, d);
  const lunes7 = 7, martes8 = 8, miercoles9 = 9, viernes4 = 4;

  RepositorioPublicidadSimulado repoPublicidad([DateTime? ahora]) =>
      RepositorioPublicidadSimulado(
        demora: Duration.zero,
        reloj: () => ahora ?? reloj,
      );

  RegistroPartners registro(AvisadorEnMemoria avisos) => RegistroPartners(
    reloj: () => reloj,
    avisador: avisos,
    respuestaSimulada: null,
  );

  const local = LocalContratante('local-1', 'Salteñas Doña Rosa');
  const otroLocal = LocalContratante('local-2', 'Café Altura');

  Future<void> abrir(
    WidgetTester tester,
    Widget pantalla, {
    bool oscuro = false,
    Size tamano = const Size(360, 640),
  }) async {
    tester.view
      ..physicalSize = tamano
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ConfiguracionTema.temaClaro,
        darkTheme: ConfiguracionTema.temaOscuro,
        themeMode: oscuro ? ThemeMode.dark : ThemeMode.light,
        home: pantalla,
      ),
    );
    await tester.pumpAndSettle();
  }

  // ============================================================ Publicidad

  group('Publicidad', () {
    late AvisadorEnMemoria avisos;
    late ControladorPublicidad c;
    setUp(() async {
      avisos = AvisadorEnMemoria();
      c = ControladorPublicidad(repoPublicidad(), avisador: avisos);
      await c.cargar();
    });
    tearDown(() => c.dispose());

    test('Mis anuncios junta pendientes y activas, sin las terminadas', () {
      final mis = c.misAnuncios(reloj);
      expect(mis, isNotEmpty);
      expect(
        mis.every((x) => x.estadoEn(reloj) != EstadoCampana.finalizada),
        isTrue,
      );
      expect(mis.first.estadoEn(reloj), EstadoCampana.circulando);
      expect(c.finalizadas, isNotEmpty);
      // Cada anuncio muestra su propio contenido, nunca uno genérico.
      expect(
        mis.every((x) => x.contenido.asset != null || x.contenido.esVideo),
        isTrue,
      );
    });

    test('los costos salen de una sola tabla de prueba', () {
      expect(TarifasPublicidad.costo(0), 0);
      expect(TarifasPublicidad.costo(1), 7);
      expect(TarifasPublicidad.costo(3), 15);
      expect(TarifasPublicidad.costo(6), 26);
      expect(
        TarifasPublicidad.costo(8),
        26 + 2 * TarifasPublicidad.porHoraExtra,
      );
      expect(c.costoDe(3), TarifasPublicidad.costo(3));
    });

    test('las horas de hoy dependen de la hora, el local y el producto', () {
      final b = BorradorCampana();
      // 10:00: desde las 11, sin las horas llenas (12 y 13), hasta las 22.
      expect(c.horasLibres(b), [11, 14, 15, 16, 17, 18, 19, 20, 21]);
      final brownie = c.repositorio.inventario().firstWhere(
        (p) => p.nombre.contains('Brownie'),
      );
      b.destino = DestinoAnuncio(TipoDestino.producto, producto: brownie);
      expect(c.horasLibres(b).last, brownie.horaCierre - 1);
    });

    test('Smart Timing elige solo y nunca promete horas que no hay', () {
      final saltena = c.repositorio.inventario().firstWhere(
        (p) => p.horaCierre <= 13,
      );
      final b = BorradorCampana()
        ..clasificacion = c.repositorio.clasificar('salteñas')
        ..destino = DestinoAnuncio(TipoDestino.producto, producto: saltena)
        ..horas = 3;
      c.asignarHoras(b);
      // La salteña se vende hasta las 13 y las 12 está llena: queda una.
      expect(b.horas, 1);
      expect(b.franjas.map((f) => f.hora), [11]);
      expect(c.costoDe(b.horas), 7);
    });

    test('Smart Timing cambia según lo anunciado', () {
      final r = c.repositorio;
      final libres = [for (var h = 7; h < 22; h++) h];
      final postre = r.mejoresHoras(
        clasificacion: r.clasificar('brownie'),
        libres: libres,
        cantidad: 3,
      );
      final cafe = r.mejoresHoras(
        clasificacion: r.clasificar('café'),
        libres: libres,
        cantidad: 3,
      );
      expect(
        postre.map((f) => f.hora).toSet(),
        isNot(cafe.map((f) => f.hora).toSet()),
      );
      expect(postre.every((f) => f.motivo.isNotEmpty), isTrue);
    });

    BorradorCampana borrador() => BorradorCampana()
      ..contenido = const ContenidoAnuncio(
        nombreArchivo: 'brownies.jpg',
        asset: 'assets/images/banners/comida-buho.jpg',
      )
      ..anunciado = 'brownies'
      ..clasificacion = const Clasificacion('postres', 'Repostería')
      ..horas = 3;

    test('programar cobra lo que cuesta, entra a Mis anuncios y avisa', () {
      final b = borrador();
      c.asignarHoras(b);
      final antes = c.saldo;
      final campana = c.programar(b, nombre: 'Brownies')!;
      expect(c.saldo, antes - 15);
      expect(campana.franjas, hasLength(3));
      expect(campana.contenido.nombreArchivo, 'brownies.jpg');
      expect(c.misAnuncios(reloj).map((x) => x.id), contains(campana.id));
      expect(
        avisos.avisos['anuncio:${campana.id}']?.titulo,
        'Anuncio programado',
      );
    });

    test('no programa sin contenido, sin saldo o con un enlace inválido', () {
      final b = borrador();
      c.asignarHoras(b);
      expect(c.programar(b..contenido = null, nombre: 'x'), isNull);

      final b2 = borrador()
        ..destino = const DestinoAnuncio(
          TipoDestino.enlace,
          enlace: 'http://inseguro.com',
        );
      c.asignarHoras(b2);
      expect(c.programar(b2, nombre: 'x'), isNull);

      final b3 = borrador();
      c.asignarHoras(b3);
      c.saldo = 3;
      expect(c.programar(b3, nombre: 'x'), isNull);
      expect(c.saldo, 3);
    });

    test('solo enlaces https con dominio', () {
      expect(
        DestinoAnuncio.enlaceValido('https://instagram.com/local'),
        isTrue,
      );
      expect(DestinoAnuncio.enlaceValido('http://instagram.com'), isFalse);
      expect(DestinoAnuncio.enlaceValido('https://local'), isFalse);
      expect(DestinoAnuncio.enlaceValido('https://a b.com'), isFalse);
    });

    test('cada cambio de estado se avisa una sola vez', () {
      final b = borrador();
      c.asignarHoras(b);
      final campana = c.programar(b, nombre: 'Brownies')!;
      final primera = campana.franjas.first;
      final pronto = campana
          .inicioDe(primera)
          .subtract(const Duration(minutes: 10));
      c.revisarEstados(pronto);
      final tras = avisos.veces;
      c.revisarEstados(pronto);
      expect(avisos.veces, tras);
      expect(avisos.avisos['anuncio:${campana.id}']?.tipo, 'anuncio_proximo');
      final circulando = campana
          .inicioDe(primera)
          .add(const Duration(minutes: 5));
      c.revisarEstados(circulando);
      expect(avisos.avisos['anuncio:${campana.id}']?.tipo, 'anuncio_inicio');
    });
  });

  testWidgets('crear publicidad abre primero la galería y luego el flujo', (
    tester,
  ) async {
    final c = ControladorPublicidad(
      repoPublicidad(),
      avisador: AvisadorEnMemoria(),
    );
    addTearDown(c.dispose);
    final cancela = _SelectorFalso(null);
    await abrir(
      tester,
      PantallaPublicidad(controlador: c, selector: cancela, refresco: null),
    );
    expect(find.text('Mis anuncios'), findsOneWidget);
    // Lo que se quitó de la pantalla principal.
    expect(find.textContaining('Historial'), findsNothing);
    expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await tester.tap(find.text('Crear publicidad'));
    await tester.pumpAndSettle();
    expect(cancela.veces, 1);
    expect(find.text('Mis anuncios'), findsOneWidget);

    final elige = _SelectorFalso(
      const ContenidoAnuncio(
        nombreArchivo: 'promo.jpg',
        asset: 'assets/images/banners/comida-buho.jpg',
      ),
    );
    await abrir(
      tester,
      PantallaPublicidad(controlador: c, selector: elige, refresco: null),
    );
    await tester.tap(find.text('Crear publicidad'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paso 1 de 6'), findsOneWidget);
    expect(find.text('¿Qué quieres anunciar?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final oscuro in [false, true]) {
    final tema = oscuro ? 'oscuro' : 'claro';
    testWidgets('Mis anuncios con relojes en 320 px ($tema)', (tester) async {
      final c = ControladorPublicidad(
        repoPublicidad(),
        avisador: AvisadorEnMemoria(),
      );
      addTearDown(c.dispose);
      await abrir(
        tester,
        PantallaPublicidad(
          controlador: c,
          selector: _SelectorFalso(null),
          refresco: null,
        ),
        oscuro: oscuro,
        tamano: const Size(320, 640),
      );
      expect(find.text(EstadoCampana.circulando.etiqueta), findsWidgets);
      expect(find.textContaining('%'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  // ============================================================ Partners

  group('Partners: disponibilidad y acuerdos', () {
    late AvisadorEnMemoria avisos;
    late RegistroPartners r;
    setUp(() {
      avisos = AvisadorEnMemoria();
      r = registro(avisos);
      r.prepararLocal(local);
    });
    tearDown(() => r.dispose());

    test('contratado lunes y martes de 8 a 12, sigue disponible el resto', () {
      expect(r.directorio.map((p) => p.id), contains('ana'));
      expect(r.libresEn('ana', dia(lunes7)), [const Intervalo(12, 13)]);
      expect(r.libresEn('ana', dia(martes8)), [const Intervalo(12, 13)]);
      expect(r.libresEn('ana', dia(miercoles9)), [const Intervalo(8, 13)]);
      // El jueves no lo declaró.
      expect(r.libresEn('ana', dia(3)), isEmpty);
    });

    test('no deja contratar a la misma hora dos veces', () {
      ProblemaAcuerdo? invitarAna(Intervalo h, Set<int> dias) => r.invitar(
        local: otroLocal,
        partnerId: 'ana',
        inicio: dia(lunes7),
        fin: null,
        dias: dias,
        horario: h,
        pagoDiarioBs: 60,
      );
      expect(invitarAna(const Intervalo(10, 13), {1}), ProblemaAcuerdo.choca);
      expect(
        invitarAna(const Intervalo(8, 12), {4}),
        ProblemaAcuerdo.fueraDeHorario,
      );
      expect(invitarAna(const Intervalo(12, 13), {1}), isNull);
      expect(invitarAna(const Intervalo(8, 12), {3}), isNull);
    });

    test('si dos invitaciones chocan, solo se puede aceptar una', () {
      for (final (l, h) in [
        (otroLocal, const Intervalo(9, 11)),
        (
          const LocalContratante('local-3', 'Dulce Campus'),
          const Intervalo(10, 12),
        ),
      ]) {
        expect(
          r.invitar(
            local: l,
            partnerId: 'lucia',
            inicio: dia(lunes7),
            fin: null,
            dias: {1},
            horario: h,
            pagoDiarioBs: 45,
          ),
          isNull,
        );
      }
      final [primera, segunda] = r.delPartner('lucia');
      expect(r.responder(primera.id, acepta: true, autorId: 'lucia'), isNull);
      expect(
        r.responder(segunda.id, acepta: true, autorId: 'lucia'),
        ProblemaAcuerdo.choca,
      );
      expect(r.acuerdo(segunda.id)!.estado, EstadoAcuerdo.invitada);
    });

    test('un acuerdo semanal se repite; uno de un día no', () {
      r.invitar(
        local: otroLocal,
        partnerId: 'lucia',
        inicio: dia(lunes7),
        fin: null,
        dias: {1, 3},
        horario: const Intervalo(9, 11),
        pagoDiarioBs: 45,
      );
      r.responder(
        r.delPartner('lucia').single.id,
        acepta: true,
        autorId: 'lucia',
      );
      // Tres semanas después sigue comprometido.
      expect(r.libresEn('lucia', dia(21)), [const Intervalo(11, 12)]);
      expect(r.libresEn('lucia', dia(23)), [const Intervalo(11, 12)]);
      expect(r.libresEn('lucia', dia(22)), [const Intervalo(9, 12)]);

      r.invitar(
        local: otroLocal,
        partnerId: 'marco',
        inicio: dia(viernes4),
        fin: dia(viernes4),
        dias: {5},
        horario: const Intervalo(8, 12),
        pagoDiarioBs: 80,
      );
      r.responder(
        r.delPartner('marco').single.id,
        acepta: true,
        autorId: 'marco',
      );
      expect(r.libresEn('marco', dia(viernes4)), [const Intervalo(12, 18)]);
      expect(r.libresEn('marco', dia(11)), [const Intervalo(8, 18)]);
    });

    test('terminar o cancelar devuelve las horas y apaga la insignia', () {
      expect(r.tienePartner(local.id), isTrue);
      for (final a in r.delLocal(local.id)) {
        r.terminar(a.id);
      }
      expect(r.libresEn('ana', dia(lunes7)), [const Intervalo(8, 13)]);
      expect(r.tienePartner(local.id), isFalse);
    });

    test('aceptar avisa al local una vez y aparece en Mis Partners', () {
      r.invitar(
        local: local,
        partnerId: 'lucia',
        inicio: dia(miercoles9),
        fin: null,
        dias: {3},
        horario: const Intervalo(9, 12),
        pagoDiarioBs: 45,
      );
      final a = r.delPartner('lucia').single;
      r.responder(a.id, acepta: true, autorId: 'lucia');
      expect(avisos.avisos['partners:${a.id}']?.tipo, 'partners_respuesta');
      expect(r.estadoVisible(r.acuerdo(a.id)!), EstadoAcuerdo.aceptada);
      expect(
        r.delLocal(local.id).where((x) => x.partnerId == 'lucia'),
        hasLength(1),
      );
    });

    test('la jornada por empezar se avisa una sola vez', () {
      final cerca = DateTime(2026, 12, 3, 10, 40);
      r.revisarJornadas(cerca);
      final veces = avisos.veces;
      r.revisarJornadas(cerca);
      expect(avisos.veces, veces);
      expect(
        avisos.avisos.values.where((x) => x.tipo == 'partners_jornada'),
        hasLength(1),
      );
    });
  });

  group('Partners: el estudiante', () {
    late AvisadorEnMemoria avisos;
    late RegistroPartners r;
    setUp(() {
      avisos = AvisadorEnMemoria();
      r = registro(avisos);
    });
    tearDown(() => r.dispose());

    PerfilPartner yo() => PerfilPartner(
      id: RegistroPartners.yoId,
      nombre: 'Lucas Prueba',
      carrera: 'Ingeniería de Sistemas',
      foto: FotoPartner.real(_png),
      presentacion: 'Hola',
      experiencia: '',
      habilidades: const {Habilidad.ventas},
      disponibilidad: const {
        1: [Intervalo(8, 12)],
      },
      pagoDiarioBs: 50,
    );

    test('al inscribirse recibe una invitación que cabe en lo que declaró', () {
      r.inscribir(yo());
      expect(r.estoyInscrito, isTrue);
      expect(
        r.directorio.map((p) => p.id),
        isNot(contains(RegistroPartners.yoId)),
      );
      final inv = r.delPartner(RegistroPartners.yoId).single;
      expect(inv.estado, EstadoAcuerdo.invitada);
      expect(r.revisar(inv), isNull);
      expect(avisos.avisos['partners:${inv.id}']?.tipo, 'partners_invitacion');
      expect(r.responder(inv.id, acepta: true), isNull);
      expect(r.tienePartner(inv.local.id), isTrue);
    });

    test('no puede quitar horas que ya tiene comprometidas', () {
      r.inscribir(yo());
      r.responder(r.delPartner(RegistroPartners.yoId).single.id, acepta: true);
      expect(r.cambiarDisponibilidad(const {}), hasLength(1));
      r.cancelar(r.delPartner(RegistroPartners.yoId).single.id);
      expect(r.cambiarDisponibilidad(const {}), isEmpty);
    });
  });

  group('Partners: jornada', () {
    test('no vende más de lo entregado ni después de cerrar', () {
      final j = ControladorJornada(
        productos: const [
          ProductoAsignado(
            id: 'p',
            nombre: 'Brownie',
            emoji: '🍫',
            precioBs: 8,
            entregadas: 3,
          ),
        ],
        ventas: const [],
        reloj: () => reloj,
      );
      addTearDown(j.dispose);
      final p = j.productos.single;
      expect(j.registrarVenta(p, 4, MetodoPago.qr), isFalse);
      expect(j.registrarVenta(p, 2, MetodoPago.efectivo), isTrue);
      j.cerrar(10);
      expect(j.cierre!.diferenciaBs, -6);
      expect(j.registrarVenta(p, 1, MetodoPago.qr), isFalse);
    });
  });

  testWidgets('la pestaña es del estudiante: sin selector ni estrellas', (
    tester,
  ) async {
    final r = registro(AvisadorEnMemoria());
    addTearDown(r.dispose);
    await abrir(tester, PantallaPartners(registro: r));
    expect(find.text('Inscribirme'), findsOneWidget);
    expect(find.text('Soy un local'), findsNothing);
    expect(find.text('Soy estudiante'), findsNothing);
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'la inscripción pide foto, días, pago, presentación y habilidad',
    (tester) async {
      final r = registro(AvisadorEnMemoria());
      addTearDown(r.dispose);
      await abrir(
        tester,
        PantallaInscripcionPartner(registro: r, elegirFoto: () async => _png),
        tamano: const Size(360, 1800),
      );
      // Nada del formulario de antes.
      for (final viejo in ['Repartir', 'Preparar', 'Jornada completa']) {
        expect(find.text(viejo), findsNothing);
      }
      final boton = find.widgetWithText(FilledButton, 'Inscribirme');
      expect(tester.widget<FilledButton>(boton).onPressed, isNull);

      await tester.tap(find.text('Elegir foto'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).at(0), '55');
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'Me gusta vender.');
      await tester.tap(find.text('Ventas'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(boton).onPressed, isNotNull);

      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(r.estoyInscrito, isTrue);
      expect(r.miPerfil!.disponibilidad[1], [const Intervalo(8, 12)]);
      expect(r.miPerfil!.habilidades, {Habilidad.ventas});
      expect(tester.takeException(), isNull);
    },
  );

  for (final oscuro in [false, true]) {
    final tema = oscuro ? 'oscuro' : 'claro';
    testWidgets('Mi local: Mis Partners y directorio con fotos demo ($tema)', (
      tester,
    ) async {
      final r = registro(AvisadorEnMemoria());
      addTearDown(r.dispose);
      await abrir(
        tester,
        PantallaPartnersLocal(local: local, registro: r),
        oscuro: oscuro,
        tamano: const Size(320, 2200),
      );
      expect(find.text('Mis Partners'), findsOneWidget);
      expect(find.text('Buscar Partners'), findsOneWidget);
      expect(find.text('Foto demo'), findsWidgets);
      expect(find.byIcon(Icons.star_rounded), findsWidgets);
      expect(find.text('Lucía Méndez'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Contactar abre el chat de siempre y la invitación espera', (
    tester,
  ) async {
    final r = registro(AvisadorEnMemoria());
    addTearDown(r.dispose);
    r.prepararLocal(local);
    await abrir(
      tester,
      PantallaPerfilPartner(registro: r, local: local, partnerId: 'lucia'),
      tamano: const Size(390, 900),
    );
    expect(find.text('Contactar'), findsOneWidget);
    await tester.tap(find.text('Contactar'));
    await tester.pumpAndSettle();
    expect(find.text('Umarket Partners'), findsOneWidget);

    await tester.tap(find.byTooltip('Enviar invitación'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Enviar invitación'));
    await tester.tap(find.text('Enviar invitación'));
    await tester.pumpAndSettle();

    expect(find.text('Invitación a colaborar'), findsOneWidget);
    expect(find.text(EstadoAcuerdo.invitada.etiqueta), findsOneWidget);
    // El local no puede aceptar por el Partner.
    expect(find.text('Aceptar'), findsNothing);

    r.responder(
      r.delPartner('lucia').single.id,
      acepta: true,
      autorId: 'lucia',
    );
    await tester.pumpAndSettle();
    expect(find.text(EstadoAcuerdo.aceptada.etiqueta), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la insignia aparece solo con un Partner vigente', (
    tester,
  ) async {
    final r = registro(AvisadorEnMemoria());
    addTearDown(r.dispose);
    await abrir(
      tester,
      Scaffold(
        body: Center(
          child: InsigniaPartners(
            localId: local.id,
            compacta: false,
            registro: r,
          ),
        ),
      ),
    );
    expect(find.text('Partners'), findsNothing);
    r.prepararLocal(local);
    await tester.pumpAndSettle();
    expect(find.text('Partners'), findsOneWidget);
    await tester.tap(find.text('Partners'));
    await tester.pumpAndSettle();
    expect(find.textContaining('siguen siendo del negocio'), findsOneWidget);
  });

  // ============================================================ Finanzas

  for (final oscuro in [false, true]) {
    final tema = oscuro ? 'oscuro' : 'claro';
    testWidgets('Estadísticas explica las cifras sin porcentajes ($tema)', (
      tester,
    ) async {
      await abrir(
        tester,
        const Scaffold(
          body: PestanaEstadisticas(
            repositorio: RepositorioFinanzasEjemplo(demora: Duration.zero),
          ),
        ),
        oscuro: oscuro,
      );
      expect(find.text('Ventas por día'), findsOneWidget);
      expect(find.textContaining('que la semana pasada'), findsWidgets);
      expect(find.textContaining('%'), findsNothing);
      // Ingresos, no ganancias: no hay datos de costos.
      expect(find.textContaining('anancia'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Inventario recomienda cuánto preparar mañana ($tema)', (
      tester,
    ) async {
      await abrir(
        tester,
        const Scaffold(
          body: PestanaInventario(
            repositorio: RepositorioFinanzasEjemplo(demora: Duration.zero),
          ),
        ),
        oscuro: oscuro,
      );
      expect(find.text('Para mañana, martes'), findsOneWidget);
      expect(find.textContaining('los martes sueles vender'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  // ============================================================ Barra

  testWidgets('la barra tiene Partners y cada destino abre su pantalla', (
    tester,
  ) async {
    final nav = ControladorNavegacionPrincipal();
    var publicar = 0;
    tester.view
      ..physicalSize = const Size(360, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ConfiguracionTema.temaClaro,
        home: PantallaNavegacionPrincipal(
          controlador: nav,
          pantallas: const [
            Center(child: Text('pantalla inicio')),
            Center(child: Text('pantalla locales')),
            Center(child: Text('pantalla partners')),
            Center(child: Text('pantalla perfil')),
          ],
          camara: const SizedBox(),
          alAbrirPublicacion: () => publicar++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final d in ['Inicio', 'Locales', 'Publicar', 'Partners', 'Perfil']) {
      expect(find.text(d), findsOneWidget, reason: d);
    }
    expect(find.text('pantalla inicio'), findsOneWidget);

    await tester.tap(find.text('Partners'));
    await tester.pumpAndSettle();
    expect(nav.indice, 3);
    expect(find.text('pantalla partners'), findsOneWidget);

    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    expect(nav.indice, 4);
    expect(find.text('pantalla perfil'), findsOneWidget);

    await tester.tap(find.text('Publicar'));
    await tester.pumpAndSettle();
    expect(publicar, 1);
    expect(nav.indice, 4);

    await tester.tap(find.text('Inicio'));
    await tester.pumpAndSettle();
    expect(find.text('pantalla inicio'), findsOneWidget);
  });
}
