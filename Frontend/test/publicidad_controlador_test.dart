import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/fuente_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/medios_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_simulado.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_supabase.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/controlador_publicidad_servidor.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/errores_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/reloj_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/modelos/modelos_publicidad.dart';
import 'package:upsa_eat/funcionalidades/notificaciones/logica/controlador_notificaciones.dart';
import 'package:upsa_eat/funcionalidades/notificaciones/modelos/notificacion.dart';

import 'apoyo_publicidad.dart';

/// Una llamada que llegó al "servidor".
class _Llamada {
  _Llamada(this.metodo, this.ruta, this.cuerpo, this.consulta);

  final String metodo;
  final String ruta;
  final String cuerpo;
  final Map<String, String> consulta;

  String? get rpc =>
      ruta.startsWith('/rest/v1/rpc/') ? ruta.substring(13) : null;

  Map<String, dynamic> get json => jsonDecode(cuerpo) as Map<String, dynamic>;
}

/// La red de mentira. [responder] puede tardar o no contestar nunca.
class _Servidor {
  _Servidor(this.responder);

  final FutureOr<http.Response> Function(_Llamada llamada) responder;
  final llamadas = <_Llamada>[];

  SupabaseClient cliente() => SupabaseClient(
    'https://ejemplo.supabase.co',
    'clave-de-prueba',
    httpClient: MockClient((pedido) async {
      final llamada = _Llamada(
        pedido.method,
        pedido.url.path,
        utf8.decode(pedido.bodyBytes, allowMalformed: true),
        pedido.url.queryParameters,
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

  int veces(String rpc) => llamadas.where((l) => l.rpc == rpc).length;

  Iterable<_Llamada> de(String rpc) => llamadas.where((l) => l.rpc == rpc);

  int get subidas => llamadas
      .where(
        (l) =>
            l.metodo == 'POST' &&
            l.ruta.startsWith('/storage/v1/object/anuncios/'),
      )
      .length;

  int get borrados => llamadas
      .where((l) => l.metodo == 'DELETE' && l.ruta.contains('/anuncios'))
      .length;
}

http.Response _json(Object? cuerpo, [int estado = 200]) => http.Response(
  jsonEncode(cuerpo),
  estado,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _rechazo(String mensaje, [int estado = 400]) =>
    _json({'code': '22023', 'message': mensaje}, estado);

/// Lo que el servidor de mentira sabe: se cambia en cada prueba.
class _Mundo {
  Object saldo = 150;
  List<int> horasLlenas = [];
  List<int> horasDelLocal = [];
  List<Map<String, dynamic>> campanas = [];
  var costoEnCatalogo = 4;
  var ahora = '2026-12-07T14:00:00+00:00'; // 10:00 en La Paz

  /// Contestan las funciones de acción; null usa lo normal.
  FutureOr<http.Response> Function(_Llamada)? alProgramar;
  FutureOr<http.Response> Function(_Llamada)? alPausar;
  FutureOr<http.Response> Function(_Llamada)? alEstado;
  FutureOr<http.Response> Function(_Llamada)? alCatalogo;

  FutureOr<http.Response> responder(_Llamada l) {
    switch (l.rpc) {
      case 'publicidad_catalogo':
        return alCatalogo?.call(l) ??
            _json(catalogoJson(horaExtra: costoEnCatalogo));
      case 'publicidad_estado':
        return alEstado?.call(l) ??
            _json(
              estadoJson(
                ahora: ahora,
                saldo: saldo,
                horasLlenas: horasLlenas,
                horasDelLocal: horasDelLocal,
                campanas: campanas,
              ),
            );
      case 'publicidad_programar':
        return alProgramar?.call(l) ?? _programada(l);
      case 'publicidad_pausar':
        return alPausar?.call(l) ?? _json(campanaJson(pausada: true));
    }
    if (l.ruta.startsWith('/storage/v1/object/anuncios/')) {
      return _json({'Key': 'anuncios/x'});
    }
    if (l.ruta == '/rest/v1/stores') return _json([]);
    return _json(null);
  }

  http.Response _programada(_Llamada l) {
    final p = l.json;
    final horas = (p['p_horas'] as List).cast<int>();
    return _json({
      'campana': campanaJson(
        id: '12121212-1212-4121-8121-121212121212',
        franjas: horas,
        costo: p['p_costo_esperado'],
        nombre: p['p_nombre'] as String,
      ),
      'saldo': 138,
      'repetida': false,
    });
  }
}

/// La lista de avisos de mentira, con lo que hace la campana: reemplazar la
/// lista entera y avisar.
class _Avisos extends ChangeNotifier {
  var lista = <Notificacion>[];

  void poner(List<Notificacion> nueva) {
    lista = nueva;
    notifyListeners();
  }
}

Notificacion _aviso(String tipo, {String id = 'n1'}) => Notificacion.desdeMapa({
  'id': id,
  'type': tipo,
  'title': 'Título',
  'body': 'Cuerpo',
  'created_at': '2026-12-07T14:00:00+00:00',
  'order_id': null,
  'store_id': null,
  'product_id': null,
  'acuerdo_id': null,
  'read_at': null,
});

/// Pasa un rato de microtareas: lo que el controlador hace sin que nadie lo
/// espere (refrescos en silencio).
Future<void> _asentar() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

BorradorCampana _borrador(
  ControladorPublicidadServidor c, {
  Uint8List? bytes,
  int horas = 2,
}) {
  final b = BorradorCampana()
    ..contenido = ContenidoAnuncio(
      nombreArchivo: 'brownies.png',
      bytes: bytes ?? Uint8List.fromList([1, 2, 3]),
    )
    ..anunciado = 'Brownies'
    ..clasificacion = const Clasificacion('postres', 'Repostería')
    ..horas = horas;
  c.asignarHoras(b);
  return b;
}

void main() {
  late _Mundo mundo;
  late _Servidor servidor;
  late DateTime ahoraDelTelefono;
  late ControladorPublicidadServidor c;
  late int milisSubida;

  /// El controlador con su repositorio real contra el servidor de mentira.
  ControladorPublicidadServidor armar({
    Duration tope = const Duration(seconds: 20),
    Listenable? avisos,
    Iterable<Notificacion> Function()? leerAvisos,
    Future<String?> Function()? resolverLocal,
    String Function()? generarClave,
  }) {
    final repo = RepositorioPublicidadSupabase(
      cliente: servidor.cliente(),
      idDeUsuario: () => uidPub,
      reloj: RelojPublicidad(reloj: () => DateTime.utc(2026, 12, 7, 14)),
      medios: MediosPublicidad(
        cliente: servidor.cliente(),
        idDeUsuario: () => uidPub,
        reloj: () => DateTime.fromMillisecondsSinceEpoch(milisSubida++),
        reencodar: (b) async => b,
      ),
    );
    return ControladorPublicidadServidor(
      repositorio: repo,
      reloj: () => ahoraDelTelefono,
      tope: tope,
      avisos: avisos,
      leerAvisos: leerAvisos,
      resolverLocal: resolverLocal ?? () async => localPub,
      generarClave: generarClave ?? () => clavePub,
    );
  }

  setUp(() {
    mundo = _Mundo();
    servidor = _Servidor(mundo.responder);
    ahoraDelTelefono = DateTime.utc(2026, 12, 7, 14);
    milisSubida = 1700000000000;
    c = armar();
    addTearDown(() => c.dispose());
  });

  group('carga', () {
    test('trae saldo, campañas y movimientos del local', () async {
      mundo.campanas = [campanaJson()];
      await c.cargar();
      expect(c.error, isNull);
      expect(c.cargando, isFalse);
      expect(c.saldo, 150);
      expect(c.misAnuncios().single.nombre, 'Brownies del recreo');
      expect(c.movimientos.single.tipo, 'bienvenida');
      expect(c.localId, localPub);
      expect(servidor.de('publicidad_estado').single.json, {
        'p_local': localPub,
      });
      expect(servidor.veces('publicidad_catalogo'), 1);
      expect(c.recargaEnApp, isFalse);
    });

    test('una carga solo muestra el esqueleto la primera vez', () async {
      final vistos = <bool>[];
      c.addListener(() => vistos.add(c.cargando));
      await c.cargar();
      expect(vistos.first, isTrue); // primera: esqueleto
      vistos.clear();
      await c.cargar();
      expect(vistos, everyElement(isFalse)); // con datos: sin esqueleto
    });

    test('el catálogo se pide una vez por sesión', () async {
      await c.cargar();
      await c.cargar();
      await c.cargar();
      expect(servidor.veces('publicidad_catalogo'), 1);
      expect(servidor.veces('publicidad_estado'), 3);
    });

    test(
      'un fallo de carga queda en error y asegurarCarga reintenta',
      () async {
        mundo.alEstado = (_) => _json({'message': 'caído'}, 500);
        await c.asegurarCarga();
        expect(c.error, isA<FalloPublicidad>());
        expect(c.cargando, isFalse);
        expect(c.saldo, 0);

        mundo.alEstado = null;
        await c.asegurarCarga();
        expect(c.error, isNull);
        expect(c.saldo, 150);
        expect(servidor.veces('publicidad_estado'), 2);
      },
    );

    test('un fallo con datos conserva lo que ya se veía', () async {
      await c.cargar();
      mundo.alEstado = (_) => _json({'message': 'caído'}, 500);
      await c.cargar();
      expect(c.error, isNotNull);
      expect(c.saldo, 150);
    });

    test('asegurarCarga no repite si los datos tienen menos de 60 s', () async {
      await c.asegurarCarga();
      ahoraDelTelefono = ahoraDelTelefono.add(const Duration(seconds: 59));
      await c.asegurarCarga();
      expect(servidor.veces('publicidad_estado'), 1);
      ahoraDelTelefono = ahoraDelTelefono.add(const Duration(seconds: 2));
      await c.asegurarCarga();
      expect(servidor.veces('publicidad_estado'), 2);
    });

    test('dos cargas a la vez son una sola llamada', () async {
      await Future.wait([c.asegurarCarga(), c.cargar(), c.asegurarCarga()]);
      expect(servidor.veces('publicidad_estado'), 1);
    });

    test('si el servidor no contesta en el tope, es "sin conexión"', () async {
      final lento = armar(tope: const Duration(milliseconds: 50));
      addTearDown(lento.dispose);
      mundo.alEstado = (_) => Completer<http.Response>().future;
      await lento.cargar();
      expect(
        (lento.error as FalloPublicidad).problema,
        ProblemaPublicidad.sinConexion,
      );
      expect(lento.cargando, isFalse);
    });

    test(
      'sin local conocido lo busca entre los del dueño (formal primero)',
      () async {
        final s = _Servidor((l) {
          if (l.ruta == '/rest/v1/stores') {
            return _json([
              {'id': localPub},
            ]);
          }
          return mundo.responder(l);
        });
        servidor = s;
        final sin = armar();
        // armar() usa resolverLocal fijo; aquí se quiere el del repositorio.
        final directo = ControladorPublicidadServidor(
          repositorio: sin.repositorio,
          reloj: () => ahoraDelTelefono,
        );
        addTearDown(directo.dispose);
        addTearDown(sin.dispose);
        await directo.cargar();
        final consulta = s.llamadas.firstWhere(
          (l) => l.ruta == '/rest/v1/stores',
        );
        expect(consulta.consulta['select'], 'id');
        expect(consulta.consulta['owner_id'], 'eq.$uidPub');
        expect(consulta.consulta['is_active'], 'eq.true');
        expect(consulta.consulta['order'], 'is_personal.asc.nullslast');
        expect(directo.localId, localPub);
        expect(directo.error, isNull);
      },
    );

    test('sin ningún local activo queda un error claro', () async {
      final sinLocal = armar(resolverLocal: () async => null);
      addTearDown(sinLocal.dispose);
      await sinLocal.cargar();
      expect(
        (sinLocal.error as FalloPublicidad).problema,
        ProblemaPublicidad.localAjeno,
      );
      expect(servidor.llamadas, isEmpty);
    });

    test('cambiar de local vacía y vuelve a pedir', () async {
      await c.cargar();
      expect(c.saldo, 150);
      mundo.saldo = 40;
      c.usarLocal('otro-local');
      expect(c.saldo, 0); // lo del anterior ya no se ve
      await _asentar();
      expect(c.saldo, 40);
      expect(servidor.de('publicidad_estado').last.json, {
        'p_local': 'otro-local',
      });
      // El mismo local otra vez no hace nada.
      final antes = servidor.veces('publicidad_estado');
      c.usarLocal('otro-local');
      await _asentar();
      expect(servidor.veces('publicidad_estado'), antes);
    });
  });

  group('programar', () {
    setUp(() async => c.cargar());

    test('sube la foto, programa y aplica el saldo del servidor', () async {
      final b = _borrador(c);
      expect(b.franjas.map((f) => f.hora), [16, 17]);
      final campana = await c.programar(b, nombre: 'Brownies del recreo');

      // La foto: <uid>/anuncio_<millis>.jpg, una sola vez.
      expect(servidor.subidas, 1);
      final subida = servidor.llamadas.firstWhere(
        (l) => l.ruta.startsWith('/storage/v1/object/anuncios/'),
      );
      expect(
        subida.ruta,
        '/storage/v1/object/anuncios/$uidPub/anuncio_1700000000000.jpg',
      );

      // La función: las 14 claves, con la clave del intento.
      final p = servidor.de('publicidad_programar').single.json;
      expect(p.length, 14);
      expect(p['p_clave'], clavePub);
      expect(p['p_medio_path'], '$uidPub/anuncio_1700000000000.jpg');
      expect(p['p_medio_nombre'], 'brownies.jpg');
      expect(p['p_horas'], [16, 17]);
      expect(p['p_costo_esperado'], 12);
      expect(b.clave, clavePub);

      // Lo que queda.
      expect(c.saldo, 138); // el del servidor, no 150 - 12 calculado aquí
      expect(campana!.franjas, [16, 17]);
      expect(c.campana(campana.id), isNotNull);
      expect(c.movimientos.first.cantidad, -12);
      expect(c.movimientos.first.tipo, 'campana');
      expect(c.avisoDeProgramar, isNull);
      // Esas horas ya no se ofrecen aunque el refresco no haya llegado.
      expect(c.horasLibres(b), isNot(contains(16)));
      expect(c.horasLibres(b), isNot(contains(17)));
    });

    test('después refresca en silencio', () async {
      await c.programar(_borrador(c), nombre: 'X');
      await _asentar();
      expect(servidor.veces('publicidad_estado'), 2); // la carga y el refresco
    });

    test('el doble toque es una sola llamada', () async {
      final gate = Completer<void>();
      mundo.alProgramar = (l) async {
        await gate.future;
        return mundo._programada(l);
      };
      final b = _borrador(c);
      final a = c.programar(b, nombre: 'X');
      final otra = c.programar(b, nombre: 'X');
      expect(c.accionEnCurso('programar:$clavePub'), isTrue);
      await _asentar();
      gate.complete();
      final r1 = await a;
      final r2 = await otra;
      expect(servidor.veces('publicidad_programar'), 1);
      expect(servidor.subidas, 1);
      expect(r1!.id, r2!.id);
      expect(c.accionEnCurso('programar:$clavePub'), isFalse);
    });

    test(
      'sin red el reintento usa la misma clave y no sube la foto otra vez',
      () async {
        var cae = true;
        mundo.alProgramar = (l) {
          if (cae) throw const SocketException('sin red');
          return mundo._programada(l);
        };
        final b = _borrador(c);
        final fallo = await c
            .programar(b, nombre: 'X')
            .then<Object?>((_) => null, onError: (Object e) => e);
        expect(fallo, isA<FalloPublicidad>());
        expect(
          (fallo! as FalloPublicidad).problema,
          ProblemaPublicidad.sinConexion,
        );
        expect(
          (fallo as FalloPublicidad).mensaje,
          contains('no se cobra dos veces'),
        );
        expect(c.saldo, 150); // nada cambió
        final claveDelPrimero = servidor
            .de('publicidad_programar')
            .single
            .json['p_clave'];

        cae = false;
        final r = await c.programar(b, nombre: 'X');
        expect(r, isNotNull);
        final llamadas = servidor.de('publicidad_programar').toList();
        expect(llamadas.length, 2);
        expect(llamadas[1].json['p_clave'], claveDelPrimero);
        expect(
          llamadas[1].json['p_medio_path'],
          llamadas[0].json['p_medio_path'],
        );
        expect(servidor.subidas, 1); // la foto no se subió otra vez
        expect(c.saldo, 138);
      },
    );

    test(
      'una respuesta repetida no duplica la campaña ni el movimiento',
      () async {
        mundo.alProgramar = (l) {
          final j = mundo._programada(l);
          final cuerpo = jsonDecode(j.body) as Map<String, dynamic>;
          cuerpo['repetida'] = true;
          return _json(cuerpo);
        };
        final b = _borrador(c);
        await c.programar(b, nombre: 'X');
        expect(
          c.avisoDeProgramar,
          'Ya estaba programada; no se cobró de nuevo.',
        );
        final antes = c.misAnuncios().length;
        final movs = c.movimientos.length;
        // Un segundo intento con la misma clave (la campaña ya existe).
        mundo.campanas = [
          campanaJson(
            id: '12121212-1212-4121-8121-121212121212',
            franjas: const [16, 17],
          ),
        ];
        await c.cargar();
        b.franjas = const [FranjaHoraria(hora: 19, puntaje: 1, motivo: '')];
        b.horas = 1;
        await c.programar(b, nombre: 'X');
        final ids = [for (final x in c.misAnuncios()) x.id];
        expect(ids.toSet().length, ids.length);
        expect(c.misAnuncios().length, antes);
        expect(c.movimientos.length, movs); // sin movimiento inventado
      },
    );

    test('HORA_LLENA refresca y propone otra hora', () async {
      mundo.alProgramar = (_) => _rechazo('HORA_LLENA:16');
      final b = _borrador(c);
      expect(b.franjas.map((f) => f.hora), [16, 17]);
      // Mientras tanto el servidor ya tiene llena la hora 16.
      mundo.horasLlenas = [16];
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      final e = (fallo! as FalloPublicidad).error;
      expect(e.problema, ProblemaPublicidad.horaLlena);
      expect(e.hora, 16);
      expect(
        e.texto,
        'Las 16:00 se llenaron mientras elegías. Te propusimos otra hora.',
      );
      // Refrescó el estado y reasignó: la 16 ya no está.
      expect(servidor.veces('publicidad_estado'), 2);
      expect(b.franjas.map((f) => f.hora), [17, 18]);
      expect(b.horas, 2);
      // Y reintentar usa la misma clave.
      mundo.alProgramar = null;
      await c.programar(b, nombre: 'X');
      expect(
        servidor
            .de('publicidad_programar')
            .map((l) => l.json['p_clave'])
            .toSet(),
        {clavePub},
      );
    });

    test('HORA_LLENA se anota aunque el refresco falle por la red', () async {
      mundo.alProgramar = (_) => _rechazo('HORA_LLENA:16');
      final b = _borrador(c);
      mundo.alEstado = (_) => throw const SocketException('sin red');
      await c
          .programar(b, nombre: 'X')
          .then<void>((_) {}, onError: (Object _) {});
      expect(b.franjas.map((f) => f.hora), isNot(contains(16)));
    });

    test(
      'COSTO_CAMBIO vuelve a pedir el catálogo y dice el costo nuevo',
      () async {
        mundo.alProgramar = (_) => _rechazo('COSTO_CAMBIO');
        final b = _borrador(c);
        expect(c.costoDe(2), 12);
        // Subió la tarifa de la hora extra... y la de 2 horas no cambia, así
        // que se cambia la tabla: 2 horas ahora cuestan 14.
        mundo.alCatalogo = (_) {
          final cat = catalogoJson();
          final tabla =
              ((cat['tarifas'] as Map)['directa'] as Map)['tabla'] as List;
          (tabla[1] as Map)['creditos'] = 14;
          return _json(cat);
        };
        final fallo = await c
            .programar(b, nombre: 'X')
            .then<Object?>((_) => null, onError: (Object e) => e);
        final e = (fallo! as FalloPublicidad).error;
        expect(e.problema, ProblemaPublicidad.costoCambio);
        expect(e.texto, 'El precio cambió: ahora son 14 créditos.');
        expect(servidor.veces('publicidad_catalogo'), 2);
        expect(c.costoDe(2), 14);
      },
    );

    test('SALDO_INSUFICIENTE dice cuántos créditos faltan', () async {
      mundo.saldo = 5;
      await c.cargar();
      final b = _borrador(c);
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      final e = (fallo! as FalloPublicidad).error;
      expect(e.problema, ProblemaPublicidad.saldoInsuficiente);
      expect(e.texto, 'Te faltan 7 créditos.');
      expect(e.problema.ofrecePedirCreditos, isTrue);
      // No llegó al servidor: ni foto ni función.
      expect(servidor.veces('publicidad_programar'), 0);
      expect(servidor.subidas, 0);
    });

    test('si el servidor dice que no alcanza, refresca el saldo', () async {
      mundo.alProgramar = (_) => _rechazo('SALDO_INSUFICIENTE');
      final b = _borrador(c);
      mundo.saldo = 9; // gastó en otro teléfono
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect((fallo! as FalloPublicidad).mensaje, 'Te faltan 3 créditos.');
      expect(c.saldo, 9);
    });

    test('una hora que ya no está libre ni llega al servidor', () async {
      final b = _borrador(c);
      mundo.horasLlenas = [16, 17];
      await c.cargar();
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(
        (fallo! as FalloPublicidad).problema,
        ProblemaPublicidad.horaLlena,
      );
      expect(servidor.veces('publicidad_programar'), 0);
      expect(b.franjas.map((f) => f.hora), [15, 18]);
    });

    test('un borrador incompleto es un error de la app, sin llamar', () async {
      final b = BorradorCampana()..anunciado = 'Brownies';
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(
        (fallo! as FalloPublicidad).problema,
        ProblemaPublicidad.errorDeLaApp,
      );
      expect(
        servidor.llamadas.where((l) => l.rpc == 'publicidad_programar'),
        isEmpty,
      );
    });

    test(
      'el nombre y lo anunciado se recortan a lo que acepta el servidor',
      () async {
        final b = _borrador(c)..anunciado = 'a' * 120;
        await c.programar(b, nombre: 'n' * 90);
        final p = servidor.de('publicidad_programar').single.json;
        expect((p['p_nombre'] as String).length, 60);
        expect((p['p_anunciado'] as String).length, 80);
      },
    );

    test('una foto de más de 5 MB no llega ni a subirse', () async {
      final repo = c.repositorio;
      final grande = RepositorioPublicidadSupabase(
        cliente: servidor.cliente(),
        medios: MediosPublicidad(
          cliente: servidor.cliente(),
          idDeUsuario: () => uidPub,
          reencodar: (_) async => Uint8List(MediosPublicidad.maximoBytes + 1),
        ),
      );
      final c2 = ControladorPublicidadServidor(
        repositorio: grande,
        resolverLocal: () async => localPub,
        generarClave: () => clavePub,
      );
      addTearDown(c2.dispose);
      await c2.cargar();
      final b = _borrador(c2);
      final fallo = await c2
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(
        (fallo! as FalloPublicidad).problema,
        ProblemaPublicidad.fotoPesada,
      );
      expect(servidor.subidas, 0);
      expect(servidor.veces('publicidad_programar'), 0);
      expect(repo, isNotNull);
    });

    test('MEDIO_AJENO borra la ruta guardada para volver a subir', () async {
      mundo.alProgramar = (_) => _rechazo('MEDIO_AJENO');
      final b = _borrador(c);
      await c
          .programar(b, nombre: 'X')
          .then<void>((_) {}, onError: (Object _) {});
      expect(servidor.subidas, 1);
      mundo.alProgramar = null;
      await c.programar(b, nombre: 'X');
      expect(servidor.subidas, 2);
      final rutas = servidor
          .de('publicidad_programar')
          .map((l) => l.json['p_medio_path'])
          .toList();
      expect(rutas[0], isNot(rutas[1]));
    });

    test('al cambiar la foto tras un rechazo se borra la anterior', () async {
      mundo.alProgramar = (_) => _rechazo('SALDO_INSUFICIENTE');
      mundo.saldo = 150;
      final b = _borrador(c);
      await c
          .programar(b, nombre: 'X')
          .then<void>((_) {}, onError: (Object _) {});
      expect(servidor.subidas, 1);
      // Otra foto, otros bytes.
      b.contenido = ContenidoAnuncio(
        nombreArchivo: 'otra.png',
        bytes: Uint8List.fromList([9, 9]),
      );
      mundo.alProgramar = null;
      await c.programar(b, nombre: 'X');
      await _asentar();
      expect(servidor.subidas, 2);
      expect(servidor.borrados, 1);
    });

    test('con la red en duda, la foto anterior no se borra', () async {
      mundo.alProgramar = (_) => throw const SocketException('sin red');
      final b = _borrador(c);
      await c
          .programar(b, nombre: 'X')
          .then<void>((_) {}, onError: (Object _) {});
      b.contenido = ContenidoAnuncio(
        nombreArchivo: 'otra.png',
        bytes: Uint8List.fromList([9, 9]),
      );
      mundo.alProgramar = null;
      await c.programar(b, nombre: 'X');
      await _asentar();
      expect(servidor.subidas, 2);
      expect(servidor.borrados, 0);
    });

    test(
      'al cerrar el flujo: se borra tras un rechazo, no tras una duda',
      () async {
        mundo.alProgramar = (_) => _rechazo('SALDO_INSUFICIENTE');
        final b = _borrador(c);
        await c
            .programar(b, nombre: 'X')
            .then<void>((_) {}, onError: (Object _) {});
        await c.descartarMedioSubido();
        expect(servidor.borrados, 1);

        mundo.alProgramar = (_) => throw const SocketException('sin red');
        final b2 = _borrador(c)..clave = null;
        await c
            .programar(b2, nombre: 'X')
            .then<void>((_) {}, onError: (Object _) {});
        await c.descartarMedioSubido();
        expect(servidor.borrados, 1); // la duda no borra
      },
    );

    test('un video no se sube: "Por ahora solo fotos"', () async {
      final b = _borrador(c)
        ..contenido = const ContenidoAnuncio(
          nombreArchivo: 'v.mp4',
          esVideo: true,
        );
      final fallo = await c
          .programar(b, nombre: 'X')
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(
        (fallo! as FalloPublicidad).problema,
        ProblemaPublicidad.soloFotos,
      );
      expect(servidor.subidas, 0);
    });

    test('nunca se llama al avisador local', () async {
      final antes = ControladorNotificaciones.instancia.notificaciones
          .where((n) => n.esSimulada)
          .length;
      await c.programar(_borrador(c), nombre: 'X');
      await c.pausar('12121212-1212-4121-8121-121212121212');
      await _asentar();
      final despues = ControladorNotificaciones.instancia.notificaciones
          .where((n) => n.esSimulada)
          .length;
      expect(despues, antes);
    });
  });

  group('pausar y reanudar', () {
    setUp(() async {
      mundo.campanas = [campanaJson()];
      await c.cargar();
    });

    test('pausa y reanuda con la función del servidor', () async {
      await c.pausar(campanaPub);
      expect(servidor.de('publicidad_pausar').single.json, {
        'p_campana': campanaPub,
        'p_pausada': true,
      });
      expect(c.campana(campanaPub)!.pausada, isTrue);

      mundo.alPausar = (_) => _json(campanaJson());
      await c.reanudar(campanaPub);
      expect(servidor.de('publicidad_pausar').last.json['p_pausada'], false);
      expect(c.campana(campanaPub)!.pausada, isFalse);
    });

    test('pausar dos veces seguidas es una sola llamada', () async {
      final gate = Completer<void>();
      mundo.alPausar = (_) async {
        await gate.future;
        return _json(campanaJson(pausada: true));
      };
      final a = c.pausar(campanaPub);
      final b = c.pausar(campanaPub);
      expect(c.accionEnCurso('pausa:$campanaPub'), isTrue);
      gate.complete();
      await Future.wait([a, b]);
      expect(servidor.veces('publicidad_pausar'), 1);
    });

    test('pausar lo que ya está pausado no llama al servidor', () async {
      await c.pausar(campanaPub);
      await c.pausar(campanaPub);
      expect(servidor.veces('publicidad_pausar'), 1);
      await c.pausar('no-existe');
      expect(servidor.veces('publicidad_pausar'), 1);
    });

    test('CAMPANA_FINALIZADA refresca y avisa', () async {
      mundo.alPausar = (_) => _rechazo('CAMPANA_FINALIZADA');
      mundo.campanas = [campanaJson(estado: 'finalizada')];
      final fallo = await c
          .pausar(campanaPub)
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect((fallo! as FalloPublicidad).mensaje, 'Esta campaña ya terminó.');
      expect(servidor.veces('publicidad_estado'), 2);
    });

    test('sin red al pausar sale "Sin conexión" y todo sigue igual', () async {
      mundo.alPausar = (_) => throw const SocketException('sin red');
      final fallo = await c
          .pausar(campanaPub)
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect((fallo! as FalloPublicidad).error.esDeConexion, isTrue);
      expect(c.campana(campanaPub)!.pausada, isFalse);
    });
  });

  group('avisos del servidor', () {
    late _Avisos avisos;
    late ControladorPublicidadServidor cc;

    setUp(() async {
      avisos = _Avisos();
      cc = armar(avisos: avisos, leerAvisos: () => avisos.lista);
      addTearDown(cc.dispose);
      await cc.cargar();
    });

    test('un aviso anuncio_* vuelve a leer el estado en silencio', () async {
      mundo.saldo = 99;
      final vistos = <bool>[];
      cc.addListener(() => vistos.add(cc.cargando));
      avisos.poner([_aviso('anuncio_inicio')]);
      await _asentar();
      expect(servidor.veces('publicidad_estado'), 2);
      expect(cc.saldo, 99);
      expect(vistos, everyElement(isFalse)); // sin esqueleto
    });

    test('los tres tipos de aviso cuentan', () async {
      avisos.poner([_aviso('anuncio_proximo', id: 'a')]);
      await _asentar();
      avisos.poner([
        _aviso('anuncio_proximo', id: 'a'),
        _aviso('anuncio_inicio', id: 'b'),
      ]);
      await _asentar();
      avisos.poner([
        _aviso('anuncio_proximo', id: 'a'),
        _aviso('anuncio_inicio', id: 'b'),
        _aviso('anuncio_resultados', id: 'c'),
      ]);
      await _asentar();
      expect(servidor.veces('publicidad_estado'), 4);
    });

    test(
      'el mismo aviso no recarga dos veces aunque la lista se reemplace',
      () async {
        avisos.poner([_aviso('anuncio_inicio')]);
        await _asentar();
        avisos.poner([_aviso('anuncio_inicio')]);
        await _asentar();
        expect(servidor.veces('publicidad_estado'), 2);
      },
    );

    test('otros avisos y los de vista previa no recargan', () async {
      avisos.poner([
        _aviso('partners_invitacion', id: 'p'),
        _aviso('pedido_nuevo', id: 'q'),
        _aviso('anuncio_proximo', id: 'sim:anuncio:1'),
      ]);
      await _asentar();
      expect(servidor.veces('publicidad_estado'), 1);
    });

    test('un aviso antes de cargar nada no pide nada', () async {
      final nuevo = armar(avisos: avisos, leerAvisos: () => avisos.lista);
      addTearDown(nuevo.dispose);
      final antes = servidor.veces('publicidad_estado');
      avisos.poner([_aviso('anuncio_inicio', id: 'z')]);
      await _asentar();
      // Solo recargó el que ya tenía datos.
      expect(servidor.veces('publicidad_estado'), antes + 1);
    });
  });

  group('cambio de cuenta', () {
    test('limpiar vacía todo: estado, catálogo, local y foto', () async {
      mundo.campanas = [campanaJson()];
      await c.cargar();
      final b = _borrador(c);
      mundo.alProgramar = (_) => _rechazo('SALDO_INSUFICIENTE');
      await c
          .programar(b, nombre: 'X')
          .then<void>((_) {}, onError: (Object _) {});
      expect(c.saldo, isNot(0));

      c.limpiar();
      expect(c.saldo, 0);
      expect(c.misAnuncios(), isEmpty);
      expect(c.movimientos, isEmpty);
      expect(c.localId, isNull);
      expect(c.error, isNull);
      expect(c.cargando, isFalse);
      expect(c.repositorio.catalogo, isNull);
      expect(c.repositorio.estadoActual, isNull);
      expect(c.repositorio.reloj.desfase, Duration.zero);
      expect(c.accionEnCurso('cargar'), isFalse);
      // La foto de la cuenta anterior no se reusa: con otra cuenta se sube de nuevo.
      await c.descartarMedioSubido();
      expect(servidor.borrados, 0);
    });

    test('después de limpiar se vuelve a pedir catálogo y estado', () async {
      await c.cargar();
      c.limpiar();
      await c.asegurarCarga();
      expect(servidor.veces('publicidad_catalogo'), 2);
      expect(servidor.veces('publicidad_estado'), 2);
    });

    test('lo que llega tarde de la cuenta anterior se descarta', () async {
      final gate = Completer<void>();
      mundo.alEstado = (_) async {
        await gate.future;
        return _json(estadoJson(saldo: 777));
      };
      final carga = c.cargar();
      await _asentar();
      c.limpiar();
      gate.complete();
      await carga;
      await _asentar();
      expect(c.saldo, 0);
      expect(c.cargando, isFalse);
    });

    test('un aviso de antes de limpiar vuelve a contar', () async {
      final avisos = _Avisos();
      final cc = armar(avisos: avisos, leerAvisos: () => avisos.lista);
      addTearDown(cc.dispose);
      await cc.cargar();
      avisos.poner([_aviso('anuncio_inicio')]);
      await _asentar();
      cc.limpiar();
      await cc.cargar();
      final antes = servidor.veces('publicidad_estado');
      avisos.poner([_aviso('anuncio_inicio')]);
      await _asentar();
      expect(servidor.veces('publicidad_estado'), antes + 1);
    });
  });

  group('la fachada', () {
    test('las dos fuentes cumplen FuentePublicidad', () {
      final FuentePublicidad real = c;
      final sim = ControladorPublicidad(
        RepositorioPublicidadSimulado(demora: Duration.zero),
      );
      addTearDown(sim.dispose);
      final FuentePublicidad simulada = sim;
      expect(real.recargaEnApp, isFalse);
      expect(simulada.recargaEnApp, isTrue);
      expect(simulada.accionEnCurso('lo-que-sea'), isFalse);
      expect(real.repositorio.esSimulado, isFalse);
      expect(simulada.repositorio.esSimulado, isTrue);
    });

    test('la simulación sigue programando de forma síncrona', () async {
      final repo = RepositorioPublicidadSimulado(
        demora: Duration.zero,
        reloj: () => DateTime(2026, 12, 7, 9),
      );
      final sim = ControladorPublicidad(repo);
      addTearDown(sim.dispose);
      await sim.cargar();
      final b = BorradorCampana()
        ..contenido = const ContenidoAnuncio(nombreArchivo: 'a.jpg')
        ..anunciado = 'Brownies'
        ..clasificacion = const Clasificacion('postres', 'Repostería')
        ..horas = 2;
      sim.asignarHoras(b);
      final FuentePublicidad fuente = sim;
      final r = await fuente.programar(b, nombre: 'X');
      expect(r, isNotNull);
      expect(sim.saldo, 120 - 12);
    });
  });
}
