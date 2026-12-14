import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/configuracion_aplicacion/configuracion_tema.dart';
import 'package:upsa_eat/funcionalidades/locales_universitarios/logica/controlador_locales.dart';
import 'package:upsa_eat/funcionalidades/locales_universitarios/pantalla/pantalla_locales_universitarios.dart';
import 'package:upsa_eat/funcionalidades/navegacion_principal/datos/indices_navegacion.dart';
import 'package:upsa_eat/funcionalidades/navegacion_principal/diseno/barra_principal.dart';
import 'package:upsa_eat/funcionalidades/navegacion_principal/logica/controlador_navegacion_principal.dart';
import 'package:upsa_eat/funcionalidades/navegacion_principal/pantalla/pantalla_navegacion_principal.dart';

/// La barra de cinco botones: Inicio, Locales, Publicar (al centro, que abre
/// una hoja y no es página), Partners y Perfil. La pastilla naranja sigue al
/// PageView en cada cuadro del arrastre.
void main() {
  late ControladorNavegacionPrincipal nav;
  var publicaciones = 0;

  setUp(() {
    nav = ControladorNavegacionPrincipal();
    publicaciones = 0;
  });

  tearDown(() => nav.dispose());

  Future<void> montar(
    WidgetTester tester, {
    ThemeData? tema,
    double ancho = 360,
    double escalaTexto = 1,
    bool reducirMovimiento = false,
    List<Widget>? pantallas,
  }) async {
    tester.view
      ..physicalSize = Size(ancho, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: tema ?? ConfiguracionTema.temaClaro,
        builder: (context, hijo) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(escalaTexto),
            disableAnimations: reducirMovimiento,
          ),
          child: hijo!,
        ),
        home: PantallaNavegacionPrincipal(
          controlador: nav,
          pantallas:
              pantallas ??
              const [
                Center(child: Text('pantalla inicio')),
                Center(child: Text('pantalla locales')),
                Center(child: Text('pantalla partners')),
                Center(child: Text('pantalla perfil')),
              ],
          camara: const Center(child: Text('pantalla camara')),
          alAbrirPublicacion: () => publicaciones++,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder pastilla() => find.byKey(BarraPrincipal.clavePastilla);
  double centroPastilla(WidgetTester tester) => tester.getCenter(pastilla()).dx;
  double centroBoton(WidgetTester tester, String etiqueta) =>
      tester.getCenter(find.text(etiqueta)).dx;

  const etiquetas = ['Inicio', 'Locales', 'Publicar', 'Partners', 'Perfil'];

  group('numeración de índices y páginas', () {
    test('la cámara es la página 0 y Publicar no tiene página', () {
      expect(IndicesNavegacion.paginaDeIndice(IndicesNavegacion.camara), 0);
      expect(IndicesNavegacion.paginaDeIndice(IndicesNavegacion.inicio), 1);
      expect(IndicesNavegacion.paginaDeIndice(IndicesNavegacion.locales), 2);
      expect(IndicesNavegacion.paginaDeIndice(IndicesNavegacion.partners), 3);
      expect(IndicesNavegacion.paginaDeIndice(IndicesNavegacion.perfil), 4);
    });

    test('de página a índice y de vuelta coinciden en toda sección', () {
      for (final indice in [-1, 0, 1, 3, 4]) {
        expect(
          IndicesNavegacion.indiceDePagina(
            IndicesNavegacion.paginaDeIndice(indice),
          ),
          indice,
        );
      }
      // Ninguna página produce el índice de Publicar.
      for (var pagina = 0; pagina <= 4; pagina++) {
        expect(
          IndicesNavegacion.indiceDePagina(pagina),
          isNot(IndicesNavegacion.publicar),
        );
      }
    });

    test('la posición de la pastilla se queda en Inicio al ir a la cámara', () {
      expect(IndicesNavegacion.seccionFraccionaria(0), 0);
      expect(IndicesNavegacion.seccionFraccionaria(.4), 0);
      expect(IndicesNavegacion.seccionFraccionaria(1), 0);
      expect(IndicesNavegacion.seccionFraccionaria(2.5), 1.5);
      expect(IndicesNavegacion.seccionFraccionaria(4), 3);
      expect(IndicesNavegacion.seccionFraccionaria(4.3), 3);
    });
  });

  group('orden y toques', () {
    testWidgets('cinco destinos de izquierda a derecha, Publicar al centro', (
      tester,
    ) async {
      await montar(tester);
      final xs = [for (final e in etiquetas) centroBoton(tester, e)];
      for (var i = 1; i < xs.length; i++) {
        expect(xs[i], greaterThan(xs[i - 1]), reason: etiquetas[i]);
      }
      // Publicar está en el centro de la pantalla.
      expect(xs[2], closeTo(180, 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('tocar Locales, Partners y Perfil cambia de página', (
      tester,
    ) async {
      await montar(tester);
      expect(find.text('pantalla inicio'), findsOneWidget);

      await tester.tap(find.text('Locales'));
      await tester.pumpAndSettle();
      expect(nav.indice, IndicesNavegacion.locales);
      expect(find.text('pantalla locales'), findsOneWidget);

      await tester.tap(find.text('Partners'));
      await tester.pumpAndSettle();
      expect(nav.indice, IndicesNavegacion.partners);
      expect(find.text('pantalla partners'), findsOneWidget);

      await tester.tap(find.text('Perfil'));
      await tester.pumpAndSettle();
      expect(nav.indice, IndicesNavegacion.perfil);
      expect(find.text('pantalla perfil'), findsOneWidget);

      await tester.tap(find.text('Inicio'));
      await tester.pumpAndSettle();
      expect(nav.indice, IndicesNavegacion.inicio);
      expect(find.text('pantalla inicio'), findsOneWidget);
      expect(publicaciones, 0);
    });

    testWidgets('tocar Publicar abre la hoja y no cambia de página', (
      tester,
    ) async {
      await montar(tester);
      await tester.tap(find.text('Locales'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Publicar'));
      await tester.pumpAndSettle();
      expect(publicaciones, 1);
      expect(nav.indice, IndicesNavegacion.locales);
      expect(find.text('pantalla locales'), findsOneWidget);

      // También con el toque en el "+" que sobresale de la cápsula.
      final centro = tester.getCenter(find.text('Publicar'));
      await tester.tapAt(Offset(centro.dx, centro.dy - 38));
      await tester.pumpAndSettle();
      expect(publicaciones, 2);
      expect(nav.indice, IndicesNavegacion.locales);
    });

    testWidgets(
      'el hueco sobre la cápsula, fuera de Publicar, deja pasar el toque',
      (tester) async {
        await montar(tester);
        // Encima de la cápsula, fuera del botón central, el toque es del
        // contenido y no de la barra.
        final barra = tester.getTopLeft(find.byType(BarraPrincipal));
        await tester.tapAt(Offset(40, barra.dy + 4));
        await tester.pumpAndSettle();
        expect(publicaciones, 0);
        expect(nav.indice, IndicesNavegacion.inicio);
      },
    );
  });

  group('deslizamiento', () {
    testWidgets('Inicio a Locales a Partners a Perfil salta Publicar', (
      tester,
    ) async {
      await montar(tester);
      final vistos = <int>[nav.indice];
      nav.addListener(() => vistos.add(nav.indice));

      for (final texto in [
        'pantalla locales',
        'pantalla partners',
        'pantalla perfil',
      ]) {
        await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
        await tester.pumpAndSettle();
        expect(find.text(texto), findsOneWidget);
      }
      expect(vistos, [0, 1, 3, 4]);

      // Y de vuelta.
      for (final texto in [
        'pantalla partners',
        'pantalla locales',
        'pantalla inicio',
      ]) {
        await tester.fling(find.byType(PageView), const Offset(300, 0), 1500);
        await tester.pumpAndSettle();
        expect(find.text(texto), findsOneWidget);
      }
      expect(vistos, [0, 1, 3, 4, 3, 1, 0]);
      expect(vistos, isNot(contains(IndicesNavegacion.publicar)));
      expect(publicaciones, 0);
    });

    testWidgets('la pastilla acompaña al dedo cuadro a cuadro', (tester) async {
      await montar(tester);
      final inicio = centroBoton(tester, 'Inicio');
      final locales = centroBoton(tester, 'Locales');
      expect(centroPastilla(tester), closeTo(inicio, 1));

      final gesto = await tester.startGesture(const Offset(180, 300));
      var anterior = centroPastilla(tester);
      // 360 px de ancho: cada 90 px es un cuarto de página.
      for (var paso = 1; paso <= 4; paso++) {
        await gesto.moveBy(const Offset(-90, 0));
        await tester.pump();
        final ahora = centroPastilla(tester);
        expect(ahora, greaterThan(anterior), reason: 'paso $paso');
        expect(
          ahora,
          closeTo(inicio + (locales - inicio) * paso / 4, 1.5),
          reason: 'paso $paso',
        );
        anterior = ahora;
      }
      // Todavía con el dedo puesto: ya está sobre Locales sin haber soltado.
      expect(centroPastilla(tester), closeTo(locales, 1.5));
      await gesto.up();
      await tester.pumpAndSettle();
      expect(nav.indice, IndicesNavegacion.locales);
      expect(centroPastilla(tester), closeTo(locales, 1));
    });

    testWidgets('entre Locales y Partners la pastilla pasa por Publicar', (
      tester,
    ) async {
      await montar(tester);
      await tester.tap(find.text('Locales'));
      await tester.pumpAndSettle();
      final locales = centroBoton(tester, 'Locales');
      final partners = centroBoton(tester, 'Partners');
      final centro = centroBoton(tester, 'Publicar');

      final gesto = await tester.startGesture(const Offset(180, 300));
      await gesto.moveBy(const Offset(-180, 0));
      await tester.pump();
      // A media página, a medio camino: justo bajo el botón central.
      expect(centroPastilla(tester), closeTo(centro, 1.5));
      await gesto.moveBy(const Offset(-180, 0));
      await tester.pump();
      expect(centroPastilla(tester), closeTo(partners, 1.5));
      await gesto.up();
      await tester.pumpAndSettle();
      expect(nav.indice, IndicesNavegacion.partners);
      expect(centroPastilla(tester), closeTo(partners, 1));
      expect(locales, lessThan(centro));
    });

    testWidgets('al tocar un botón la pastilla viaja con la página', (
      tester,
    ) async {
      await montar(tester);
      await tester.tap(find.text('Perfil'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      // A mitad del viaje no está ni en Inicio ni en Perfil.
      final enRuta = centroPastilla(tester);
      expect(enRuta, greaterThan(centroBoton(tester, 'Inicio') + 20));
      expect(enRuta, lessThan(centroBoton(tester, 'Perfil') - 20));
      await tester.pumpAndSettle();
      expect(nav.indice, IndicesNavegacion.perfil);
      expect(centroPastilla(tester), closeTo(centroBoton(tester, 'Perfil'), 1));
    });

    testWidgets('con animaciones reducidas el toque cambia sin viaje', (
      tester,
    ) async {
      await montar(tester, reducirMovimiento: true);
      await tester.tap(find.text('Perfil'));
      // Un cuadro para el salto y otro para que la pastilla lo alcance.
      await tester.pump();
      await tester.pump();
      expect(find.text('pantalla perfil'), findsOneWidget);
      expect(centroPastilla(tester), closeTo(centroBoton(tester, 'Perfil'), 1));
    });

    testWidgets(
      'a la izquierda de Inicio está la cámara y la barra se retira',
      (tester) async {
        await montar(tester);
        await tester.fling(find.byType(PageView), const Offset(300, 0), 1500);
        await tester.pumpAndSettle();
        expect(nav.indice, IndicesNavegacion.camara);
        expect(find.text('pantalla camara'), findsOneWidget);
        final alto = tester.view.physicalSize.height;
        expect(
          tester.getTopLeft(find.byType(BarraPrincipal)).dy,
          greaterThanOrEqualTo(alto),
        );

        await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
        await tester.pumpAndSettle();
        expect(nav.indice, IndicesNavegacion.inicio);
        expect(
          tester.getTopLeft(find.byType(BarraPrincipal)).dy,
          lessThan(alto - 60),
        );
      },
    );
  });

  group('Locales como pestaña', () {
    testWidgets(
      'la pantalla de locales vive en el PageView, sin botón de volver',
      (tester) async {
        final locales = ControladorLocales()..cargando = false;
        addTearDown(locales.dispose);
        await montar(
          tester,
          pantallas: [
            const Center(child: Text('pantalla inicio')),
            PantallaLocalesUniversitarios(
              alCrearLocal: () {},
              yaTieneLocal: false,
              controladorExterno: locales,
              bordeCurvoInferior: true,
            ),
            const Center(child: Text('pantalla partners')),
            const Center(child: Text('pantalla perfil')),
          ],
        );
        await tester.tap(find.text('Locales').last);
        await tester.pumpAndSettle();

        expect(nav.indice, IndicesNavegacion.locales);
        expect(find.text('Todos los locales'), findsOneWidget);
        expect(find.byType(AppBar), findsNothing);
        expect(find.byType(BackButton), findsNothing);
        expect(tester.takeException(), isNull);

        // Ir y volver conserva la misma pantalla: un solo estado vivo.
        final estado = tester.state(find.byType(PantallaLocalesUniversitarios));
        await tester.tap(find.text('Perfil'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Locales').last);
        await tester.pumpAndSettle();
        expect(
          tester.state(find.byType(PantallaLocalesUniversitarios)),
          same(estado),
        );
        expect(find.byType(PantallaLocalesUniversitarios), findsOneWidget);
      },
    );
  });

  group('aspecto y accesibilidad', () {
    for (final (nombre, tema) in [
      ('claro', ConfiguracionTema.temaClaro),
      ('Noche', ConfiguracionTema.temaOscuro),
    ]) {
      testWidgets('a 320 px y texto grande, sin desbordes ($nombre)', (
        tester,
      ) async {
        await montar(tester, tema: tema, ancho: 320, escalaTexto: 1.6);
        for (final e in etiquetas) {
          expect(find.text(e), findsOneWidget, reason: e);
        }
        // Ninguna etiqueta se sale del ancho de su botón.
        final ancho = (320 - 28 - BarraPrincipal.anchoCentro) / 4;
        for (final e in etiquetas) {
          expect(
            tester.getRect(find.text(e)).width,
            // Publicar tiene su propia columna, un poco más ancha.
            lessThanOrEqualTo(
              (e == 'Publicar' ? BarraPrincipal.anchoCentro : ancho) + 1,
            ),
            reason: e,
          );
        }
        for (final destino in ['Locales', 'Partners', 'Perfil']) {
          await tester.tap(find.text(destino));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('colores del tema, no fijos ($nombre)', (tester) async {
        await montar(tester, tema: tema);
        final oscuro = tema.brightness == Brightness.dark;
        final texto = tester.widget<Text>(find.text('Locales'));
        expect(
          texto.style?.color,
          oscuro ? ConfiguracionTema.crema : ConfiguracionTema.grafito,
        );
        final decoracion =
            tester
                    .widget<DecoratedBox>(
                      find.descendant(
                        of: pastilla(),
                        matching: find.byType(DecoratedBox),
                      ),
                    )
                    .decoration
                as BoxDecoration;
        expect(decoracion.color, ConfiguracionTema.naranjaCoral);
        // La cápsula toma la superficie del tema.
        final capsulas = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((d) => d.decoration)
            .whereType<BoxDecoration>()
            .where((d) => d.boxShadow != null && d.border != null)
            .map((d) => d.color);
        expect(
          capsulas,
          contains(
            oscuro
                ? ConfiguracionTema.superficieOscura
                : ConfiguracionTema.cremaSuperficie,
          ),
        );
      });
    }

    testWidgets('semántica: etiqueta, botón y estado seleccionado', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      await montar(tester);

      SemanticsData datos(String etiqueta) => tester
          .getSemantics(find.bySemanticsLabel(etiqueta))
          .getSemanticsData();

      for (final e in etiquetas) {
        final d = datos(e);
        expect(d.flagsCollection.isButton, isTrue, reason: e);
        expect(d.hasAction(SemanticsAction.tap), isTrue, reason: e);
      }
      expect(datos('Inicio').flagsCollection.isSelected, Tristate.isTrue);
      for (final e in ['Locales', 'Partners', 'Perfil']) {
        expect(
          datos(e).flagsCollection.isSelected,
          isNot(Tristate.isTrue),
          reason: e,
        );
      }
      // Publicar es una acción: nunca queda seleccionado.
      expect(
        datos('Publicar').flagsCollection.isSelected,
        isNot(Tristate.isTrue),
      );

      await tester.tap(find.text('Partners'));
      await tester.pumpAndSettle();
      expect(datos('Partners').flagsCollection.isSelected, Tristate.isTrue);
      expect(
        datos('Inicio').flagsCollection.isSelected,
        isNot(Tristate.isTrue),
      );
      semantica.dispose();
    });

    testWidgets('cada botón mide al menos 48 dp de alto y de ancho', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      await montar(tester, ancho: 320);
      for (final e in etiquetas) {
        final nodo = tester.getSemantics(find.bySemanticsLabel(e));
        expect(nodo.rect.width, greaterThanOrEqualTo(48), reason: e);
        expect(nodo.rect.height, greaterThanOrEqualTo(48), reason: e);
      }
      semantica.dispose();
    });

    testWidgets('Publicar es más grande que los demás y sobresale', (
      tester,
    ) async {
      await montar(tester);
      final semantica = tester.ensureSemantics();
      final publicar = tester.getRect(find.bySemanticsLabel('Publicar'));
      final inicio = tester.getRect(find.bySemanticsLabel('Inicio'));
      expect(publicar.top, lessThan(inicio.top));
      expect(publicar.height, greaterThan(inicio.height));
      semantica.dispose();
    });
  });
}
