import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/fotos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/repositorio_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/controlador_jornada_servidor.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/controlador_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/errores_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/insignias_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/problema_partners.dart';

const _yo = '11111111-1111-4111-8111-111111111111';
const _ana = '22222222-2222-4222-8222-222222222222';
const _local = '33333333-3333-4333-8333-333333333333';
const _otroLocal = '33333333-3333-4333-8333-444444444444';
const _acuerdoId = '44444444-4444-4444-8444-444444444444';
const _conv = '55555555-5555-4555-8555-555555555555';
const _jornadaId = '66666666-6666-4666-8666-666666666666';

final _localContratante = const LocalContratante(_local, 'Café Altura');

/// Hoy, para el reloj de las pruebas: jueves 3/12/2026 a media mañana en La
/// Paz (14:00 UTC).
DateTime _reloj() => DateTime.utc(2026, 12, 3, 14);

PerfilPartner _perfil(
  String id, {
  String nombre = 'Ana Rojas',
  bool activo = true,
  Map<int, List<Intervalo>>? disponibilidad,
  List<(DateTime, List<Intervalo>)>? libres,
  int? horas,
  FotoPartner foto = const FotoPartner.remota('x/carnet_1.jpg'),
}) => PerfilPartner(
  id: id,
  nombre: nombre,
  carrera: '',
  foto: foto,
  presentacion: 'Hola',
  experiencia: '',
  habilidades: const {Habilidad.ventas},
  disponibilidad:
      disponibilidad ??
      {
        1: const [Intervalo(8, 12)],
        4: const [Intervalo(8, 12)],
      },
  pagoDiarioBs: 60,
  activo: activo,
  libres: libres,
  horasLibresSemana: horas,
);

Acuerdo _acuerdo({
  String id = _acuerdoId,
  String partnerId = _ana,
  EstadoAcuerdo estado = EstadoAcuerdo.invitada,
  EstadoAcuerdo? visible,
  String localId = _local,
  DateTime? inicio,
  DateTime? fin,
  Set<int> dias = const {4},
  Intervalo horario = const Intervalo(8, 12),
  String? jornadaHoyId,
  String? conversacionId = _conv,
}) => Acuerdo(
  id: id,
  partnerId: partnerId,
  partnerNombre: 'Ana Rojas',
  local: LocalContratante(localId, 'Café Altura'),
  inicio: inicio ?? DateTime(2026, 12, 3),
  fin: fin,
  dias: dias,
  horario: horario,
  pagoDiarioBs: 60,
  estado: estado,
  estadoVisible: visible ?? estado,
  conversacionId: conversacionId,
  jornadaHoyId: jornadaHoyId,
);

EstadoPartner _estado({
  bool inscrito = true,
  PerfilPartner? perfil,
  List<Acuerdo> acuerdos = const [],
  JornadaHoyRef? jornadaHoy,
}) => EstadoPartner(
  inscrito: inscrito,
  hoy: DateTime(2026, 12, 3),
  perfil: perfil,
  acuerdos: acuerdos,
  jornadaHoy: jornadaHoy,
);

JornadaPartners _jornada({
  bool abierta = true,
  List<VentaJornada> ventas = const [],
  int entregadas = 10,
  bool? valorada,
}) => JornadaPartners(
  id: _jornadaId,
  acuerdoId: _acuerdoId,
  fecha: DateTime(2026, 12, 3),
  abierta: abierta,
  local: _localContratante,
  partnerId: _ana,
  partnerNombre: 'Ana Rojas',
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
  cierre: abierta
      ? null
      : const CierreJornada(
          efectivoEsperadoBs: 0,
          efectivoContadoBs: 0,
          qrBs: 0,
          devueltas: {'jp1': 10},
        ),
  valorada: valorada,
);

PostgrestException _pg(String mensaje) =>
    PostgrestException(message: mensaje, code: '22023');

/// El servidor de mentira: cuenta las llamadas y contesta lo que se le diga.
class _RepoFalso implements RepositorioPartners {
  @override
  String? miId = _yo;

  final llamadas = <String, int>{};
  final argumentos = <String, List<Object?>>{};

  // Lo que contestan.
  EstadoPartner Function() alMiEstado = () => _estado(perfil: _perfil(_yo));
  List<Acuerdo> Function() alDelLocal = () => [];
  List<PerfilPartner> Function() alDirectorio = () => [];
  Future<String> Function()? alInvitar;
  Future<Acuerdo> Function(bool acepta)? alResponder;
  Future<Set<String>> Function(List<String> ids)? alLocalesConPartner;
  Future<String> Function(
    String jornadaProducto,
    int cantidad,
    MetodoPago metodo,
    String clave,
  )?
  alRegistrarVenta;
  JornadaPartners Function() alJornada = () => _jornada();
  Future<EstadoPartner> Function()? alInscribirme;
  Future<String> Function()? alContactar;
  Future<EstadoPartner> Function()? alBaja;
  Future<EstadoPartner> Function()? alReactivar;
  Future<List<Acuerdo>> Function()? alGuardarDisp;
  Object? falloMiEstado;
  var acuerdoPorId = <String, Acuerdo>{};
  final chat = StreamController<List<MensajePartners>>.broadcast();

  int veces(String nombre) => llamadas[nombre] ?? 0;

  void _anota(String nombre, [List<Object?> args = const []]) {
    llamadas[nombre] = veces(nombre) + 1;
    argumentos[nombre] = args;
  }

  @override
  Future<EstadoPartner> miEstado() async {
    _anota('miEstado');
    if (falloMiEstado case final f?) throw f;
    return alMiEstado();
  }

  @override
  Future<List<Acuerdo>> delLocal(String localId) async {
    _anota('delLocal', [localId]);
    return alDelLocal();
  }

  @override
  Future<List<PerfilPartner>> directorio(String localId) async {
    _anota('directorio', [localId]);
    return alDirectorio();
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
  }) async {
    _anota('invitar');
    return alInvitar != null ? alInvitar!() : _acuerdoId;
  }

  @override
  Future<Acuerdo> acuerdo(String acuerdoId) async {
    _anota('acuerdo', [acuerdoId]);
    return acuerdoPorId[acuerdoId] ?? _acuerdo(id: acuerdoId);
  }

  @override
  Future<Acuerdo> responder(String acuerdoId, {required bool acepta}) {
    _anota('responder', [acuerdoId, acepta]);
    return alResponder!(acepta);
  }

  @override
  Future<Set<String>> localesConPartner(List<String> localIds) {
    _anota('localesConPartner', [localIds]);
    return alLocalesConPartner != null
        ? alLocalesConPartner!(localIds)
        : Future.value(<String>{});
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
    return alRegistrarVenta!(jornadaProductoId, cantidad, metodo, clave);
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
    _anota('inscribirme', [fotoPath]);
    return alInscribirme!();
  }

  @override
  Future<String> contactar(String localId, String partnerId) {
    _anota('contactar', [localId, partnerId]);
    return alContactar != null ? alContactar!() : Future.value(_conv);
  }

  @override
  Stream<List<MensajePartners>> escucharChat(String conversacionId) {
    _anota('escucharChat', [conversacionId]);
    return chat.stream;
  }

  @override
  Future<MensajePartners> enviarMensaje(String conversacionId, String texto) {
    _anota('enviarMensaje', [conversacionId, texto]);
    return Future.value(
      MensajePartners(
        id: 'm',
        autorId: _yo,
        autorNombre: 'Yo',
        cuerpo: texto,
        creadoEn: DateTime(2026),
        mio: true,
      ),
    );
  }

  @override
  Future<void> marcarLeidos(String conversacionId) async {
    _anota('marcarLeidos', [conversacionId]);
  }

  @override
  Future<List<ConversacionPartners>> misConversaciones() async {
    _anota('misConversaciones');
    return const [];
  }

  @override
  Future<Acuerdo> cancelar(String acuerdoId) async {
    _anota('cancelar', [acuerdoId]);
    return _acuerdo(id: acuerdoId, estado: EstadoAcuerdo.cancelada);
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
  Future<List<Acuerdo>> guardarDisponibilidad(DisponibilidadSemanal d) {
    _anota('guardarDisponibilidad');
    return alGuardarDisp!();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// El cliente de Supabase con la red de mentira, para las fotos.
class _Almacen {
  final pedidos = <({String metodo, String ruta, String cuerpo})>[];

  FotosPartners fotos({Future<Uint8List> Function(Uint8List)? reencodar}) =>
      FotosPartners(
        cliente: SupabaseClient(
          'https://ejemplo.supabase.co',
          'clave-de-prueba',
          httpClient: MockClient((p) async {
            pedidos.add((
              metodo: p.method,
              ruta: p.url.path,
              cuerpo: utf8.decode(p.bodyBytes, allowMalformed: true),
            ));
            return http.Response.bytes(
              utf8.encode(jsonEncode(p.method == 'DELETE' ? [] : {'Key': 'x'})),
              200,
              headers: {'content-type': 'application/json'},
              request: p,
            );
          }),
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
        idDeUsuario: () => _yo,
        reloj: _reloj,
        reencodar: reencodar ?? (b) async => b,
      );

  Iterable<String> get subidas => [
    for (final p in pedidos)
      if (p.metodo == 'POST') p.ruta,
  ];

  Iterable<String> get borrados => [
    for (final p in pedidos)
      if (p.metodo == 'DELETE') p.cuerpo,
  ];
}

ControladorPartners _controlador(
  _RepoFalso repo, {
  FotosPartners? fotos,
  InsigniasPartners? insignias,
  Duration sondeo = const Duration(seconds: 15),
}) => ControladorPartners(
  repositorio: repo,
  fotos: fotos ?? _Almacen().fotos(),
  reloj: _reloj,
  insignias: insignias,
  sondeoJornada: sondeo,
);

/// Deja correr lo que esté esperando en la cola de microtareas y eventos.
Future<void> _asentar() => Future<void>.delayed(Duration.zero);

void main() {
  group('carga', () {
    test('cargarEstudiante guarda perfil, acuerdos y avisa', () async {
      final repo = _RepoFalso()
        ..alMiEstado = (() => _estado(
          perfil: _perfil(_yo, nombre: 'Yo'),
          acuerdos: [_acuerdo(partnerId: _yo)],
        ));
      final c = _controlador(repo);
      var avisos = 0;
      c.addListener(() => avisos++);

      expect(c.cargando, isFalse);
      final futuro = c.cargarEstudiante();
      expect(c.cargando, isTrue, reason: 'sin datos todavía: se ve la carga');
      await futuro;

      expect(c.cargando, isFalse);
      expect(c.falloCarga, isNull);
      expect(c.estoyInscrito, isTrue);
      expect(c.miPerfil?.nombre, 'Yo');
      expect(c.perfil(_yo)?.nombre, 'Yo');
      expect(c.delPartner(_yo), hasLength(1));
      expect(c.esSimulado, isFalse);
      expect(c.miId, _yo);
      expect(avisos, greaterThan(0));
      c.dispose();
    });

    test('cargarLocal trae los acuerdos y el directorio a la vez', () async {
      final repo = _RepoFalso()
        ..alDelLocal = (() => [_acuerdo()])
        ..alDirectorio = (() => [_perfil(_ana)]);
      final c = _controlador(repo);
      await c.cargarLocal(_localContratante);

      expect(c.delLocal(_local), hasLength(1));
      expect(c.delLocal(_otroLocal), isEmpty);
      expect(c.directorio.single.id, _ana);
      expect(c.perfil(_ana)?.nombre, 'Ana Rojas');
      expect(c.acuerdo(_acuerdoId), isNotNull);
      expect(repo.veces('delLocal'), 1);
      expect(repo.veces('directorio'), 1);
      c.dispose();
    });

    test('un fallo queda en falloCarga y recargar lo arregla', () async {
      final repo = _RepoFalso()
        ..falloMiEstado = const SocketException('sin red');
      final c = _controlador(repo);
      await c.cargarEstudiante();

      expect(c.cargando, isFalse);
      expect(c.falloCarga, isA<FalloPartners>());
      expect(c.falloCarga!.problema, ProblemaAcuerdo.sinConexion);
      expect(c.miPerfil, isNull);

      repo.falloMiEstado = null;
      await c.recargar();
      expect(c.falloCarga, isNull);
      expect(c.miPerfil, isNotNull);
      expect(repo.veces('miEstado'), 2);
      c.dispose();
    });

    test('dos cargas a la vez son una sola llamada', () async {
      final repo = _RepoFalso();
      final c = _controlador(repo);
      await Future.wait([c.cargarEstudiante(), c.cargarEstudiante()]);
      expect(repo.veces('miEstado'), 1);
      c.dispose();
    });

    test('limpiar vacía el caché y descarta lo que estaba en camino', () async {
      final repo = _RepoFalso()
        ..alDelLocal = (() => [_acuerdo()])
        ..alDirectorio = (() => [_perfil(_ana)]);
      final c = _controlador(repo);
      await c.cargarEstudiante();
      await c.cargarLocal(_localContratante);
      expect(c.miPerfil, isNotNull);
      expect(c.directorio, isNotEmpty);

      c.limpiar();
      expect(c.miPerfil, isNull);
      expect(c.estoyInscrito, isFalse);
      expect(c.directorio, isEmpty);
      expect(c.delLocal(_local), isEmpty);
      expect(c.acuerdo(_acuerdoId), isNull);
      expect(c.perfil(_ana), isNull);
      expect(c.cargando, isFalse);

      // Una carga de la cuenta anterior que llega después no se guarda.
      final lenta = Completer<EstadoPartner>();
      final repo2 = _RepoFalso();
      final c2 = _controlador(repo2);
      repo2.alMiEstado = () => throw StateError('no se usa');
      final c3 = ControladorPartners(
        repositorio: _RepoLento(lenta.future),
        fotos: _Almacen().fotos(),
        reloj: _reloj,
      );
      final carga = c3.cargarEstudiante();
      c3.limpiar();
      lenta.complete(_estado(perfil: _perfil(_yo)));
      await carga;
      expect(c3.miPerfil, isNull);
      c.dispose();
      c2.dispose();
      c3.dispose();
    });
  });

  group('invitar y responder', () {
    test('dos invitar simultáneos hacen una sola llamada', () async {
      final repo = _RepoFalso();
      final llegada = Completer<String>();
      repo.alInvitar = () => llegada.future;
      final c = _controlador(repo);

      Future<ProblemaAcuerdo?> invitar() async => c.invitar(
        local: _localContratante,
        partnerId: _ana,
        inicio: DateTime(2026, 12, 3),
        fin: null,
        dias: const {4},
        horario: const Intervalo(8, 12),
        pagoDiarioBs: 60,
      );
      final a = invitar();
      final b = invitar();
      await _asentar();
      expect(repo.veces('invitar'), 1);

      llegada.complete(_acuerdoId);
      expect(await a, isNull);
      expect(await b, isNull);
      expect(repo.veces('invitar'), 1);
      // Se pidió el acuerdo completo (invitar solo devuelve el id).
      expect(repo.veces('acuerdo'), 1);

      // Terminada la primera, otra invitación igual ya es otra llamada.
      await invitar();
      expect(repo.veces('invitar'), 2);
      c.dispose();
    });

    test('la invitación nueva queda en la lista del local', () async {
      final repo = _RepoFalso()
        ..alDelLocal = (() => [])
        ..acuerdoPorId = {_acuerdoId: _acuerdo()};
      final c = _controlador(repo);
      await c.cargarLocal(_localContratante);
      expect(c.delLocal(_local), isEmpty);

      await c.invitar(
        local: _localContratante,
        partnerId: _ana,
        inicio: DateTime(2026, 12, 3),
        fin: null,
        dias: const {4},
        horario: const Intervalo(8, 12),
        pagoDiarioBs: 60,
      );
      expect(c.delLocal(_local).single.id, _acuerdoId);
      c.dispose();
    });

    test('CHOCA se devuelve como choca y el acuerdo sigue invitado', () async {
      final repo = _RepoFalso()
        ..alMiEstado = (() => _estado(
          perfil: _perfil(_yo),
          acuerdos: [_acuerdo(partnerId: _yo)],
        ))
        ..alResponder = ((_) => Future.error(_pg('CHOCA')));
      final c = _controlador(repo);
      await c.cargarEstudiante();

      final problema = await c.responder(_acuerdoId, acepta: true);
      expect(problema, ProblemaAcuerdo.choca);
      expect(c.acuerdo(_acuerdoId)!.estado, EstadoAcuerdo.invitada);
      expect(c.estadoVisible(c.acuerdo(_acuerdoId)!), EstadoAcuerdo.invitada);
      c.dispose();
    });

    test(
      'aceptar guarda lo que devolvió el servidor y apaga la caché de insignias',
      () async {
        var aceptado = false;
        final repo = _RepoFalso()
          ..alMiEstado = (() => _estado(
            perfil: _perfil(_yo),
            acuerdos: [
              _acuerdo(
                partnerId: _yo,
                estado: aceptado
                    ? EstadoAcuerdo.aceptada
                    : EstadoAcuerdo.invitada,
              ),
            ],
          ))
          ..alResponder = ((acepta) async {
            aceptado = true;
            return _acuerdo(partnerId: _yo, estado: EstadoAcuerdo.aceptada);
          })
          ..alLocalesConPartner = ((ids) async => {_local});
        final c = _controlador(repo);
        await c.cargarEstudiante();
        c.tienePartner(_local);
        await _asentar();
        expect(repo.veces('localesConPartner'), 1);
        expect(c.tienePartner(_local), isTrue);

        expect(await c.responder(_acuerdoId, acepta: true), isNull);
        expect(c.acuerdo(_acuerdoId)!.estado, EstadoAcuerdo.aceptada);
        // Cambió algo del local: la insignia se vuelve a preguntar.
        c.tienePartner(_local);
        await _asentar();
        expect(repo.veces('localesConPartner'), 2);
        c.dispose();
      },
    );

    test('un estado que ya cambió recarga y avisa', () async {
      final repo = _RepoFalso()
        ..alMiEstado = (() => _estado(
          perfil: _perfil(_yo),
          acuerdos: [_acuerdo(partnerId: _yo)],
        ))
        ..alResponder = ((_) => Future.error(_pg('ESTADO_INVALIDO')));
      final c = _controlador(repo);
      await c.cargarEstudiante();
      expect(repo.veces('miEstado'), 1);

      expect(
        await c.responder(_acuerdoId, acepta: true),
        ProblemaAcuerdo.estadoInvalido,
      );
      expect(repo.veces('miEstado'), 2);
      c.dispose();
    });

    test('sin red se lanza FalloPartners, no se devuelve', () async {
      final repo = _RepoFalso()
        ..alResponder = ((_) => Future.error(const SocketException('x')));
      final c = _controlador(repo);
      await expectLater(
        Future.sync(() => c.responder(_acuerdoId, acepta: true)),
        throwsA(
          isA<FalloPartners>().having(
            (e) => e.problema,
            'problema',
            ProblemaAcuerdo.sinConexion,
          ),
        ),
      );
      c.dispose();
    });
  });

  group('lo que se ve', () {
    test('revisar usa lo declarado y lo libre de la semana', () async {
      final libres = [
        // jueves 3/12: la mañana está ocupada de 10 a 12.
        (DateTime(2026, 12, 3), const [Intervalo(8, 10)]),
        (DateTime(2026, 12, 4), <Intervalo>[]),
      ];
      final repo = _RepoFalso()
        ..alDirectorio = (() => [
          _perfil(
            _ana,
            disponibilidad: {
              4: const [Intervalo(8, 12)],
            },
            libres: libres,
            horas: 2,
          ),
        ]);
      final c = _controlador(repo);
      await c.cargarLocal(_localContratante);

      ProblemaAcuerdo? revisar(Intervalo h, {Set<int> dias = const {4}}) =>
          c.revisar(
            _acuerdo(
              dias: dias,
              horario: h,
              inicio: DateTime(2026, 12, 3),
              fin: DateTime(2026, 12, 3),
            ),
          );
      expect(revisar(const Intervalo(8, 10)), isNull);
      expect(revisar(const Intervalo(9, 11)), ProblemaAcuerdo.choca);
      expect(revisar(const Intervalo(7, 9)), ProblemaAcuerdo.fueraDeHorario);
      expect(
        revisar(const Intervalo(8, 10), dias: {2}),
        ProblemaAcuerdo.diasFueraDeRango,
      );
      expect(c.horasLibresSemana(_ana), 2);
      expect(c.libresEn(_ana, DateTime(2026, 12, 3, 18)), const [
        Intervalo(8, 10),
      ]);
      expect(c.proximaSemana(_ana), libres);
      c.dispose();
    });

    test(
      'el estado visible manda: una invitación vencida no está vigente',
      () async {
        final c = _controlador(_RepoFalso());
        final vencida = _acuerdo(
          estado: EstadoAcuerdo.invitada,
          visible: EstadoAcuerdo.cancelada,
        );
        expect(c.estadoVisible(vencida), EstadoAcuerdo.cancelada);
        final terminada = _acuerdo(
          estado: EstadoAcuerdo.aceptada,
          visible: null,
          fin: DateTime(2026, 11, 1),
        );
        // Sin estado visible del servidor, se deduce de la fecha de fin.
        final sinVisible = Acuerdo(
          id: 'x',
          partnerId: _ana,
          partnerNombre: 'A',
          local: _localContratante,
          inicio: DateTime(2026, 10, 1),
          fin: DateTime(2026, 11, 1),
          dias: const {1},
          horario: const Intervalo(8, 9),
          pagoDiarioBs: 1,
          estado: EstadoAcuerdo.aceptada,
        );
        expect(c.estadoVisible(sinVisible), EstadoAcuerdo.finalizada);
        expect(terminada.estado, EstadoAcuerdo.aceptada);
        c.dispose();
      },
    );

    test('jornadaDeHoy: los aceptados que caen hoy, por hora', () async {
      final repo = _RepoFalso()
        ..alDelLocal = (() => [
          _acuerdo(
            id: 'tarde',
            estado: EstadoAcuerdo.aceptada,
            horario: const Intervalo(14, 18),
          ),
          _acuerdo(id: 'manana', estado: EstadoAcuerdo.aceptada),
          _acuerdo(
            id: 'otro-dia',
            estado: EstadoAcuerdo.aceptada,
            dias: const {2},
          ),
          _acuerdo(id: 'invitada'),
        ]);
      final c = _controlador(repo);
      await c.cargarLocal(_localContratante);
      expect(c.jornadaDeHoy(localId: _local)!.id, 'manana');
      expect(
        [for (final a in c.jornadasDeHoy(localId: _local)) a.id],
        ['manana', 'tarde'],
      );
      expect(c.jornadaDeHoy(localId: _otroLocal), isNull);
      c.dispose();
    });
  });

  group('insignias', () {
    test('tres preguntas en el mismo cuadro son una sola llamada', () async {
      final repo = _RepoFalso()
        ..alLocalesConPartner = ((ids) async => {_local});
      final c = _controlador(repo);
      var avisos = 0;
      c.addListener(() => avisos++);

      expect(c.tienePartner(_local), isFalse);
      expect(c.tienePartner(_otroLocal), isFalse);
      expect(c.tienePartner(_local), isFalse);
      await _asentar();

      expect(repo.veces('localesConPartner'), 1);
      expect((repo.argumentos['localesConPartner']!.single as List).toSet(), {
        _local,
        _otroLocal,
      });
      expect(c.tienePartner(_local), isTrue);
      expect(c.tienePartner(_otroLocal), isFalse);
      expect(avisos, 1, reason: 'cuando llega la respuesta se redibuja');
      // Lo sabido no se vuelve a preguntar.
      await _asentar();
      expect(repo.veces('localesConPartner'), 1);
      c.dispose();
    });

    test(
      'el dato vence a los 10 minutos y entonces se pregunta de nuevo',
      () async {
        var ahora = DateTime(2026, 12, 3, 10);
        var llamadas = 0;
        final ins = InsigniasPartners(
          consultar: (ids) async {
            llamadas++;
            return {_local};
          },
          reloj: () => ahora,
        );
        ins.tiene(_local);
        await _asentar();
        expect(llamadas, 1);
        ahora = ahora.add(const Duration(minutes: 9));
        expect(ins.tiene(_local), isTrue);
        await _asentar();
        expect(llamadas, 1);
        ahora = ahora.add(const Duration(minutes: 2));
        // Vencido: sigue diciendo lo que sabía mientras pregunta.
        expect(ins.tiene(_local), isTrue);
        await _asentar();
        expect(llamadas, 2);
        ins.dispose();
      },
    );

    test('un fallo no se repite a cada cuadro', () async {
      var ahora = DateTime(2026, 12, 3, 10);
      var llamadas = 0;
      final ins = InsigniasPartners(
        consultar: (ids) async {
          llamadas++;
          throw const SocketException('x');
        },
        reloj: () => ahora,
      );
      for (var i = 0; i < 5; i++) {
        ins.tiene(_local);
        await _asentar();
      }
      expect(llamadas, 1);
      ahora = ahora.add(const Duration(seconds: 31));
      ins.tiene(_local);
      await _asentar();
      expect(llamadas, 2);
      ins.dispose();
    });

    test('más de 500 locales se parten en consultas de 500', () async {
      final tamanos = <int>[];
      final ins = InsigniasPartners(
        consultar: (ids) async {
          tamanos.add(ids.length);
          return {};
        },
      );
      for (var i = 0; i < 1200; i++) {
        ins.tiene('local-$i');
      }
      await _asentar();
      expect(tamanos, [500, 500, 200]);
      ins.dispose();
    });
  });

  group('jornada del servidor', () {
    ControladorJornadaServidor crear(
      _RepoFalso repo, {
      String? id = _jornadaId,
    }) => ControladorJornadaServidor(
      repositorio: repo,
      acuerdoId: _acuerdoId,
      jornadaId: id,
      reloj: _reloj,
    );

    test(
      'carga y muestra lo del servidor como una jornada de siempre',
      () async {
        final repo = _RepoFalso()
          ..alJornada = (() => _jornada(
            ventas: [
              VentaJornada(
                productoId: 'jp1',
                cantidad: 3,
                totalBs: 27,
                metodo: MetodoPago.qr,
                hora: DateTime(2026, 12, 3, 9),
              ),
              VentaJornada(
                productoId: null,
                productoNombre: 'Brownie',
                cantidad: 1,
                totalBs: 8,
                metodo: MetodoPago.efectivo,
                hora: DateTime(2026, 12, 3, 10),
              ),
            ],
          ));
        final j = crear(repo);
        expect(j.productos, isEmpty);
        await j.cargar();

        expect(j.productos.single.nombre, 'Salteña');
        expect(j.vendidas('jp1'), 3);
        expect(j.quedan(j.productos.single), 7);
        expect(j.total(), 35);
        expect(j.total(MetodoPago.qr), 27);
        expect(j.cerrada, isFalse);
        expect(j.existe, isTrue);
        expect(j.fallo, isNull);
        j.dispose();
      },
    );

    test(
      'sin jornada todavía: no hay nada que leer hasta que el local entregue',
      () async {
        final repo = _RepoFalso();
        final j = crear(repo, id: null);
        await j.cargar();
        expect(j.existe, isFalse);
        expect(repo.veces('jornada'), 0);
        j.dispose();
      },
    );

    test('encuentra la jornada cuando el local la abre', () async {
      final repo = _RepoFalso();
      var abierta = false;
      final j = ControladorJornadaServidor(
        repositorio: repo,
        acuerdoId: _acuerdoId,
        buscarJornadaId: () async => abierta ? _jornadaId : null,
      );
      await j.cargar();
      expect(j.existe, isFalse);
      abierta = true;
      await j.cargar();
      expect(j.existe, isTrue);
      expect(j.productos, isNotEmpty);
      j.dispose();
    });

    test('el reintento de una venta usa la misma clave', () async {
      final claves = <String>[];
      var intento = 0;
      final repo = _RepoFalso()
        ..alRegistrarVenta = (jp, cantidad, metodo, clave) async {
          claves.add(clave);
          intento++;
          if (intento == 1) throw const SocketException('se cortó');
          return 'venta-1';
        };
      final j = crear(repo);
      await j.cargar();
      final producto = j.productos.single;

      // La red se cortó: no se sabe si llegó.
      await expectLater(
        j.vender(producto, 2, MetodoPago.qr),
        throwsA(isA<FalloPartners>()),
      );
      // El reintento manda la MISMA clave: el servidor no duplica.
      expect(await j.vender(producto, 2, MetodoPago.qr), isNull);
      expect(claves, hasLength(2));
      expect(claves[0], claves[1]);
      expect(
        claves[0],
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );

      // Otra venta, otra clave.
      expect(await j.vender(producto, 2, MetodoPago.qr), isNull);
      expect(claves[2], isNot(claves[0]));
      j.dispose();
    });

    test('una venta que el servidor rechazó no reutiliza la clave', () async {
      final claves = <String>[];
      var intento = 0;
      final repo = _RepoFalso()
        ..alRegistrarVenta = (jp, cantidad, metodo, clave) async {
          claves.add(clave);
          intento++;
          if (intento == 1) throw _pg('SIN_UNIDADES');
          return 'venta-1';
        };
      final j = crear(repo);
      await j.cargar();
      final producto = j.productos.single;
      expect(
        await j.vender(producto, 2, MetodoPago.efectivo),
        ProblemaAcuerdo.sinUnidades,
      );
      expect(await j.vender(producto, 2, MetodoPago.efectivo), isNull);
      expect(claves[1], isNot(claves[0]));
      // Lo que dijo "esto ya cambió" recargó la jornada.
      expect(repo.veces('jornada'), greaterThan(1));
      j.dispose();
    });

    test('el doble toque es una sola llamada', () async {
      final espera = Completer<String>();
      final repo = _RepoFalso()
        ..alRegistrarVenta = ((jp, cantidad, metodo, clave) => espera.future);
      final j = crear(repo);
      await j.cargar();
      final producto = j.productos.single;

      final a = j.vender(producto, 1, MetodoPago.qr);
      final b = j.vender(producto, 1, MetodoPago.qr);
      await _asentar();
      expect(repo.veces('registrarVenta'), 1);
      espera.complete('v');
      expect(await a, isNull);
      expect(await b, isNull);
      expect(repo.veces('registrarVenta'), 1);
      j.dispose();
    });

    test('SIN_PERMISO al vender es la ventana de la jornada', () async {
      final repo = _RepoFalso()
        ..alRegistrarVenta = ((jp, c, m, k) =>
            Future.error(_pg('SIN_PERMISO')));
      final j = crear(repo);
      await j.cargar();
      expect(
        await j.vender(j.productos.single, 1, MetodoPago.qr),
        ProblemaAcuerdo.ventaFueraDeHora,
      );
      j.dispose();
    });

    test('con la jornada cerrada no se vende, y el sondeo ya no lee', () async {
      final repo = _RepoFalso()..alJornada = (() => _jornada(abierta: false));
      final j = crear(repo);
      await j.cargar();
      expect(j.cerrada, isTrue);
      expect(
        await j.vender(j.productos.single, 1, MetodoPago.qr),
        ProblemaAcuerdo.jornadaCerrada,
      );
      expect(repo.veces('registrarVenta'), 0);
      j.dispose();
    });

    test(
      'registrarVenta y cerrar sincrónicos no existen con servidor',
      () async {
        final j = crear(_RepoFalso());
        expect(
          () => j.registrarVenta(
            const ProductoAsignado(
              id: 'a',
              nombre: 'a',
              emoji: '',
              precioBs: 1,
              entregadas: 1,
            ),
            1,
            MetodoPago.qr,
          ),
          throwsUnsupportedError,
        );
        expect(() => j.cerrar(0), throwsUnsupportedError);
        j.dispose();
      },
    );

    testWidgets(
      'el sondeo lee solo mientras la pantalla está abierta y no deja timers',
      (tester) async {
        final repo = _RepoFalso();
        final j = ControladorJornadaServidor(
          repositorio: repo,
          acuerdoId: _acuerdoId,
          jornadaId: _jornadaId,
          sondeo: const Duration(seconds: 15),
        );
        // Sin pantalla abierta no corre nada.
        await tester.pump(const Duration(seconds: 60));
        expect(repo.veces('jornada'), 0);

        j.iniciarSondeo();
        await tester.pump(const Duration(seconds: 15));
        await tester.pump(const Duration(seconds: 15));
        expect(repo.veces('jornada'), 2);

        // Dos pantallas: hasta que se cierran las dos sigue.
        j.iniciarSondeo();
        j.detenerSondeo();
        await tester.pump(const Duration(seconds: 15));
        expect(repo.veces('jornada'), 3);
        j.detenerSondeo();
        await tester.pump(const Duration(seconds: 60));
        expect(repo.veces('jornada'), 3);

        // Y al desechar, ninguno queda pendiente (el marco lo comprueba).
        j.iniciarSondeo();
        j.dispose();
      },
    );

    testWidgets('desechar el controlador cancela los sondeos de sus jornadas', (
      tester,
    ) async {
      final repo = _RepoFalso();
      final c = _controlador(repo, sondeo: const Duration(seconds: 15));
      final j = c.jornadaServidor(_acuerdo(jornadaHoyId: _jornadaId));
      j.iniciarSondeo();
      await tester.pump(const Duration(seconds: 15));
      expect(repo.veces('jornada'), 1);
      c.dispose();
      await tester.pump(const Duration(seconds: 60));
      expect(repo.veces('jornada'), 1);
    });
  });

  group('inscribir y la foto', () {
    final nueva = Uint8List.fromList([1, 2, 3]);

    PerfilPartner formulario({FotoPartner? foto}) =>
        _perfil(_yo, foto: foto ?? FotoPartner.real(nueva));

    test('foto nueva: se sube, se inscribe y se borra la anterior', () async {
      final almacen = _Almacen();
      final repo = _RepoFalso()
        ..alMiEstado = (() => _estado(
          perfil: _perfil(
            _yo,
            foto: const FotoPartner.remota('$_yo/carnet_vieja.jpg'),
          ),
        ))
        ..alInscribirme = (() async => _estado(
          perfil: _perfil(
            _yo,
            foto: const FotoPartner.remota('$_yo/carnet_1796306400000.jpg'),
          ),
        ));
      final c = _controlador(repo, fotos: almacen.fotos());
      await c.cargarEstudiante();

      expect(await c.inscribir(formulario()), isNull);
      expect(almacen.subidas, hasLength(1));
      expect(almacen.subidas.single, contains('/partners/$_yo/carnet_'));
      expect(
        repo.argumentos['inscribirme']!.single,
        startsWith('$_yo/carnet_'),
      );
      await _asentar();
      expect(almacen.borrados.single, contains('$_yo/carnet_vieja.jpg'));
      expect(c.miPerfil!.foto.ruta, contains('carnet_1796306400000'));
      c.dispose();
    });

    test(
      'si la inscripción falla se borra lo subido y no la anterior',
      () async {
        final almacen = _Almacen();
        final repo = _RepoFalso()
          ..alMiEstado = (() => _estado(
            perfil: _perfil(
              _yo,
              foto: const FotoPartner.remota('$_yo/carnet_vieja.jpg'),
            ),
          ))
          ..alInscribirme = (() => Future.error(_pg('PRESENTACION_INVALIDA')));
        final c = _controlador(repo, fotos: almacen.fotos());
        await c.cargarEstudiante();

        expect(
          await c.inscribir(formulario()),
          ProblemaAcuerdo.presentacionInvalida,
        );
        final subida = almacen.subidas.single.split('/partners/').last;
        expect(almacen.borrados.single, contains(subida));
        expect(almacen.borrados.single, isNot(contains('vieja')));
        c.dispose();
      },
    );

    test('con la foto que ya tenía no sube ni borra nada', () async {
      final almacen = _Almacen();
      final repo = _RepoFalso()
        ..alMiEstado = (() => _estado(
          perfil: _perfil(
            _yo,
            foto: const FotoPartner.remota('$_yo/carnet_vieja.jpg'),
          ),
        ))
        ..alInscribirme = (() async => _estado(
          perfil: _perfil(
            _yo,
            foto: const FotoPartner.remota('$_yo/carnet_vieja.jpg'),
          ),
        ));
      final c = _controlador(repo, fotos: almacen.fotos());
      await c.cargarEstudiante();

      expect(
        await c.inscribir(
          formulario(foto: const FotoPartner.remota('$_yo/carnet_vieja.jpg')),
        ),
        isNull,
      );
      expect(almacen.pedidos, isEmpty);
      expect(repo.argumentos['inscribirme']!.single, '$_yo/carnet_vieja.jpg');
      c.dispose();
    });

    test('una foto de ejemplo no se puede enviar', () async {
      final almacen = _Almacen();
      final c = _controlador(_RepoFalso(), fotos: almacen.fotos());
      expect(
        await c.inscribir(
          formulario(foto: const FotoPartner.demo(Color(0xFF000000))),
        ),
        ProblemaAcuerdo.fotoInvalida,
      );
      expect(almacen.pedidos, isEmpty);
      c.dispose();
    });

    test(
      'una foto ilegible o de más de 5 MB se rechaza sin subir nada',
      () async {
        final almacen = _Almacen();
        final c = _controlador(
          _RepoFalso(),
          fotos: almacen.fotos(
            reencodar: (_) async => Uint8List(FotosPartners.maximoBytes + 1),
          ),
        );
        expect(await c.inscribir(formulario()), ProblemaAcuerdo.fotoInvalida);
        expect(almacen.pedidos, isEmpty);
        c.dispose();
      },
    );
  });

  group('chat del servidor', () {
    test('el dueño abre la conversación una sola vez y escribe', () async {
      final repo = _RepoFalso();
      final c = _controlador(repo);
      final fuente = c.fuenteChat(local: _localContratante, partnerId: _ana)!;

      final esperando = fuente.escuchar().first;
      await _asentar();
      repo.chat.add([
        MensajePartners(
          id: 'm1',
          autorId: _yo,
          autorNombre: 'Yo',
          cuerpo: 'Hola',
          creadoEn: DateTime(2026, 12, 3),
          mio: true,
        ),
        MensajePartners(
          id: 'm2',
          autorId: _ana,
          autorNombre: 'Ana',
          cuerpo: 'Invitación a colaborar',
          creadoEn: DateTime(2026, 12, 3),
          acuerdoId: _acuerdoId,
          mio: false,
        ),
      ]);
      final mensajes = await esperando;
      expect(mensajes.map((m) => m.mio), [true, false]);

      await fuente.enviar('Buenas');
      expect(repo.veces('contactar'), 1);
      expect(repo.argumentos['enviarMensaje'], [_conv, 'Buenas']);
      c.dispose();
    });

    test(
      'el Partner no abre conversaciones: entra por la del acuerdo',
      () async {
        final repo = _RepoFalso();
        final c = _controlador(repo);
        final sin = c.fuenteChat(local: _localContratante, partnerId: _yo)!;
        await expectLater(
          sin.enviar('Hola'),
          throwsA(
            isA<FalloPartners>().having(
              (e) => e.problema,
              'problema',
              ProblemaAcuerdo.sinPermiso,
            ),
          ),
        );
        expect(repo.veces('contactar'), 0);

        final con = c.fuenteChat(
          local: _localContratante,
          partnerId: _yo,
          conversacionId: _conv,
        )!;
        await con.enviar('Hola');
        expect(repo.argumentos['enviarMensaje'], [_conv, 'Hola']);
        await con.marcarLeidos();
        expect(repo.argumentos['marcarLeidos'], [_conv]);
        c.dispose();
      },
    );

    test('el servidor decide cuál es una invitación', () async {
      final repo = _RepoFalso();
      final c = _controlador(repo);
      final fuente =
          c.fuenteChat(
                local: _localContratante,
                partnerId: _yo,
                conversacionId: _conv,
              )!
              as dynamic;
      final primero = (fuente.escuchar() as Stream).first;
      await _asentar();
      repo.chat.add([
        MensajePartners(
          id: 'm2',
          autorId: _ana,
          autorNombre: 'Ana',
          cuerpo: 'Invitación a colaborar',
          creadoEn: DateTime(2026, 12, 3),
          acuerdoId: _acuerdoId,
        ),
      ]);
      await primero;
      expect(fuente.acuerdoDe('m2'), _acuerdoId);
      expect(fuente.acuerdoDe('otro'), isNull);
      c.dispose();
    });
  });

  group('baja y disponibilidad', () {
    test(
      'darme de baja deja el perfil pero no activo, y reactivar vuelve',
      () async {
        final repo = _RepoFalso();
        final c = _controlador(repo);
        await c.cargarEstudiante();
        expect(c.deBaja, isFalse);
        expect(c.estoyInscrito, isTrue);

        repo.alBaja = () async =>
            _estado(inscrito: false, perfil: _perfil(_yo, activo: false));
        expect(await c.darmeDeBaja(), isNull);
        expect(c.deBaja, isTrue);
        expect(c.estoyInscrito, isFalse);
        expect(c.miPerfil?.activo, isFalse);

        repo.alReactivar = () async => _estado(perfil: _perfil(_yo));
        expect(await c.reactivar(), isNull);
        expect(c.deBaja, isFalse);
        expect(c.estoyInscrito, isTrue);
        c.dispose();
      },
    );

    test('con acuerdos vigentes no se da de baja y lo dice', () async {
      final repo = _RepoFalso()
        ..alBaja = (() => Future.error(_pg('TIENE_ACUERDOS_VIGENTES')));
      final c = _controlador(repo);
      await c.cargarEstudiante();
      expect(await c.darmeDeBaja(), ProblemaAcuerdo.tieneAcuerdosVigentes);
      expect(c.estoyInscrito, isTrue);
      c.dispose();
    });

    test(
      'quitar horas comprometidas devuelve los acuerdos y no guarda',
      () async {
        final repo = _RepoFalso();
        final c = _controlador(repo);
        await c.cargarEstudiante();
        final compromisos = [_acuerdo(estado: EstadoAcuerdo.aceptada)];
        repo.alGuardarDisp = () async => compromisos;
        expect(await c.cambiarDisponibilidad({}), compromisos);
        // No se releyó el estado: no hubo cambio.
        expect(repo.veces('miEstado'), 1);

        repo.alGuardarDisp = () async => [];
        expect(await c.cambiarDisponibilidad({}), isEmpty);
        expect(repo.veces('miEstado'), 2);
        c.dispose();
      },
    );

    test(
      'un error al guardar la disponibilidad se lanza con su mensaje',
      () async {
        final repo = _RepoFalso()
          ..alGuardarDisp = (() =>
              Future.error(_pg('DISPONIBILIDAD_INVALIDA')));
        final c = _controlador(repo);
        await expectLater(
          c.cambiarDisponibilidad({}),
          throwsA(
            isA<FalloPartners>().having(
              (e) => e.mensaje,
              'mensaje',
              ProblemaAcuerdo.sinDisponibilidad.texto,
            ),
          ),
        );
        c.dispose();
      },
    );
  });
}

/// Un repositorio cuyo estado tarda lo que se decida.
class _RepoLento extends _RepoFalso {
  _RepoLento(this.futuro);

  final Future<EstadoPartner> futuro;

  @override
  Future<EstadoPartner> miEstado() => futuro;
}
