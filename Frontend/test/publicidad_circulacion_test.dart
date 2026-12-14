import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/comun/avisos_comerciales.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/anuncios_en_circulacion.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_simulado.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/diseno/diapositiva_anuncio_local.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_anuncios_circulacion.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/modelos/modelos_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/destino_aviso_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/pantalla_detalle_campana.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/datos/repositorio_inicio_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/logica/controlador_inicio_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/categoria_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/local_universitario.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/producto_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/publicidad.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/pantalla/pantalla_inicio_marketplace.dart';
import 'package:upsa_eat/funcionalidades/notificaciones/modelos/notificacion.dart';

import 'apoyo_publicidad.dart';

/// Los anuncios de locales en el banner principal de Inicio: lo que circula
/// (`publicidad_en_circulacion`), las vistas por lotes
/// (`publicidad_registrar_vistas`) y la diapositiva.

String _ruta(String r) => 'https://ejemplo.supabase.co/anuncios/$r';

/// Una fila de `publicidad_en_circulacion`, como la arma el servidor.
Map<String, dynamic> _fila({
  String id = campanaPub,
  String tipo = 'local',
  Map<String, dynamic>? producto,
  String? enlace,
  String medioTipo = 'foto',
  String? path = 'u/anuncio_1.jpg',
  int hora = 10,
  String terminaEn = '2026-12-07T15:00:00+00:00', // 11:00 en La Paz
}) => {
  'id': id,
  'formato': 'directa',
  'nombre': 'Brownies del recreo',
  'medio': {'path': path, 'tipo': medioTipo, 'nombre': 'b.jpg'},
  'anunciado': 'Brownies',
  'local': {
    'id': localPub,
    'nombre': 'Dulces de Ana',
    'emoji': '🍰',
    'logo_path': null,
  },
  'destino': {'tipo': tipo, 'producto': producto, 'enlace': enlace},
  'hora': hora,
  'termina_en': terminaEn,
  'detalles': <String, dynamic>{},
};

AnuncioEnCirculacion _anuncio({
  String id = campanaPub,
  int hora = 10,
  TipoDestino destino = TipoDestino.local,
  String? enlace,
  DateTime? terminaEn,
}) => AnuncioEnCirculacion(
  id: id,
  nombre: 'Brownies del recreo',
  urlImagen: _ruta('u/a.jpg'),
  localId: localPub,
  localNombre: 'Dulces de Ana',
  destino: destino,
  enlace: enlace,
  hora: hora,
  terminaEn: terminaEn ?? DateTime.utc(2026, 12, 7, 15),
);

/// El repositorio de mentira: devuelve lo que se le diga y guarda lo que se
/// le manda.
class _Repo extends RepositorioAnunciosCirculacion {
  _Repo(this.lista);

  List<AnuncioEnCirculacion> lista;
  var pedidos = 0;
  var fallaCarga = false;
  var fallaEnvio = false;
  final lotes = <List<EventoVista>>[];

  @override
  Future<List<AnuncioEnCirculacion>> enCirculacion() async {
    pedidos++;
    if (fallaCarga) throw TimeoutException('sin red');
    return lista;
  }

  @override
  Future<int> registrarVistas(List<EventoVista> eventos) async {
    if (fallaEnvio) throw TimeoutException('sin red');
    lotes.add(List.of(eventos));
    return eventos.length;
  }

  List<EventoVista> get enviados => [for (final l in lotes) ...l];
}

Future<void> _asentar() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('lectura de publicidad_en_circulacion', () {
    AnuncioEnCirculacion? leer(Map<String, dynamic> json) =>
        AnuncioEnCirculacion.desdeJson(json, urlPublica: _ruta);

    test('un anuncio al local', () {
      final a = leer(_fila())!;
      expect(a.id, campanaPub);
      expect(a.urlImagen, _ruta('u/anuncio_1.jpg'));
      expect(a.localNombre, 'Dulces de Ana');
      expect(a.destino, TipoDestino.local);
      expect(a.hora, 10);
      expect(a.terminaEn, DateTime.utc(2026, 12, 7, 15));
    });

    test('un anuncio a un producto', () {
      final a = leer(
        _fila(
          tipo: 'producto',
          producto: {'id': productoPub, 'nombre': 'Brownie', 'emoji': '🍫'},
        ),
      )!;
      expect(a.destino, TipoDestino.producto);
      expect(a.productoId, productoPub);
    });

    test('un producto que ya no está lleva al local', () {
      // El servidor ya lo manda como local; y si llegara sin producto, igual.
      final a = leer(_fila(tipo: 'producto'))!;
      expect(a.destino, TipoDestino.local);
      expect(a.productoId, isNull);
    });

    test('un enlace https se conserva; uno raro lleva al local', () {
      final bueno = leer(
        _fila(tipo: 'enlace', enlace: 'https://instagram.com/ana'),
      )!;
      expect(bueno.destino, TipoDestino.enlace);
      expect(bueno.enlace, 'https://instagram.com/ana');
      final malo = leer(_fila(tipo: 'enlace', enlace: 'javascript:alert(1)'))!;
      expect(malo.destino, TipoDestino.local);
      expect(malo.enlace, isNull);
    });

    test('sin foto o con video no se muestra (por ahora solo fotos)', () {
      expect(leer(_fila(path: null)), isNull);
      expect(leer(_fila(medioTipo: 'video')), isNull);
    });

    test('vigencia: termina cuando termina su hora', () {
      final a = leer(_fila())!;
      expect(a.vigenteEn(DateTime.utc(2026, 12, 7, 14, 59)), isTrue);
      expect(a.vigenteEn(DateTime.utc(2026, 12, 7, 15)), isFalse);
    });
  });

  group('repositorio contra el servidor', () {
    test(
      'pide solo los directos y manda las vistas como las lee el servidor',
      () async {
        final llamadas = <({String ruta, Map<String, dynamic> cuerpo})>[];
        final cliente = SupabaseClient(
          'https://ejemplo.supabase.co',
          'clave-de-prueba',
          httpClient: MockClient((p) async {
            llamadas.add((
              ruta: p.url.path,
              cuerpo:
                  jsonDecode(utf8.decode(p.bodyBytes)) as Map<String, dynamic>,
            ));
            final cuerpo = p.url.path.endsWith('publicidad_en_circulacion')
                ? [_fila()]
                : 1;
            return http.Response(
              jsonEncode(cuerpo),
              200,
              headers: {'content-type': 'application/json'},
              request: p,
            );
          }),
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
        final repo = RepositorioAnunciosCirculacion(
          cliente: cliente,
          urlPublicaDe: _ruta,
        );
        final lista = await repo.enCirculacion();
        expect(lista.single.id, campanaPub);
        expect(llamadas.first.ruta, '/rest/v1/rpc/publicidad_en_circulacion');
        expect(llamadas.first.cuerpo, {
          'p_formatos': ['directa'],
        });

        final n = await repo.registrarVistas([
          const EventoVista(campana: campanaPub, hora: 10),
          const EventoVista(campana: campanaPub, hora: 10, toco: true),
        ]);
        expect(n, 1);
        expect(llamadas.last.ruta, '/rest/v1/rpc/publicidad_registrar_vistas');
        expect(llamadas.last.cuerpo, {
          'p_eventos': [
            {'campana': campanaPub, 'hora': 10, 'toco': false},
            {'campana': campanaPub, 'hora': 10, 'toco': true},
          ],
        });
      },
    );
  });

  group('controlador', () {
    late _Repo repo;
    late DateTime ahora;
    late ControladorAnunciosCirculacion c;

    ControladorAnunciosCirculacion armar({int lote = 20}) =>
        ControladorAnunciosCirculacion(
          repositorio: repo,
          reloj: () => ahora,
          tamanoLote: lote,
        );

    setUp(() {
      repo = _Repo([_anuncio()]);
      ahora = DateTime.utc(2026, 12, 7, 14, 5); // 10:05 en La Paz
      c = armar();
      addTearDown(c.dispose);
    });

    test('carga lo que circula y avisa', () async {
      var avisos = 0;
      c.addListener(() => avisos++);
      await c.cargar();
      expect(c.anuncios.single.id, campanaPub);
      expect(avisos, 1);
    });

    test('un fallo de carga deja lo que había y no avisa', () async {
      await c.cargar();
      repo.fallaCarga = true;
      var avisos = 0;
      c.addListener(() => avisos++);
      await c.cargar();
      expect(c.anuncios, hasLength(1));
      expect(avisos, 0);
    });

    test('un anuncio vencido ya no sale', () async {
      await c.cargar();
      ahora = DateTime.utc(2026, 12, 7, 15, 0, 1);
      expect(c.anuncios, isEmpty);
    });

    test('sin sondeo: revisar seguido no vuelve a pedir', () async {
      await c.cargar();
      for (var i = 0; i < 5; i++) {
        c.revisar();
      }
      await _asentar();
      expect(repo.pedidos, 1);
    });

    test(
      'revisar vuelve a pedir al cambiar la hora o pasados 10 minutos',
      () async {
        await c.cargar();
        ahora = DateTime.utc(2026, 12, 7, 14, 20);
        c.revisar(); // pasaron 15 minutos
        await _asentar();
        expect(repo.pedidos, 2);
        ahora = DateTime.utc(2026, 12, 7, 15, 0, 5);
        c.revisar(); // cambió la hora (y venció el anuncio)
        await _asentar();
        expect(repo.pedidos, 3);
      },
    );

    test('sin haber cargado nada, revisar carga', () async {
      c.revisar();
      await _asentar();
      expect(repo.pedidos, 1);
    });

    test('una vista se cuenta una vez por campaña y hora', () async {
      c
        ..vista(_anuncio())
        ..vista(_anuncio())
        ..vista(_anuncio(hora: 11));
      await c.enviarVistas();
      expect(repo.enviados.map((e) => (e.campana, e.hora, e.toco)), [
        (campanaPub, 10, false),
        (campanaPub, 11, false),
      ]);
      // Ya contada: no se repite aunque se vuelva a ver.
      c.vista(_anuncio());
      await c.enviarVistas();
      expect(repo.lotes, hasLength(1));
    });

    test(
      'las vistas van por lotes: no se manda una llamada por vista',
      () async {
        c = armar(lote: 3);
        addTearDown(c.dispose);
        c
          ..vista(_anuncio(id: '00000000-0000-4000-8000-000000000001'))
          ..vista(_anuncio(id: '00000000-0000-4000-8000-000000000002'));
        await _asentar();
        expect(repo.lotes, isEmpty);
        c.vista(_anuncio(id: '00000000-0000-4000-8000-000000000003'));
        await _asentar();
        expect(repo.lotes, hasLength(1));
        expect(repo.lotes.single, hasLength(3));
      },
    );

    test(
      'lo que lleva más de un minuto en la cola se manda al revisar',
      () async {
        c.vista(_anuncio());
        c.revisar();
        await _asentar();
        expect(repo.lotes, isEmpty);
        ahora = ahora.add(const Duration(seconds: 61));
        c.revisar();
        await _asentar();
        expect(repo.lotes, hasLength(1));
      },
    );

    test(
      'un toque se manda enseguida, una sola vez, y reemplaza a la vista',
      () async {
        c.vista(_anuncio());
        c.toque(_anuncio());
        c.toque(_anuncio());
        await _asentar();
        expect(repo.enviados.map((e) => e.toco), [true]);
      },
    );

    test(
      'si falla el envío, las vistas quedan para el próximo intento',
      () async {
        repo.fallaEnvio = true;
        c.vista(_anuncio());
        await c.enviarVistas();
        expect(repo.lotes, isEmpty);
        repo.fallaEnvio = false;
        await c.enviarVistas();
        expect(repo.enviados.single.campana, campanaPub);
      },
    );

    test('limpiar olvida anuncios, cola y lo ya contado', () async {
      await c.cargar();
      c.vista(_anuncio());
      c.limpiar();
      expect(c.anuncios, isEmpty);
      await c.enviarVistas();
      expect(repo.lotes, isEmpty);
      // Lo ya contado se olvida: otra cuenta cuenta de nuevo.
      c.vista(_anuncio());
      await c.enviarVistas();
      expect(repo.enviados, hasLength(1));
    });
  });

  group('la diapositiva', () {
    Future<void> montar(WidgetTester tester, Widget hijo, {ThemeData? tema}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: tema,
            home: Scaffold(
              body: SizedBox(width: 360, height: 214, child: hijo),
            ),
          ),
        );

    testWidgets('muestra la marca de anuncio y el local, y avisa al tocarla', (
      tester,
    ) async {
      var toques = 0;
      await montar(
        tester,
        DiapositivaAnuncioLocal(
          anuncio: _anuncio(),
          anchoVisible: 360,
          alTocar: () => toques++,
        ),
      );
      expect(find.text('Anuncio'), findsOneWidget);
      expect(find.text('Dulces de Ana'), findsOneWidget);
      await tester.tap(find.byType(DiapositivaAnuncioLocal));
      expect(toques, 1);
    });

    testWidgets('se arma igual en modo Noche', (tester) async {
      await montar(
        tester,
        DiapositivaAnuncioLocal(
          anuncio: _anuncio(),
          anchoVisible: 360,
          alTocar: () {},
        ),
        tema: ThemeData.dark(),
      );
      expect(find.text('Anuncio'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('un enlace pide confirmación y solo entonces abre', (
      tester,
    ) async {
      final abiertos = <Uri>[];
      final anuncio = _anuncio(
        destino: TipoDestino.enlace,
        enlace: 'https://instagram.com/ana',
      );
      late BuildContext contexto;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              contexto = c;
              return const SizedBox();
            },
          ),
        ),
      );
      Future<void> tocar() => abrirDestinoAnuncio(
        contexto,
        anuncio,
        abrirEnlace: (u) async {
          abiertos.add(u);
          return true;
        },
      );

      unawaited(tocar());
      await tester.pumpAndSettle();
      expect(find.text('Vas a salir de U market'), findsOneWidget);
      expect(find.textContaining('instagram.com'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(abiertos, isEmpty);

      unawaited(tocar());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
      expect(abiertos, [Uri.parse('https://instagram.com/ana')]);
    });
  });

  group('el banner de Inicio', () {
    late ControladorInicioMarketplace inicio;
    late _Repo repo;
    late ControladorAnunciosCirculacion anuncios;

    setUp(() {
      inicio = ControladorInicioMarketplace(_BaseFalsa());
      repo = _Repo([_anuncio()]);
      anuncios = ControladorAnunciosCirculacion(
        repositorio: repo,
        reloj: () => DateTime.utc(2026, 12, 7, 14, 5),
      );
    });

    tearDown(() {
      inicio.dispose();
      anuncios.dispose();
    });

    Future<void> abrir(WidgetTester tester) async {
      final carga = inicio.cargar();
      await tester.pump(ControladorInicioMarketplace.esperaVisual);
      await carga;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PantallaInicioMarketplace(
              controlador: inicio,
              anuncios: anuncios,
            ),
          ),
        ),
      );
    }

    /// Pasa el tiempo del autoplay (5 s) y la animación de la página.
    Future<void> siguientePagina(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('sin anuncios queda exactamente como hoy', (tester) async {
      repo.lista = const [];
      await abrir(tester);
      await tester.runAsync(anuncios.cargar);
      await tester.pump();
      expect(find.textContaining('Todo el campus'), findsOneWidget);
      // Recorre todo el banner: nunca aparece uno de locales.
      for (var i = 0; i < 3; i++) {
        await siguientePagina(tester);
      }
      expect(find.byType(DiapositivaAnuncioLocal), findsNothing);
      expect(find.text('Anuncio'), findsNothing);
      expect(repo.enviados, isEmpty);
    });

    testWidgets('con anuncios, uno entra intercalado y cuenta su vista', (
      tester,
    ) async {
      await abrir(tester);
      await tester.runAsync(anuncios.cargar);
      await tester.pump();
      // Primero sigue el banner de siempre.
      expect(find.textContaining('Todo el campus'), findsOneWidget);
      expect(find.byType(DiapositivaAnuncioLocal), findsNothing);

      await siguientePagina(tester);
      expect(find.byType(DiapositivaAnuncioLocal), findsOneWidget);
      expect(find.text('Dulces de Ana'), findsOneWidget);

      await tester.runAsync(anuncios.enviarVistas);
      expect(repo.enviados.single.campana, campanaPub);
      expect(repo.enviados.single.hora, 10);
      expect(repo.enviados.single.toco, isFalse);

      // Y el siguiente vuelve a ser uno nuestro.
      await siguientePagina(tester);
      expect(find.byType(DiapositivaAnuncioLocal), findsNothing);
    });

    testWidgets('con anuncios y en modo Noche no hay errores de dibujo', (
      tester,
    ) async {
      await abrir(tester);
      await tester.runAsync(anuncios.cargar);
      await tester.pump();
      await siguientePagina(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('avisos tocables de Publicidad', () {
    Notificacion aviso(String tipo, {String? campana}) =>
        Notificacion.desdeMapa({
          'id': 'n1',
          'type': tipo,
          'title': 'T',
          'body': 'C',
          'created_at': '2026-12-07T14:00:00+00:00',
          'campana_id': campana,
          'read_at': null,
        });

    test('Notificacion lee campana_id y lo conserva al marcarla leída', () {
      final a = aviso('anuncio_inicio', campana: campanaPub);
      expect(a.campanaId, campanaPub);
      expect(a.esDePublicidad, isTrue);
      expect(a.llevaAAlgunSitio, isTrue);
      expect(a.comoLeida(DateTime(2026)).campanaId, campanaPub);
    });

    test('un aviso que no es de Publicidad no lo es', () {
      final a = aviso('pedido_recibido');
      expect(a.esDePublicidad, isFalse);
      expect(a.campanaId, isNull);
      expect(a.llevaAAlgunSitio, isFalse);
    });

    test('resuelve la campaña del aviso, o null si ya no existe', () async {
      final fuente = ControladorPublicidad(RepositorioPublicidadSimulado());
      addTearDown(fuente.dispose);
      await fuente.cargar();
      final id = fuente.misAnuncios().first.id;
      final c = await resolverCampanaDeAviso(
        fuente,
        aviso('anuncio_proximo', campana: id),
      );
      expect(c?.id, id);
      expect(
        await resolverCampanaDeAviso(
          fuente,
          aviso('anuncio_proximo', campana: 'no-existe'),
        ),
        isNull,
      );
      expect(
        await resolverCampanaDeAviso(fuente, aviso('anuncio_proximo')),
        isNull,
      );
    });

    testWidgets('tocarlo abre el detalle de esa campaña', (tester) async {
      final fuente = ControladorPublicidad(
        RepositorioPublicidadSimulado(),
        avisador: AvisadorEnMemoria(),
      );
      addTearDown(fuente.dispose);
      await tester.runAsync(fuente.cargar);
      final id = fuente.misAnuncios().first.id;
      late BuildContext contexto;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              contexto = c;
              return const Scaffold(body: SizedBox());
            },
          ),
        ),
      );
      unawaited(
        abrirAvisoPublicidad(
          contexto,
          aviso('anuncio_inicio', campana: id),
          fuente: fuente,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PantallaDetalleCampana), findsOneWidget);
    });

    testWidgets('una campaña que ya no está lo dice', (tester) async {
      final fuente = ControladorPublicidad(
        RepositorioPublicidadSimulado(),
        avisador: AvisadorEnMemoria(),
      );
      addTearDown(fuente.dispose);
      await tester.runAsync(fuente.cargar);
      late BuildContext contexto;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              contexto = c;
              return const Scaffold(body: SizedBox());
            },
          ),
        ),
      );
      unawaited(
        abrirAvisoPublicidad(
          contexto,
          aviso('anuncio_inicio', campana: 'no-existe'),
          fuente: fuente,
        ),
      );
      await tester.pump();
      // La simulación tarda un poco en releer (su demora de ejemplo).
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Esto ya no está disponible.'), findsOneWidget);
      expect(find.byType(PantallaDetalleCampana), findsNothing);
    });
  });
}

/// El inicio sin nada: solo importa el banner.
class _BaseFalsa extends RepositorioInicioMarketplace {
  @override
  Future<({List<ProductoMarketplace> publicaciones, int filas})>
  obtenerPublicaciones({
    int desde = 0,
    int cantidad = RepositorioInicioMarketplace.tandaPublicaciones,
  }) async => (publicaciones: const <ProductoMarketplace>[], filas: 0);

  @override
  Future<List<CategoriaMarketplace>> obtenerCategorias() async => const [];

  @override
  Future<List<ProductoMarketplace>> obtenerPublicacionesPopulares() async =>
      const [];

  @override
  Future<List<LocalUniversitario>> obtenerLocalesMasVistos() async => const [];

  @override
  Future<List<Publicidad>> obtenerPublicidad() async => const [];
}
