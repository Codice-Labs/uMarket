// Lo que comparten las pruebas de las pantallas de Partners con servidor: un
// servidor de mentira (el repositorio) y un ControladorPartners armado sobre él.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/configuracion_aplicacion/configuracion_tema.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/fotos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/repositorio_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/controlador_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/insignias_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';

const yoId = '11111111-1111-4111-8111-111111111111';
const anaId = '22222222-2222-4222-8222-222222222222';
const luisId = '22222222-2222-4222-8222-333333333333';
const localId = '33333333-3333-4333-8333-333333333333';
const acuerdoAna = '44444444-4444-4444-8444-444444444444';
const acuerdoLuis = '44444444-4444-4444-8444-555555555555';
const conversacionAna = '55555555-5555-4555-8555-555555555555';
const jornadaAna = '66666666-6666-4666-8666-666666666666';

const localDePrueba = LocalContratante(localId, 'Café Altura');

/// Jueves 3/12/2026, media mañana en La Paz (14:00 UTC).
DateTime relojDePrueba() => DateTime.utc(2026, 12, 3, 14);
final hoyDePrueba = DateTime(2026, 12, 3);

/// Los siete días de 08:00 a 18:00, para que la hoja de invitación tenga de
/// dónde elegir cualquier día.
const todosLosDias = <int, List<Intervalo>>{
  1: [Intervalo(8, 18)],
  2: [Intervalo(8, 18)],
  3: [Intervalo(8, 18)],
  4: [Intervalo(8, 18)],
  5: [Intervalo(8, 18)],
  6: [Intervalo(8, 18)],
  7: [Intervalo(8, 18)],
};

PerfilPartner perfilDePrueba(
  String id, {
  String nombre = 'Ana Rojas',
  bool activo = true,
  FotoPartner foto = const FotoPartner.remota('x/carnet_1.jpg'),
  Map<int, List<Intervalo>> disponibilidad = todosLosDias,
  Valoraciones? valoraciones,
}) => PerfilPartner(
  id: id,
  nombre: nombre,
  carrera: 'Administración',
  foto: foto,
  presentacion: 'Me gusta vender.',
  experiencia: '',
  habilidades: const {Habilidad.ventas},
  disponibilidad: disponibilidad,
  pagoDiarioBs: 60,
  activo: activo,
  valoraciones: valoraciones,
);

Acuerdo acuerdoDePrueba({
  String id = acuerdoAna,
  String partnerId = anaId,
  String partnerNombre = 'Ana Rojas',
  EstadoAcuerdo estado = EstadoAcuerdo.aceptada,
  EstadoAcuerdo? visible,
  DateTime? inicio,
  DateTime? fin,
  Set<int> dias = const {4},
  Intervalo horario = const Intervalo(8, 12),
  String? jornadaHoyId,
  String? conversacionId = conversacionAna,
}) => Acuerdo(
  id: id,
  partnerId: partnerId,
  partnerNombre: partnerNombre,
  local: localDePrueba,
  inicio: inicio ?? DateTime(2026, 12, 3),
  fin: fin ?? DateTime(2026, 12, 3),
  dias: dias,
  horario: horario,
  pagoDiarioBs: 60,
  estado: estado,
  estadoVisible: visible ?? estado,
  conversacionId: conversacionId,
  jornadaHoyId: jornadaHoyId,
);

EstadoPartner estadoDePrueba({
  bool inscrito = true,
  PerfilPartner? perfil,
  List<Acuerdo> acuerdos = const [],
}) => EstadoPartner(
  inscrito: inscrito,
  hoy: hoyDePrueba,
  perfil: perfil ?? perfilDePrueba(yoId, nombre: 'Yo Mismo'),
  acuerdos: acuerdos,
);

JornadaPartners jornadaDePrueba({
  String id = jornadaAna,
  String acuerdoId = acuerdoAna,
  String partnerId = anaId,
  String partnerNombre = 'Ana Rojas',
  bool abierta = true,
  List<VentaJornada> ventas = const [],
  CierreJornada? cierre,
  bool? valorada,
  int entregadas = 10,
}) => JornadaPartners(
  id: id,
  acuerdoId: acuerdoId,
  fecha: hoyDePrueba,
  abierta: abierta,
  local: localDePrueba,
  partnerId: partnerId,
  partnerNombre: partnerNombre,
  horario: const Intervalo(8, 12),
  productos: [
    ProductoAsignado(
      id: 'jp1',
      productId: 'p1',
      nombre: 'Salteña',
      emoji: '🥟',
      precioBs: 9,
      entregadas: entregadas,
    ),
  ],
  ventas: ventas,
  totalQrBs: 0,
  totalEfectivoBs: 0,
  cierre: cierre ?? (abierta ? null : _cierreVacio),
  valorada: valorada,
);

const _cierreVacio = CierreJornada(
  efectivoEsperadoBs: 0,
  efectivoContadoBs: 0,
  qrBs: 0,
  devueltas: {'jp1': 10},
);

PostgrestException errorDelServidor(String mensaje) =>
    PostgrestException(message: mensaje, code: '22023');

/// El servidor de mentira: contesta lo que se le diga y anota las llamadas.
class RepoFalsoPantallas implements RepositorioPartners {
  @override
  String? miId = yoId;

  final llamadas = <String, int>{};
  final argumentos = <String, List<Object?>>{};

  /// Las claves con que llegó cada intento de venta, en orden.
  final clavesDeVenta = <String>[];

  int veces(String nombre) => llamadas[nombre] ?? 0;

  void _anota(String nombre, [List<Object?> args = const []]) {
    llamadas[nombre] = veces(nombre) + 1;
    argumentos[nombre] = args;
  }

  // Lo que contestan.
  Future<EstadoPartner> Function() alMiEstado = () async => estadoDePrueba();
  List<Acuerdo> acuerdosDelLocal = [];
  List<PerfilPartner> directorioDelLocal = [];
  List<ProductoEntregable> productos = const [];
  List<ConversacionPartners> conversaciones = const [];
  List<ResumenJornada> jornadasPasadas = const [];
  JornadaPartners Function() alJornada = () => jornadaDePrueba();
  Future<Acuerdo> Function(bool acepta)? alResponder;
  Future<String> Function(
    String jornadaProducto,
    int cantidad,
    MetodoPago metodo,
    String clave,
  )?
  alRegistrarVenta;
  Future<JornadaPartners> Function()? alCerrar;
  Future<String> Function()? alEntregar;
  Future<void> Function()? alValorar;
  Future<EstadoPartner> Function()? alBaja;
  Future<EstadoPartner> Function()? alReactivar;
  Future<EstadoPartner> Function()? alInscribirme;
  Future<Acuerdo> Function()? alRetirar;
  Future<String> Function()? alInvitar;
  final bandeja = StreamController<List<ConversacionPartners>>.broadcast();
  var acuerdoPorId = <String, Acuerdo>{};

  @override
  Future<EstadoPartner> miEstado() {
    _anota('miEstado');
    return alMiEstado();
  }

  @override
  Future<List<Acuerdo>> delLocal(String localId) async {
    _anota('delLocal', [localId]);
    return acuerdosDelLocal;
  }

  @override
  Future<List<PerfilPartner>> directorio(String localId) async {
    _anota('directorio', [localId]);
    return directorioDelLocal;
  }

  @override
  Future<Acuerdo> acuerdo(String acuerdoId) async {
    _anota('acuerdo', [acuerdoId]);
    return acuerdoPorId[acuerdoId] ?? acuerdoDePrueba(id: acuerdoId);
  }

  @override
  Future<String> invitar({
    required String localId,
    required String partnerId,
    required DateTime inicio,
    required DateTime? fin,
    required Set<int> dias,
    required Intervalo horario,
    required double pagoDiarioBs,
  }) {
    _anota('invitar', [inicio, fin, dias, horario, pagoDiarioBs]);
    return alInvitar != null ? alInvitar!() : Future.value(acuerdoAna);
  }

  @override
  Future<Acuerdo> responder(String acuerdoId, {required bool acepta}) {
    _anota('responder', [acuerdoId, acepta]);
    return alResponder!(acepta);
  }

  @override
  Future<Acuerdo> cancelar(String acuerdoId) async {
    _anota('cancelar', [acuerdoId]);
    return acuerdoDePrueba(id: acuerdoId, estado: EstadoAcuerdo.cancelada);
  }

  @override
  Future<Acuerdo> terminar(String acuerdoId) async {
    _anota('terminar', [acuerdoId]);
    return acuerdoDePrueba(id: acuerdoId, estado: EstadoAcuerdo.finalizada);
  }

  @override
  Future<Acuerdo> retirarInvitacion(String acuerdoId) {
    _anota('retirarInvitacion', [acuerdoId]);
    return alRetirar != null
        ? alRetirar!()
        : Future.value(
            acuerdoDePrueba(id: acuerdoId, estado: EstadoAcuerdo.cancelada),
          );
  }

  @override
  Future<Set<String>> localesConPartner(List<String> localIds) async {
    _anota('localesConPartner', [localIds]);
    return <String>{};
  }

  @override
  Future<EstadoPartner> inscribirme({
    required String fotoPath,
    required String presentacion,
    required String experiencia,
    required Set<Habilidad> habilidades,
    required String otras,
    required double pagoDiarioBs,
    required DisponibilidadSemanal disponibilidad,
  }) {
    _anota('inscribirme', [
      fotoPath,
      presentacion,
      experiencia,
      habilidades,
      otras,
      pagoDiarioBs,
    ]);
    return alInscribirme != null
        ? alInscribirme!()
        : Future.value(estadoDePrueba());
  }

  @override
  Future<EstadoPartner> darmeDeBaja() {
    _anota('darmeDeBaja');
    return alBaja!();
  }

  @override
  Future<EstadoPartner> reactivar() {
    _anota('reactivar');
    return alReactivar!();
  }

  @override
  Future<List<Acuerdo>> guardarDisponibilidad(DisponibilidadSemanal d) async {
    _anota('guardarDisponibilidad');
    return const [];
  }

  @override
  Future<List<ProductoEntregable>> productosParaEntregar(String localId) async {
    _anota('productosParaEntregar', [localId]);
    return productos;
  }

  @override
  Future<String> entregarProductos(String acuerdoId, List<ItemEntrega> items) {
    _anota('entregarProductos', [acuerdoId, items]);
    return alEntregar != null ? alEntregar!() : Future.value(jornadaAna);
  }

  @override
  Future<JornadaPartners> jornada(String jornadaId) async {
    _anota('jornada', [jornadaId]);
    return alJornada();
  }

  @override
  Future<String> registrarVenta({
    required String jornadaId,
    required String jornadaProductoId,
    required int cantidad,
    required MetodoPago metodo,
    required String clave,
  }) {
    _anota('registrarVenta', [jornadaProductoId, cantidad, metodo, clave]);
    clavesDeVenta.add(clave);
    return alRegistrarVenta!(jornadaProductoId, cantidad, metodo, clave);
  }

  @override
  Future<JornadaPartners> cerrarJornada(
    String jornadaId,
    double efectivoContadoBs,
  ) {
    _anota('cerrarJornada', [jornadaId, efectivoContadoBs]);
    return alCerrar!();
  }

  @override
  Future<void> valorarJornada(
    String jornadaId, {
    required int puntualidad,
    required int trato,
    required int ventas,
  }) {
    _anota('valorarJornada', [jornadaId, puntualidad, trato, ventas]);
    return alValorar != null ? alValorar!() : Future.value();
  }

  @override
  Future<List<ResumenJornada>> misJornadas({
    String? localId,
    int dias = 30,
  }) async {
    _anota('misJornadas', [localId, dias]);
    return jornadasPasadas;
  }

  @override
  Future<List<ConversacionPartners>> misConversaciones() async {
    _anota('misConversaciones');
    return conversaciones;
  }

  @override
  Stream<List<ConversacionPartners>> escucharConversaciones() {
    _anota('escucharConversaciones');
    return bandeja.stream;
  }

  @override
  Stream<List<MensajePartners>> escucharChat(String conversacionId) {
    _anota('escucharChat', [conversacionId]);
    return const Stream.empty();
  }

  @override
  Future<void> marcarLeidos(String conversacionId) async {
    _anota('marcarLeidos', [conversacionId]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// El cliente de Supabase con la red de mentira: nada se sube y las firmas de
/// fotos fallan (la pantalla dibuja una silueta, sin "Foto demo").
FotosPartners fotosDePrueba() => FotosPartners(
  cliente: SupabaseClient(
    'https://ejemplo.supabase.co',
    'clave-de-prueba',
    httpClient: MockClient(
      (p) async => http.Response.bytes(
        utf8.encode(jsonEncode({'error': 'no'})),
        500,
        headers: {'content-type': 'application/json'},
        request: p,
      ),
    ),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  ),
  idDeUsuario: () => yoId,
  reloj: relojDePrueba,
  reencodar: (b) async => b,
);

/// El controlador real sobre el servidor de mentira.
ControladorPartners controladorDePrueba(
  RepoFalsoPantallas repo, {
  Duration sondeo = const Duration(seconds: 15),
}) => ControladorPartners(
  repositorio: repo,
  fotos: fotosDePrueba(),
  reloj: relojDePrueba,
  insignias: InsigniasPartners(
    consultar: repo.localesConPartner,
    reloj: relojDePrueba,
  ),
  sondeoJornada: sondeo,
);

/// Un PNG de 1x1.
final pngDePrueba = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// La letra real: con la de las pruebas todo desborda y no se sabría qué
/// desborda de verdad en un teléfono chico.
Future<void> cargarNunito() async {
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
}

/// Monta una pantalla en un teléfono de [ancho] px, claro u oscuro. No espera
/// a que "se asiente": con servidor hay esqueletos animados; quien llama
/// avanza con `pump`.
Future<void> montar(
  WidgetTester tester,
  Widget pantalla, {
  bool oscuro = false,
  Size tamano = const Size(320, 900),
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
}

/// Deja correr las microtareas y unos cuadros (sin esperar animaciones
/// infinitas, como los esqueletos).
Future<void> avanzar(WidgetTester tester, [int cuadros = 6]) async {
  for (var i = 0; i < cuadros; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Monta un inicio con un botón que abre [pantalla]: así la pantalla puede
/// cerrarse (`Navigator.pop`) sin dejar el navegador vacío.
Future<void> montarEmpujada(
  WidgetTester tester,
  Widget Function(BuildContext context) pantalla, {
  bool oscuro = false,
  Size tamano = const Size(320, 900),
}) async {
  await montar(
    tester,
    Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => pantalla(context))),
            child: const Text('abrir-prueba'),
          ),
        ),
      ),
    ),
    oscuro: oscuro,
    tamano: tamano,
  );
  await tester.tap(find.text('abrir-prueba'));
  await tester.pump();
}

/// Quita la pantalla para que se cancelen sus temporizadores.
Future<void> desmontar(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
