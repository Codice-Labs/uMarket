import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/datos/repositorio_inicio_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/logica/controlador_inicio_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/categoria_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/local_universitario.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/persona_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/producto_marketplace.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/modelos/publicidad.dart';
import 'package:upsa_eat/funcionalidades/inicio_marketplace/pantalla/pantalla_inicio_marketplace.dart';
import 'package:upsa_eat/funcionalidades/perfil_vendedor/pantalla/pantalla_perfil_publico_vendedor.dart';

/// El buscador sacaba los negocios y las personas solo de las publicaciones:
/// con el catalogo vacio no se encontraba a nadie. Ahora la base los busca
/// directo, tengan o no algo publicado.
void main() {
  late _BaseFalsa base;
  late ControladorInicioMarketplace controlador;

  Future<void> abrirInicio(WidgetTester tester) async {
    final carga = controlador.cargar();
    await tester.pump(ControladorInicioMarketplace.esperaVisual);
    await carga;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PantallaInicioMarketplace(controlador: controlador),
        ),
      ),
    );
  }

  Future<void> buscar(WidgetTester tester, String texto) async {
    controlador.buscar(texto);
    await tester.pump();
  }

  /// Pasada la espera de escribir y la respuesta de la base.
  Future<void> responder(WidgetTester tester) async {
    await tester.pump(ControladorInicioMarketplace.esperaBusqueda);
    await tester.pump(const Duration(milliseconds: 10));
  }

  setUp(() {
    base = _BaseFalsa();
    controlador = ControladorInicioMarketplace(base);
  });

  tearDown(() => controlador.dispose());

  testWidgets('sin publicaciones, encuentra el negocio y a la persona', (
    tester,
  ) async {
    await abrirInicio(tester);
    await buscar(tester, 'cuñapes');
    await responder(tester);

    expect(base.busquedas, ['cuñapes']);
    expect(find.text('Negocios'), findsOneWidget);
    expect(find.text('Cuñapés del Bloque C'), findsOneWidget);
    // De quien es: tambien se encuentra por el nombre del dueño.
    expect(find.text('Comida · Ana Pérez'), findsOneWidget);
    expect(find.text('Publicaciones'), findsNothing);

    await buscar(tester, 'soliz');
    await responder(tester);
    expect(find.text('Personas'), findsOneWidget);
    expect(find.text('Mariana Soliz'), findsOneWidget);
    expect(find.text('Diseño Gráfico'), findsOneWidget, reason: 'su carrera');
  });

  testWidgets('quien nunca publico abre su perfil desde el buscador', (
    tester,
  ) async {
    await abrirInicio(tester);
    await buscar(tester, 'soliz');
    await responder(tester);

    await tester.tap(find.text('Mariana Soliz'));
    await tester.pumpAndSettle();

    final perfil = tester.widget<PantallaPerfilPublicoVendedor>(
      find.byType(PantallaPerfilPublicoVendedor),
    );
    expect(perfil.local.duenoId, 'u2');
    expect(perfil.local.vendedorNombre, 'Mariana Soliz');
    expect(find.text('Todavía no publicó nada.'), findsOneWidget);
  });

  testWidgets('no dice que no hay nada hasta que la base responde', (
    tester,
  ) async {
    await abrirInicio(tester);
    await buscar(tester, 'zzz');

    expect(controlador.buscandoEnServidor, isTrue);
    expect(find.text('Buscando en todo U market…'), findsOneWidget);
    expect(find.textContaining('No encontramos'), findsNothing);

    await responder(tester);
    expect(controlador.buscandoEnServidor, isFalse);
    expect(find.text('No encontramos “zzz”'), findsOneWidget);
    expect(find.text('Buscando en todo U market…'), findsNothing);
  });

  testWidgets('con una letra no pregunta a la base', (tester) async {
    await abrirInicio(tester);
    await buscar(tester, 'q');
    await responder(tester);

    expect(base.busquedas, isEmpty);
    expect(find.text('Sigue escribiendo'), findsOneWidget);
  });

  testWidgets('si una busqueda falla, las otras responden igual', (
    tester,
  ) async {
    base.personasFallan = true;
    await abrirInicio(tester);
    await buscar(tester, 'cuñapes');
    await responder(tester);

    expect(controlador.personasHalladas, isEmpty);
    expect(find.text('Cuñapés del Bloque C'), findsOneWidget);
  });

  testWidgets('un espacio personal sale como persona, no como negocio', (
    tester,
  ) async {
    await abrirInicio(tester);
    await buscar(tester, 'ana');
    await responder(tester);

    // Ana tiene su espacio personal y un negocio: ella va en Personas una
    // sola vez, y en Negocios solo el local de verdad.
    expect(find.text('Ana Pérez'), findsOneWidget);
    expect(find.text('Cuñapés del Bloque C'), findsOneWidget);
  });
}

LocalUniversitario _local({
  required String id,
  required String nombre,
  required String duenoId,
  required String dueno,
  bool personal = false,
}) => LocalUniversitario(
  id: id,
  nombre: nombre,
  categoriaId: 'comida',
  categoria: 'Comida',
  descripcion: 'Recién horneados',
  calificacion: 0,
  tiempoEstimado: '',
  estaAbierto: true,
  costoEntrega: 0,
  emoji: '🧀',
  colorHexadecimal: 0xFFE6E1D5,
  esPersonal: personal,
  vendedorNombre: dueno,
  duenoId: duenoId,
);

/// Una base sin ninguna publicacion: solo locales y personas.
class _BaseFalsa extends RepositorioInicioMarketplace {
  final busquedas = <String>[];
  bool personasFallan = false;

  static final _locales = [
    _local(
      id: 'l1',
      nombre: 'Cuñapés del Bloque C',
      duenoId: 'u1',
      dueno: 'Ana Pérez',
    ),
    _local(
      id: 'l2',
      nombre: 'Ana Pérez',
      duenoId: 'u1',
      dueno: 'Ana Pérez',
      personal: true,
    ),
  ];

  static const _personas = [
    PersonaMarketplace(id: 'u1', nombre: 'Ana Pérez', carrera: ''),
    PersonaMarketplace(
      id: 'u2',
      nombre: 'Mariana Soliz',
      carrera: 'Diseño Gráfico',
    ),
  ];

  /// Como `texto_buscable`: sin mayusculas ni tildes, con la ñ.
  static String _plano(String texto) => texto
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u');

  @override
  Future<List<ProductoMarketplace>> buscarPublicaciones(
    String texto, {
    int cantidad = 60,
  }) async {
    busquedas.add(texto);
    return const [];
  }

  @override
  Future<List<LocalUniversitario>> buscarLocales(String texto) async => [
    for (final local in _locales)
      if (_plano('${local.nombre} ${local.vendedorNombre}').contains(texto))
        local,
  ];

  @override
  Future<List<PersonaMarketplace>> buscarPersonas(String texto) async {
    if (personasFallan) throw Exception('sin la funcion en la base');
    return [
      for (final persona in _personas)
        if (_plano(persona.nombre).contains(texto)) persona,
    ];
  }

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
