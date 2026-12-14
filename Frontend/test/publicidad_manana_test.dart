import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/comun/avisos_comerciales.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/json_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/medios_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_simulado.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_supabase.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad_servidor.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/errores_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/reloj_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/modelos/modelos_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/diseno/piezas_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/flujo_crear_campana.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/pantalla/pantalla_detalle_campana.dart';

import 'apoyo_publicidad.dart';

/// Programar para HOY o para MAÑANA. Las formas salen de
/// `20261214120000_publicidad_programar_manana.sql`: `publicidad_programar`
/// con `p_dia` opcional, y `publicidad_estado` con `manana`,
/// `horas_llenas_manana` y `horas_del_local_manana`.

// Las 22:40 del lunes 7 de diciembre en La Paz son las 02:40 UTC del martes 8:
// justo cuando el UTC ya cambió de día y la fecha no debe correrse.
final _noche = DateTime.utc(2026, 12, 8, 2, 40);
const _ahoraNoche = '2026-12-08T02:40:00+00:00';

// Las 10:00 en La Paz.
final _diez = DateTime.utc(2026, 12, 7, 14);

class _Llamada {
  _Llamada(this.ruta, this.cuerpo);

  final String ruta;
  final String cuerpo;

  String? get rpc =>
      ruta.startsWith('/rest/v1/rpc/') ? ruta.substring(13) : null;

  Map<String, dynamic> get json => jsonDecode(cuerpo) as Map<String, dynamic>;
}

http.Response _json(Object? cuerpo, [int estado = 200]) => http.Response(
  jsonEncode(cuerpo),
  estado,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _rechazo(String mensaje) =>
    _json({'code': '22023', 'message': mensaje}, 400);

/// El servidor de mentira: lo que sabe cambia en cada prueba.
class _Mundo {
  _Mundo({this.noche = true, this.conManana = true});

  /// De noche (22:40) hoy ya no tiene horas; si no, son las 10:00.
  final bool noche;

  /// Si el servidor ya tiene la migración de mañana.
  bool conManana;

  Object saldo = 150;
  List<int> horasLlenas = [];
  List<int> horasDelLocal = [];
  List<int> horasLlenasManana = [];
  List<int> horasDelLocalManana = [];
  List<Map<String, dynamic>> campanas = [];
  final llamadas = <_Llamada>[];

  FutureOr<http.Response> Function(_Llamada)? alProgramar;
  FutureOr<http.Response> Function(_Llamada)? alPausar;

  Iterable<_Llamada> de(String rpc) => llamadas.where((l) => l.rpc == rpc);

  SupabaseClient cliente() => SupabaseClient(
    'https://ejemplo.supabase.co',
    'clave-de-prueba',
    httpClient: MockClient((pedido) async {
      final llamada = _Llamada(
        pedido.url.path,
        utf8.decode(pedido.bodyBytes, allowMalformed: true),
      );
      llamadas.add(llamada);
      final r = await responder(llamada);
      return http.Response.bytes(
        r.bodyBytes,
        r.statusCode,
        headers: r.headers,
        request: pedido,
      );
    }),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  FutureOr<http.Response> responder(_Llamada l) {
    switch (l.rpc) {
      case 'publicidad_catalogo':
        return _json(catalogoJson());
      case 'publicidad_estado':
        return _json(
          estadoJson(
            ahora: noche ? _ahoraNoche : '2026-12-07T14:00:00+00:00',
            saldo: saldo,
            horasLlenas: horasLlenas,
            horasDelLocal: horasDelLocal,
            campanas: campanas,
            manana: conManana ? '2026-12-08' : null,
            horasLlenasManana: horasLlenasManana,
            horasDelLocalManana: horasDelLocalManana,
          ),
        );
      case 'publicidad_programar':
        return alProgramar?.call(l) ?? _programada(l);
      case 'publicidad_pausar':
        return alPausar?.call(l) ?? _json(null);
    }
    if (l.ruta.startsWith('/storage/v1/object/anuncios/')) {
      return _json({'Key': 'anuncios/x'});
    }
    if (l.ruta == '/rest/v1/stores') return _json([]);
    return _json(null);
  }

  http.Response _programada(_Llamada l) {
    final p = l.json;
    return _json({
      'campana': campanaJson(
        id: '12121212-1212-4121-8121-121212121212',
        franjas: (p['p_horas'] as List).cast<int>(),
        costo: p['p_costo_esperado'],
        nombre: p['p_nombre'] as String,
        // Sin p_dia es hoy; con p_dia, el día pedido.
        dia: (p['p_dia'] as String?) ?? '2026-12-07',
      ),
      'saldo': 143,
      'repetida': false,
    });
  }
}

BorradorCampana _borrador(
  ControladorPublicidadServidor c, {
  DiaCampana dia = DiaCampana.manana,
  int horas = 2,
}) {
  final b = BorradorCampana()
    ..contenido = ContenidoAnuncio(
      nombreArchivo: 'brownies.png',
      bytes: Uint8List.fromList([1, 2, 3]),
    )
    ..anunciado = 'Brownies'
    ..clasificacion = const Clasificacion('postres', 'Repostería')
    ..dia = dia
    ..horas = horas;
  c.asignarHoras(b);
  return b;
}

Future<void> _asentar() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

RepositorioPublicidadSupabase _repo(_Mundo m, DateTime reloj) =>
    RepositorioPublicidadSupabase(
      cliente: m.cliente(),
      idDeUsuario: () => uidPub,
      reloj: RelojPublicidad(reloj: () => reloj),
      medios: MediosPublicidad(
        cliente: m.cliente(),
        idDeUsuario: () => uidPub,
        reloj: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
        reencodar: (b) async => b,
      ),
    );

ControladorPublicidadServidor _controlador(_Mundo m, DateTime reloj) =>
    ControladorPublicidadServidor(
      repositorio: _repo(m, reloj),
      reloj: () => reloj,
      resolverLocal: () async => localPub,
      generarClave: () => clavePub,
    );

void main() {
  group('JSON: las tres claves de mañana', () {
    test('un estado sin ellas (servidor sin la migración) no se rompe', () {
      final e = JsonPublicidad.estadoDesdeJson(
        estadoJson(),
        urlPublica: urlPub,
      );
      expect(e.manana, isNull);
      expect(e.horasLlenasManana, isEmpty);
      expect(e.horasDelLocalManana, isEmpty);
      expect(e.horasLlenas, isEmpty);
    });

    test('un estado con ellas las lee, y las de hoy no cambian', () {
      final e = JsonPublicidad.estadoDesdeJson(
        estadoJson(
          horasLlenas: [12],
          horasDelLocal: [15],
          manana: '2026-12-08',
          horasLlenasManana: [9, 10],
          horasDelLocalManana: [17],
        ),
        urlPublica: urlPub,
      );
      expect(e.manana, DateTime(2026, 12, 8));
      expect(e.horasLlenasManana, [9, 10]);
      expect(e.horasDelLocalManana, [17]);
      expect(e.horasLlenas, [12]);
      expect(e.horasDelLocal, [15]);
    });

    test(
      'las horas de mañana llegan aunque vengan como número con decimal',
      () {
        final json = estadoJson(manana: '2026-12-08')
          ..['horas_llenas_manana'] = [9.0, '10'];
        final e = JsonPublicidad.estadoDesdeJson(json, urlPublica: urlPub);
        expect(e.horasLlenasManana, [9, 10]);
      },
    );
  });

  group('JSON: una campaña de mañana', () {
    test('mapea el día sin correrlo y está esperando', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(dia: '2026-12-08', franjas: [8, 9]),
        urlPublica: urlPub,
      )!;
      expect(c.dia, DateTime(2026, 12, 8));
      // A las 22:40 del lunes 7 (La Paz).
      final ahora = DateTime(2026, 12, 7, 22, 40);
      expect(c.estadoEn(ahora), EstadoCampana.esperando);
      expect(c.esDeManana(ahora), isTrue);
      expect(c.diasDesde(ahora), 1);
      expect(c.proximaFranja(ahora), 8);
      // Ese mismo día ya no es de mañana, y a las 8:30 circula.
      final manana = DateTime(2026, 12, 8, 8, 30);
      expect(c.esDeManana(manana), isFalse);
      expect(c.estadoEn(manana), EstadoCampana.circulando);
    });

    test('una campaña de hoy no es de mañana', () {
      final c = JsonPublicidad.campanaDesdeJson(
        campanaJson(dia: '2026-12-07'),
        urlPublica: urlPub,
      )!;
      expect(c.esDeManana(DateTime(2026, 12, 7, 10)), isFalse);
    });
  });

  group('errores', () {
    test('DIA_INVALIDO dice que solo hoy o mañana', () {
      final e = traducirErrorPublicidad(
        PostgrestException(message: 'DIA_INVALIDO', code: '22023'),
      );
      expect(e.problema, ProblemaPublicidad.diaInvalido);
      expect(e.texto, 'Solo puedes programar para hoy o mañana.');
      expect(e.esDeNegocio, isTrue);
      expect(codigosConocidosPublicidad, contains('DIA_INVALIDO'));
    });

    test('el resto de la tabla sigue igual', () {
      PostgrestException p(String m) =>
          PostgrestException(message: m, code: '22023');
      expect(
        traducirErrorPublicidad(p('HORA_PASADA')).problema,
        ProblemaPublicidad.horaPasada,
      );
      expect(traducirErrorPublicidad(p('HORA_LLENA:9')).hora, 9);
      expect(
        traducirErrorPublicidad(p('COSTO_CAMBIO')).problema,
        ProblemaPublicidad.costoCambio,
      );
    });
  });

  group('repositorio: horas libres de mañana', () {
    test('a las 22:40 hoy no tiene horas y mañana todo el horario', () async {
      final m = _Mundo();
      final repo = _repo(m, _noche);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.ahora().hour, 22);
      expect(repo.horasLibresHoy(), isEmpty);
      expect(repo.horasLibresEn(DiaCampana.hoy), isEmpty);
      expect(repo.horasLibresEn(DiaCampana.manana), [
        for (var h = 7; h <= 21; h++) h,
      ]);
      expect(repo.mananaDisponible, isTrue);
    });

    test('respeta horas_llenas_manana y horas_del_local_manana', () async {
      final m = _Mundo()
        ..horasLlenasManana = [7, 12]
        ..horasDelLocalManana = [17]
        ..horasLlenas = [9]
        ..horasDelLocal = [10];
      final repo = _repo(m, _noche);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.horasLibresEn(DiaCampana.manana), [
        for (var h = 8; h <= 21; h++)
          if (h != 12 && h != 17) h,
      ]);
    });

    test('las horas de hoy no tocan a las de mañana ni al revés', () async {
      final m = _Mundo(noche: false)
        ..horasLlenas = [12, 13]
        ..horasDelLocal = [15]
        ..horasLlenasManana = [8];
      final repo = _repo(m, _diez);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      // Hoy a las 10:00: desde las 11, sin llenas ni del local.
      expect(repo.horasLibresHoy(), [11, 14, 16, 17, 18, 19, 20, 21]);
      // Mañana: la 12 y la 13 de hoy no cuentan, la 8 sí está llena.
      expect(repo.horasLibresEn(DiaCampana.manana), [
        for (var h = 7; h <= 21; h++)
          if (h != 8) h,
      ]);
    });

    test('sin las claves de mañana no se ofrece mañana', () async {
      final m = _Mundo(conManana: false);
      final repo = _repo(m, _noche);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.mananaDisponible, isFalse);
      // Sin las listas, las horas de mañana son todas (no rompe).
      expect(repo.horasLibresEn(DiaCampana.manana), hasLength(15));
    });

    test('mañana a las 22:40 es el 8, no el 9 que daría el UTC', () async {
      final m = _Mundo();
      final repo = _repo(m, _noche);
      expect(repo.manana(), DateTime(2026, 12, 8));
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.manana(), DateTime(2026, 12, 8));
    });

    test('sin estado, mañana sale de hoy más uno en La Paz', () {
      final repo = _repo(_Mundo(), DateTime.utc(2026, 12, 31, 23));
      // 19:00 del 31 en La Paz: mañana es el 1 de enero.
      expect(repo.manana(), DateTime(2027, 1, 1));
    });

    test('Smart Timing de mañana elige entre todas las horas libres', () async {
      final m = _Mundo();
      final repo = _repo(m, _noche);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      final mejores = repo.mejoresHoras(
        clasificacion: const Clasificacion('postres', 'Repostería'),
        libres: repo.horasLibresEn(DiaCampana.manana),
        cantidad: 3,
      );
      expect(mejores.map((f) => f.hora), [16, 17, 18]);
      // Con la 17 llena, la mejor siguiente.
      m.horasLlenasManana = [17];
      await repo.cargarEstado(localPub);
      final sin17 = repo.mejoresHoras(
        clasificacion: const Clasificacion('postres', 'Repostería'),
        libres: repo.horasLibresEn(DiaCampana.manana),
        cantidad: 3,
      );
      expect(sin17.map((f) => f.hora), [9, 16, 18]);
    });
  });

  group('repositorio: programar manda p_dia solo para mañana', () {
    Future<Map<String, dynamic>> programar(DiaCampana dia) async {
      final m = _Mundo();
      final repo = _repo(m, _noche);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      await repo.programar(
        localId: localPub,
        nombre: 'Brownies',
        medioPath: '$uidPub/anuncio_1.jpg',
        medioNombre: 'b.jpg',
        anunciado: 'Brownies',
        clasificacion: const Clasificacion('postres', 'Repostería'),
        destino: const DestinoAnuncio(TipoDestino.local),
        horas: [8],
        costoEsperado: 7,
        clave: clavePub,
        dia: dia,
      );
      return m.de('publicidad_programar').single.json;
    }

    test('mañana: 15 claves y la fecha de La Paz', () async {
      final p = await programar(DiaCampana.manana);
      expect(p.length, 15);
      expect(p['p_dia'], '2026-12-08');
      expect(p['p_clave'], clavePub);
    });

    test('hoy: las 14 de siempre, sin p_dia', () async {
      final p = await programar(DiaCampana.hoy);
      expect(p.length, 14);
      expect(p.containsKey('p_dia'), isFalse);
    });
  });

  group('controlador del servidor: de noche', () {
    late _Mundo mundo;
    late ControladorPublicidadServidor c;

    setUp(() async {
      mundo = _Mundo();
      c = _controlador(mundo, _noche);
      addTearDown(c.dispose);
      await c.cargar();
    });

    test('hoy no tiene horas, mañana sí', () {
      final hoy = _borrador(c, dia: DiaCampana.hoy);
      expect(c.horasLibres(hoy), isEmpty);
      expect(hoy.horas, 0);
      expect(hoy.franjas, isEmpty);
      final manana = _borrador(c);
      expect(c.horasLibres(manana), hasLength(15));
      expect(manana.franjas.map((f) => f.hora), [16, 17]);
      expect(c.permiteManana, isTrue);
      expect(c.manana, DateTime(2026, 12, 8));
    });

    test('programar para mañana manda p_dia y aplica el saldo', () async {
      final b = _borrador(c);
      final campana = await c.programar(b, nombre: 'Brownies del recreo');
      final p = mundo.de('publicidad_programar').single.json;
      expect(p['p_dia'], '2026-12-08');
      expect(p['p_horas'], [16, 17]);
      expect(p['p_costo_esperado'], 12);
      expect(p['p_clave'], clavePub);
      expect(p.length, 15);
      expect(c.saldo, 143);
      expect(campana!.dia, DateTime(2026, 12, 8));
      // Esas horas de mañana ya no se ofrecen: las de hoy no se tocan.
      final otra = _borrador(c);
      expect(c.horasLibres(otra), isNot(contains(17)));
      expect(c.horasLibres(otra), isNot(contains(16)));
      expect(c.horasLibres(otra), hasLength(13));
    });

    test('para hoy no manda p_dia', () async {
      // De día, para que hoy tenga horas.
      final dia = _Mundo(noche: false);
      final cc = _controlador(dia, _diez);
      addTearDown(cc.dispose);
      await cc.cargar();
      final b = _borrador(cc, dia: DiaCampana.hoy);
      await cc.programar(b, nombre: 'Brownies');
      final p = dia.de('publicidad_programar').single.json;
      expect(p.length, 14);
      expect(p.containsKey('p_dia'), isFalse);
    });

    test('tras una duda de red la misma clave y el mismo día', () async {
      var cae = true;
      mundo.alProgramar = (l) {
        if (cae) throw const SocketException('sin red');
        return mundo._programada(l);
      };
      final b = _borrador(c);
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(
        (fallo! as FalloPublicidad).problema,
        ProblemaPublicidad.sinConexion,
      );
      cae = false;
      final r = await c.programar(b, nombre: 'X');
      expect(r, isNotNull);
      final llamadas = mundo.de('publicidad_programar').toList();
      expect(llamadas, hasLength(2));
      expect(llamadas[1].json['p_clave'], llamadas[0].json['p_clave']);
      expect(llamadas[1].json['p_dia'], '2026-12-08');
      expect(llamadas[0].json['p_dia'], '2026-12-08');
    });

    test('DIA_INVALIDO se traduce y no cobra ni cambia nada', () async {
      mundo.alProgramar = (_) => _rechazo('DIA_INVALIDO');
      final b = _borrador(c);
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      final f = fallo! as FalloPublicidad;
      expect(f.problema, ProblemaPublicidad.diaInvalido);
      expect(f.mensaje, 'Solo puedes programar para hoy o mañana.');
      expect(c.saldo, 150);
      expect(b.dia, DiaCampana.manana);
    });

    test('HORA_LLENA para mañana refresca y reasigna en mañana', () async {
      mundo.alProgramar = (_) {
        // Mientras tanto otro local llenó las 17 de mañana.
        mundo.horasLlenasManana = [17];
        return _rechazo('HORA_LLENA:17');
      };
      final b = _borrador(c);
      expect(b.franjas.map((f) => f.hora), contains(17));
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      final f = fallo! as FalloPublicidad;
      expect(f.problema, ProblemaPublicidad.horaLlena);
      expect(f.mensaje, contains('17:00'));
      expect(b.dia, DiaCampana.manana);
      expect(b.franjas.map((x) => x.hora), isNot(contains(17)));
      expect(b.franjas, hasLength(2));
      expect(c.horasLibres(b), isNot(contains(17)));
      // Y la misma clave en el siguiente intento.
      mundo.alProgramar = null;
      await c.programar(b, nombre: 'X');
      expect(mundo.de('publicidad_programar').last.json['p_clave'], clavePub);
    });

    test('la campaña de mañana sale en Mis anuncios y se pausa', () async {
      mundo.campanas = [
        campanaJson(dia: '2026-12-07', franjas: [23], nombre: 'De hoy'),
        campanaJson(
          id: campanaPub.replaceFirst('8', '9'),
          dia: '2026-12-08',
          franjas: [8],
          nombre: 'De mañana',
        ),
      ];
      await c.cargar();
      final lista = c.misAnuncios();
      expect(lista.map((x) => x.nombre), ['De hoy', 'De mañana']);
      final manana = lista.last;
      expect(manana.esDeManana(c.repositorio.ahora()), isTrue);
      expect(manana.estadoEn(c.repositorio.ahora()), EstadoCampana.esperando);

      mundo.alPausar = (_) => _json(
        campanaJson(
          id: manana.id,
          dia: '2026-12-08',
          franjas: [8],
          nombre: 'De mañana',
          pausada: true,
        ),
      );
      await c.pausar(manana.id);
      expect(c.campana(manana.id)!.pausada, isTrue);
      expect(
        c.campana(manana.id)!.estadoEn(c.repositorio.ahora()),
        EstadoCampana.pausada,
      );
      expect(mundo.de('publicidad_pausar').single.json, {
        'p_campana': manana.id,
        'p_pausada': true,
      });
      mundo.alPausar = (_) => _json(
        campanaJson(
          id: manana.id,
          dia: '2026-12-08',
          franjas: [8],
          nombre: 'De mañana',
        ),
      );
      await c.reanudar(manana.id);
      expect(c.campana(manana.id)!.pausada, isFalse);
    });

    test('una de mañana va después de una de hoy aunque su hora sea menor', () {
      mundo.campanas = [
        campanaJson(dia: '2026-12-08', franjas: [7], nombre: 'Mañana 7'),
        campanaJson(
          id: campanaPub.replaceFirst('8', '9'),
          dia: '2026-12-07',
          franjas: [23],
          nombre: 'Hoy 23',
        ),
      ];
      return c.cargar().then((_) {
        expect(c.misAnuncios().map((x) => x.nombre), ['Hoy 23', 'Mañana 7']);
      });
    });
  });

  group('controlador del servidor: sin la migración de mañana', () {
    test('no ofrece mañana y no llama al servidor', () async {
      final m = _Mundo(conManana: false);
      final c = _controlador(m, _noche);
      addTearDown(c.dispose);
      await c.cargar();
      expect(c.error, isNull);
      expect(c.permiteManana, isFalse);
      final b = _borrador(c);
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(
        (fallo! as FalloPublicidad).problema,
        ProblemaPublicidad.noDisponibleAhora,
      );
      expect(m.de('publicidad_programar'), isEmpty);
      expect(c.saldo, 150);
    });

    test('hoy sigue funcionando igual', () async {
      final m = _Mundo(noche: false, conManana: false);
      final c = _controlador(m, _diez);
      addTearDown(c.dispose);
      await c.cargar();
      final b = _borrador(c, dia: DiaCampana.hoy);
      await c.programar(b, nombre: 'X');
      expect(m.de('publicidad_programar').single.json.length, 14);
    });
  });

  group('simulación: las mismas reglas', () {
    late ControladorPublicidad c;
    late AvisadorEnMemoria avisos;

    setUp(() async {
      avisos = AvisadorEnMemoria();
      c = ControladorPublicidad(
        RepositorioPublicidadSimulado(
          demora: Duration.zero,
          reloj: () => DateTime(2026, 12, 7, 22, 40),
        ),
        avisador: avisos,
      );
      addTearDown(c.dispose);
      await c.cargar();
    });

    BorradorCampana borrador(DiaCampana dia, {int horas = 2}) {
      final b = BorradorCampana()
        ..contenido = const ContenidoAnuncio(nombreArchivo: 'b.jpg')
        ..anunciado = 'Brownies'
        ..clasificacion = const Clasificacion('postres', 'Repostería')
        ..dia = dia
        ..horas = horas;
      c.asignarHoras(b);
      return b;
    }

    test('de noche hoy no tiene horas y mañana todo el horario', () {
      expect(c.permiteManana, isTrue);
      expect(c.manana, DateTime(2026, 12, 8));
      expect(c.horasLibres(borrador(DiaCampana.hoy)), isEmpty);
      // Mañana no tiene lugares llenos (las 12 y 13 solo eran de hoy).
      expect(c.horasLibres(borrador(DiaCampana.manana)), [
        for (var h = 7; h < 22; h++) h,
      ]);
    });

    test('Smart Timing de mañana', () {
      final b = borrador(DiaCampana.manana, horas: 3);
      expect(b.franjas.map((f) => f.hora), [16, 17, 18]);
    });

    test('programa para mañana, la lista y el aviso', () {
      final b = borrador(DiaCampana.manana);
      final creada = c.programar(b, nombre: 'Brownies')!;
      expect(creada.dia, DateTime(2026, 12, 8));
      expect(c.saldo, 120 - 12);
      final ahora = c.repositorio.ahora();
      expect(creada.esDeManana(ahora), isTrue);
      expect(creada.estadoEn(ahora), EstadoCampana.esperando);
      expect(c.misAnuncios(), contains(creada));
      expect(
        avisos.avisos['anuncio:${creada.id}']!.cuerpo,
        contains('empieza mañana a las'),
      );
      // Lo ya contratado para mañana no se ofrece otra vez; hoy no se toca.
      final otra = borrador(DiaCampana.manana);
      expect(c.horasLibres(otra), isNot(contains(creada.franjas.first)));
      c.pausar(creada.id);
      expect(c.campana(creada.id)!.pausada, isTrue);
      c.reanudar(creada.id);
      expect(c.campana(creada.id)!.pausada, isFalse);
    });

    test('programar para hoy sigue siendo de hoy', () async {
      final de = ControladorPublicidad(
        RepositorioPublicidadSimulado(
          demora: Duration.zero,
          reloj: () => DateTime(2026, 12, 7, 10),
        ),
        avisador: AvisadorEnMemoria(),
      );
      addTearDown(de.dispose);
      await de.cargar();
      final b = BorradorCampana()
        ..contenido = const ContenidoAnuncio(nombreArchivo: 'b.jpg')
        ..anunciado = 'Brownies'
        ..clasificacion = const Clasificacion('postres', 'Repostería')
        ..horas = 1;
      de.asignarHoras(b);
      final creada = de.programar(b, nombre: 'Hoy')!;
      expect(creada.dia, DateTime(2026, 12, 7));
      expect(creada.esDeManana(de.repositorio.ahora()), isFalse);
    });
  });

  group('el flujo de crear publicidad: hoy o mañana', () {
    Future<void> abrir(WidgetTester tester, _Mundo m) async {
      final c = _controlador(m, m.noche ? _noche : _diez);
      addTearDown(c.dispose);
      await tester.runAsync(c.cargar);
      await tester.pumpWidget(
        MaterialApp(
          home: FlujoCrearCampana(
            controlador: c,
            contenido: ContenidoAnuncio(
              nombreArchivo: 'brownies.jpg',
              bytes: Uint8List.fromList([1, 2, 3]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Brownies');
      await tester.pumpAndSettle();
      // Qué anuncias -> A dónde lleva -> Horas.
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Continuar'));
        await tester.pumpAndSettle();
      }
    }

    Future<void> programarYEsperar(WidgetTester tester) async {
      await tester.tap(find.text('Programar campaña'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('de noche entra sugiriendo mañana', (tester) async {
      final m = _Mundo();
      await abrir(tester, m);
      expect(find.text('¿Cuántas horas mañana?'), findsOneWidget);
      expect(
        find.text(
          'Hoy ya no quedan horas. Programa para mañana desde las 7:00.',
        ),
        findsOneWidget,
      );
      // El selector dice cuántas horas quedan en cada día.
      expect(find.text('Hoy'), findsOneWidget);
      expect(find.text('Mañana'), findsOneWidget);
      expect(find.text('Sin horas'), findsOneWidget);
      expect(find.text('15 horas libres'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('de noche, elegir Hoy deja el mensaje y no un callejón', (
      tester,
    ) async {
      final m = _Mundo();
      await abrir(tester, m);
      await tester.tap(find.text('Hoy'));
      await tester.pumpAndSettle();
      expect(find.text('Hoy ya no quedan horas'), findsOneWidget);
      expect(
        find.text(
          'Hoy ya no quedan horas. Programa para mañana desde las 7:00.',
        ),
        findsOneWidget,
      );
      // El selector sigue ahí para volver a mañana.
      await tester.tap(find.text('Mañana'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuántas horas mañana?'), findsOneWidget);
    });

    testWidgets('programa para mañana: confirma "Mañana, ..." y manda p_dia', (
      tester,
    ) async {
      final m = _Mundo();
      await abrir(tester, m);
      await tester.tap(find.text('Continuar')); // Horas -> Smart Timing
      await tester.pumpAndSettle();
      expect(find.text('Tus horas de mañana'), findsOneWidget);
      await tester.tap(find.text('Continuar')); // -> Confirmar
      await tester.pumpAndSettle();
      expect(find.text('Revisa y confirma'), findsOneWidget);
      expect(find.textContaining('Mañana, '), findsWidgets);
      expect(
        find.textContaining('se cobran ahora, al programar'),
        findsOneWidget,
      );
      await programarYEsperar(tester);
      expect(find.text('Campaña programada'), findsOneWidget);
      expect(find.textContaining('horas mañana'), findsOneWidget);
      expect(m.de('publicidad_programar').single.json['p_dia'], '2026-12-08');
    });

    testWidgets('DIA_INVALIDO lleva de vuelta al selector de día', (
      tester,
    ) async {
      final m = _Mundo();
      await abrir(tester, m);
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      m.alProgramar = (_) => _rechazo('DIA_INVALIDO');
      await programarYEsperar(tester);
      expect(find.text('Campaña programada'), findsNothing);
      expect(
        find.text('Solo puedes programar para hoy o mañana.'),
        findsOneWidget,
      );
      expect(find.text('¿Cuántas horas mañana?'), findsOneWidget);
      expect(find.text('Hoy'), findsOneWidget);
    });

    testWidgets('de día entra en Hoy; pasar a Mañana y volver reasigna', (
      tester,
    ) async {
      final m = _Mundo(noche: false)..horasLlenas = [12, 13];
      await abrir(tester, m);
      expect(find.text('¿Cuántas horas hoy?'), findsOneWidget);
      expect(find.textContaining('Programa para mañana'), findsNothing);
      await tester.tap(find.text('Mañana'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuántas horas mañana?'), findsOneWidget);
      await tester.tap(find.text('Hoy'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuántas horas hoy?'), findsOneWidget);
      // Hoy se programa sin p_dia.
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('Tus horas de hoy'), findsOneWidget);
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await programarYEsperar(tester);
      expect(find.text('Campaña programada'), findsOneWidget);
      expect(
        m.de('publicidad_programar').single.json.containsKey('p_dia'),
        isFalse,
      );
    });

    testWidgets('sin la migración de mañana no hay selector (como antes)', (
      tester,
    ) async {
      final m = _Mundo(conManana: false);
      await abrir(tester, m);
      expect(find.text('Hoy ya no quedan horas'), findsOneWidget);
      expect(find.text('Mañana'), findsNothing);
      expect(find.textContaining('Vuelve mañana temprano'), findsOneWidget);
    });

    testWidgets('en modo oscuro se arma sin errores', (tester) async {
      final m = _Mundo();
      final c = _controlador(m, _noche);
      addTearDown(c.dispose);
      await tester.runAsync(c.cargar);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: FlujoCrearCampana(
            controlador: c,
            contenido: ContenidoAnuncio(
              nombreArchivo: 'b.jpg',
              bytes: Uint8List.fromList([1]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Brownies');
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Continuar'));
        await tester.pumpAndSettle();
      }
      expect(find.text('¿Cuántas horas mañana?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  _pruebasDeListadoYDetalle();

  test(
    'un estado reciente sigue contando campañas de mañana en el listado',
    () async {
      final m = _Mundo()
        ..campanas = [
          campanaJson(dia: '2026-12-08', franjas: [8, 9]),
        ];
      final c = _controlador(m, _noche);
      addTearDown(c.dispose);
      await c.cargar();
      await _asentar();
      expect(c.misAnuncios(), hasLength(1));
      expect(c.finalizadas, isEmpty);
    },
  );
}

void _pruebasDeListadoYDetalle() {
  group('Mis anuncios y el detalle: campañas de mañana', () {
    Future<ControladorPublicidadServidor> cargado(
      WidgetTester tester,
      _Mundo m,
    ) async {
      final c = _controlador(m, _noche);
      addTearDown(c.dispose);
      await tester.runAsync(c.cargar);
      return c;
    }

    testWidgets('la tarjeta dice Mañana y a qué hora empieza', (tester) async {
      final m = _Mundo()
        ..campanas = [
          campanaJson(dia: '2026-12-08', franjas: [8, 9]),
        ];
      final c = await cargado(tester, m);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TarjetaAnuncio(
              campana: c.misAnuncios().single,
              ahora: c.repositorio.ahora(),
              alTocar: () {},
            ),
          ),
        ),
      );
      expect(find.text('Mañana'), findsOneWidget);
      expect(find.text('Empieza mañana a las 08:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la tarjeta de una campaña de hoy no dice Mañana', (
      tester,
    ) async {
      final m = _Mundo(noche: false)
        ..campanas = [
          campanaJson(dia: '2026-12-07', franjas: [15]),
        ];
      final c = _controlador(m, _diez);
      addTearDown(c.dispose);
      await tester.runAsync(c.cargar);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TarjetaAnuncio(
              campana: c.misAnuncios().single,
              ahora: c.repositorio.ahora(),
              alTocar: () {},
            ),
          ),
        ),
      );
      expect(find.text('Mañana'), findsNothing);
      expect(find.text('Empieza a las 15:00'), findsOneWidget);
    });

    testWidgets('el detalle muestra el día y deja pausar', (tester) async {
      final m = _Mundo()
        ..campanas = [
          campanaJson(dia: '2026-12-08', franjas: [8, 9]),
        ];
      final c = await cargado(tester, m);
      await tester.pumpWidget(
        MaterialApp(
          home: PantallaDetalleCampana(controlador: c, id: campanaPub),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Empieza mañana a las 08:00'), findsOneWidget);
      expect(find.text('Día'), findsOneWidget);
      expect(find.text('Mañana'), findsWidgets);
      expect(find.text('Pausar'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
