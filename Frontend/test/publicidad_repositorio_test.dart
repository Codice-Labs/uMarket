import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/medios_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/datos/repositorio_publicidad_supabase.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/errores_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/reloj_publicidad.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/modelos/modelos_publicidad.dart';

import 'apoyo_publicidad.dart';

/// Una llamada que llegó al "servidor".
class _Llamada {
  _Llamada(this.metodo, this.ruta, this.cuerpo, this.cabeceras);

  final String metodo;
  final String ruta;
  final String cuerpo;
  final Map<String, String> cabeceras;

  /// La función que se llamó: `/rest/v1/rpc/<nombre>`.
  String? get rpc =>
      ruta.startsWith('/rest/v1/rpc/') ? ruta.substring(13) : null;

  Map<String, dynamic> get json => jsonDecode(cuerpo) as Map<String, dynamic>;
}

/// La red de mentira: guarda lo que le llega y contesta con [responder].
class _Servidor {
  _Servidor(this.responder);

  final http.Response Function(_Llamada llamada) responder;
  final llamadas = <_Llamada>[];

  SupabaseClient cliente() => SupabaseClient(
    'https://ejemplo.supabase.co',
    'clave-de-prueba',
    httpClient: MockClient((pedido) async {
      final llamada = _Llamada(
        pedido.method,
        pedido.url.path,
        utf8.decode(pedido.bodyBytes, allowMalformed: true),
        pedido.headers,
      );
      llamadas.add(llamada);
      final r = responder(llamada);
      return http.Response.bytes(
        r.bodyBytes,
        r.statusCode,
        headers: r.headers,
        request: pedido,
      );
    }),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  _Llamada get ultima => llamadas.last;
}

http.Response _json(Object? cuerpo, [int estado = 200]) => http.Response(
  jsonEncode(cuerpo),
  estado,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// Contesta cada función con lo que el servidor devolvería.
http.Response _servidorNormal(_Llamada l) => switch (l.rpc) {
  'publicidad_catalogo' => _json(catalogoJson()),
  'publicidad_estado' => _json(estadoJson()),
  _ => _json(null),
};

/// 10:00 en La Paz.
DateTime _diezEnLaPaz() => DateTime.utc(2026, 12, 7, 14);

RepositorioPublicidadSupabase _repo(
  _Servidor s, {
  DateTime Function()? reloj,
}) => RepositorioPublicidadSupabase(
  cliente: s.cliente(),
  reloj: RelojPublicidad(reloj: reloj ?? _diezEnLaPaz),
  medios: MediosPublicidad(
    cliente: s.cliente(),
    idDeUsuario: () => uidPub,
    reencodar: (b) async => b,
  ),
);

void main() {
  group('RepositorioPublicidadSupabase: carga', () {
    test('catálogo y estado llaman a sus funciones', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      expect(repo.esSimulado, isFalse);
      final cat = await repo.cargarCatalogo();
      expect(s.ultima.metodo, 'POST');
      expect(s.ultima.rpc, 'publicidad_catalogo');
      expect(cat.config.horaCierre, 22);
      final estado = await repo.cargarEstado(localPub);
      expect(s.ultima.rpc, 'publicidad_estado');
      expect(s.ultima.json, {'p_local': localPub});
      expect(estado.saldo, 150);
      expect(repo.categorias().map((c) => c.id), ['comida', 'postres']);
      expect(repo.paquetes().length, 2);
      expect(repo.inventario().single.nombre, 'Brownie con nuez');
    });

    test('cargar() usa el local fijado y devuelve el estado simple', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s)..usarLocal(localPub);
      final estado = await repo.cargar();
      expect(estado.saldo, 150);
      expect(estado.movimientos.single.tipo, 'bienvenida');
      expect(s.ultima.json, {'p_local': localPub});
    });

    test('cargar() sin local no llama a la red', () async {
      final s = _Servidor(_servidorNormal);
      await expectLater(
        _repo(s).cargar(),
        throwsA(
          isA<FalloPublicidad>().having(
            (e) => e.problema,
            'problema',
            ProblemaPublicidad.localAjeno,
          ),
        ),
      );
      expect(s.llamadas, isEmpty);
    });

    test('la hora sale del servidor aunque el teléfono vaya mal', () async {
      final s = _Servidor(_servidorNormal);
      // El teléfono cree que son las 20:00 UTC; el servidor dice 14:00 UTC.
      final repo = _repo(s, reloj: () => DateTime.utc(2026, 12, 7, 20));
      await repo.cargarEstado(localPub);
      expect(repo.ahora(), DateTime(2026, 12, 7, 10));
    });

    test('cambiar de local olvida el estado; limpiar olvida todo', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.inventario(), isNotEmpty);
      repo.usarLocal('otro-local');
      expect(repo.inventario(), isEmpty);
      expect(repo.categorias(), isNotEmpty);
      repo.limpiar();
      expect(repo.categorias(), isEmpty);
      expect(repo.localId, isNull);
    });

    test('un error del servidor sale tal cual', () async {
      final s = _Servidor(
        (_) => _json({'code': '42501', 'message': 'LOCAL_AJENO'}, 403),
      );
      final repo = _repo(s);
      final fallo = await repo
          .cargarEstado(localPub)
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(fallo, isA<PostgrestException>());
      expect(
        traducirErrorPublicidad(fallo!).problema,
        ProblemaPublicidad.localAjeno,
      );
    });
  });

  group('RepositorioPublicidadSupabase: programar y pausar', () {
    Future<ResultadoProgramar> programar(
      _Servidor s, {
      DestinoAnuncio destino = const DestinoAnuncio(TipoDestino.local),
    }) => _repo(s).programar(
      localId: localPub,
      nombre: 'Brownies del recreo',
      medioPath: '$uidPub/anuncio_1765000000000.jpg',
      medioNombre: 'brownies.jpg',
      anunciado: 'Brownies',
      clasificacion: const Clasificacion('postres', 'Repostería'),
      destino: destino,
      horas: const [17, 11],
      costoEsperado: 12,
      clave: clavePub,
    );

    http.Response respuesta(_Llamada _) => _json({
      'campana': campanaJson(franjas: const [11, 17]),
      'saldo': 138,
      'repetida': false,
    });

    test('manda las 14 claves, incluidos los null', () async {
      final s = _Servidor(respuesta);
      final r = await programar(s);
      expect(s.ultima.rpc, 'publicidad_programar');
      expect(s.ultima.json, {
        'p_local': localPub,
        'p_nombre': 'Brownies del recreo',
        'p_medio_path': '$uidPub/anuncio_1765000000000.jpg',
        'p_medio_tipo': 'foto',
        'p_medio_nombre': 'brownies.jpg',
        'p_anunciado': 'Brownies',
        'p_categoria': 'postres',
        'p_subcategoria': 'Repostería',
        'p_destino': 'local',
        'p_product_id': null,
        'p_enlace': null,
        'p_horas': [11, 17],
        'p_costo_esperado': 12,
        'p_clave': clavePub,
      });
      expect(s.ultima.json.length, 14);
      expect(r.saldo, 138);
      expect(r.repetida, isFalse);
      expect(r.campana.franjas, [11, 17]);
      expect(r.campana.contenido.ruta, '$uidPub/anuncio_1765000000000.jpg');
    });

    test('con producto manda su id y con enlace el enlace', () async {
      final s = _Servidor(respuesta);
      await programar(
        s,
        destino: const DestinoAnuncio(
          TipoDestino.producto,
          producto: ProductoInventario(
            id: productoPub,
            nombre: 'Brownie',
            emoji: '🍫',
          ),
        ),
      );
      expect(s.ultima.json['p_destino'], 'producto');
      expect(s.ultima.json['p_product_id'], productoPub);
      expect(s.ultima.json['p_enlace'], isNull);

      await programar(
        s,
        destino: const DestinoAnuncio(
          TipoDestino.enlace,
          enlace: ' https://instagram.com/tu_local ',
        ),
      );
      expect(s.ultima.json['p_destino'], 'enlace');
      expect(s.ultima.json['p_product_id'], isNull);
      expect(s.ultima.json['p_enlace'], 'https://instagram.com/tu_local');
      expect(s.ultima.json.length, 14);
    });

    test('una respuesta repetida se reconoce', () async {
      final s = _Servidor(
        (_) =>
            _json({'campana': campanaJson(), 'saldo': 138, 'repetida': true}),
      );
      expect((await programar(s)).repetida, isTrue);
    });

    test('HORA_LLENA:11 llega como error con la hora', () async {
      final s = _Servidor(
        (_) => _json({'code': '22023', 'message': 'HORA_LLENA:11'}, 400),
      );
      final fallo = await programar(
        s,
      ).then<Object?>((_) => null, onError: (Object e) => e);
      final e = traducirErrorPublicidad(fallo!);
      expect(e.problema, ProblemaPublicidad.horaLlena);
      expect(e.hora, 11);
    });

    test('pausar y reanudar llaman a publicidad_pausar', () async {
      final s = _Servidor((_) => _json(campanaJson(pausada: true)));
      final repo = _repo(s);
      final c = await repo.pausar(campanaPub, true);
      expect(s.ultima.rpc, 'publicidad_pausar');
      expect(s.ultima.json, {'p_campana': campanaPub, 'p_pausada': true});
      expect(c.pausada, isTrue);
      await repo.pausar(campanaPub, false);
      expect(s.ultima.json, {'p_campana': campanaPub, 'p_pausada': false});
    });
  });

  group('RepositorioPublicidadSupabase: costos y horas', () {
    test('costoDe: tabla y hora extra (8 horas = 34)', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      // Sin catálogo todavía no hay precio.
      expect(repo.costoDe(3), 0);
      await repo.cargarCatalogo();
      expect(repo.costoDe(0), 0);
      expect(repo.costoDe(1), 7);
      expect(repo.costoDe(2), 12);
      expect(repo.costoDe(3), 15);
      expect(repo.costoDe(6), 26);
      expect(repo.costoDe(7), 30);
      expect(repo.costoDe(8), 34);
    });

    test('a las 10:00 las libres son de las 11 al cierre', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      expect(repo.horasLibresHoy(), isEmpty); // sin catálogo
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.horasLibresHoy(), [for (var h = 11; h <= 21; h++) h]);
      // El producto no cambia nada: no hay horario por producto.
      expect(
        repo.horasLibresHoy(
          producto: const ProductoInventario(
            id: 'x',
            nombre: 'x',
            emoji: '',
            horaApertura: 8,
            horaCierre: 13,
          ),
        ),
        [for (var h = 11; h <= 21; h++) h],
      );
    });

    test('Repostería a las 10:00, 3 horas: 16, 17 y 18', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      final mejores = repo.mejoresHoras(
        clasificacion: const Clasificacion('postres', 'Repostería'),
        libres: repo.horasLibresHoy(),
        cantidad: 3,
      );
      expect(mejores.map((f) => f.hora), [16, 17, 18]);
      expect(mejores[1].puntaje, 1.0);
      expect(mejores[0].puntaje, closeTo(0.7748, 1e-9));
      expect(mejores[1].motivo, 'el antojo de la tarde');
    });

    test('con llenas [12,13] y del local [15] las libres se achican', () async {
      final s = _Servidor(
        (l) => l.rpc == 'publicidad_estado'
            ? _json(estadoJson(horasLlenas: [12, 13], horasDelLocal: [15]))
            : _servidorNormal(l),
      );
      final repo = _repo(s);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.horasLibresHoy(), [11, 14, 16, 17, 18, 19, 20, 21]);
      final mejores = repo.mejoresHoras(
        clasificacion: const Clasificacion('postres', 'Repostería'),
        libres: repo.horasLibresHoy(),
        cantidad: 3,
      );
      expect(mejores.map((f) => f.hora), [16, 17, 18]);
    });

    test('la hora actual manda: a las 18:30 solo quedan de las 19', () async {
      // 18:30 en La Paz = 22:30 UTC.
      final s = _Servidor(
        (l) => l.rpc == 'publicidad_estado'
            ? _json(estadoJson(ahora: '2026-12-07T22:30:00+00:00'))
            : _servidorNormal(l),
      );
      final repo = _repo(s, reloj: () => DateTime.utc(2026, 12, 7, 22, 30));
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(repo.horasLibresHoy(), [19, 20, 21]);
    });

    test('pocas libres: devuelve menos y nunca falla', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      final mejores = repo.mejoresHoras(
        clasificacion: const Clasificacion('postres', 'Repostería'),
        libres: const [20, 21],
        cantidad: 5,
      );
      expect(mejores.map((f) => f.hora), [20, 21]);
      expect(
        repo.mejoresHoras(
          clasificacion: const Clasificacion('postres', 'Repostería'),
          libres: const [],
          cantidad: 3,
        ),
        isEmpty,
      );
    });

    test('sin curva para esa clasificación: las más tempranas', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      await repo.cargarCatalogo();
      final mejores = repo.mejoresHoras(
        clasificacion: const Clasificacion('comida', 'Snacks'),
        libres: const [14, 11, 12],
        cantidad: 2,
      );
      expect(mejores.map((f) => f.hora), [11, 12]);
      expect(mejores.first.puntaje, 0);
    });

    test('clasificar y sugerir usan el catálogo y el inventario', () async {
      final s = _Servidor(_servidorNormal);
      final repo = _repo(s);
      await repo.cargarCatalogo();
      await repo.cargarEstado(localPub);
      expect(
        repo.clasificar('brownies con nuez'),
        const Clasificacion('postres', 'Repostería'),
      );
      expect(repo.sugerencias('bro').first, 'Brownie con nuez');
    });
  });

  group('MediosPublicidad', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

    test(
      'sube reencodada a <uid>/anuncio_<millis>.jpg sin reemplazar',
      () async {
        final s = _Servidor((_) => _json({'Key': 'anuncios/x'}));
        Uint8List? reencodado;
        final medios = MediosPublicidad(
          cliente: s.cliente(),
          idDeUsuario: () => uidPub,
          reloj: () => DateTime.fromMillisecondsSinceEpoch(1700000000123),
          reencodar: (bytes) async {
            reencodado = bytes;
            return jpeg;
          },
        );
        final ruta = await medios.subir(Uint8List.fromList([9, 9, 9]));
        expect(ruta, '$uidPub/anuncio_1700000000123.jpg');
        expect(reencodado, [9, 9, 9]);
        expect(s.ultima.metodo, 'POST');
        expect(s.ultima.ruta, '/storage/v1/object/anuncios/$ruta');
        expect(s.ultima.cabeceras['x-upsert'], 'false');
        expect(
          s.ultima.cuerpo.toLowerCase(),
          contains('content-type: image/jpeg'),
        );
      },
    );

    test('una foto de más de 5 MB no se sube', () async {
      final s = _Servidor((_) => _json({'Key': 'x'}));
      final medios = MediosPublicidad(
        cliente: s.cliente(),
        idDeUsuario: () => uidPub,
        reencodar: (_) async => Uint8List(MediosPublicidad.maximoBytes + 1),
      );
      await expectLater(
        medios.subir(Uint8List(3)),
        throwsA(
          isA<FalloPublicidad>().having(
            (e) => e.problema,
            'problema',
            ProblemaPublicidad.fotoPesada,
          ),
        ),
      );
      expect(s.llamadas, isEmpty);
    });

    test(
      'una imagen ilegible no se sube: "Elige una foto JPG o PNG"',
      () async {
        final s = _Servidor((_) => _json({'Key': 'x'}));
        final medios = MediosPublicidad(
          cliente: s.cliente(),
          idDeUsuario: () => uidPub,
          reencodar: (_) async => throw StateError('no es una imagen'),
        );
        await expectLater(
          medios.subir(Uint8List(3)),
          throwsA(
            isA<FalloPublicidad>().having(
              (e) => e.problema,
              'problema',
              ProblemaPublicidad.fotoTipo,
            ),
          ),
        );
        expect(s.llamadas, isEmpty);
      },
    );

    test('sin sesión no sube', () async {
      final s = _Servidor((_) => _json({}));
      final medios = MediosPublicidad(
        cliente: s.cliente(),
        reencodar: (b) async => b,
      );
      await expectLater(
        medios.subir(jpeg),
        throwsA(
          isA<FalloPublicidad>().having(
            (e) => e.problema,
            'problema',
            ProblemaPublicidad.sesionVencida,
          ),
        ),
      );
      expect(s.llamadas, isEmpty);
    });

    test('un rechazo de Storage sale para traducirlo', () async {
      final s = _Servidor(
        (_) => _json({
          'statusCode': '413',
          'error': 'Payload too large',
          'message': 'The object exceeded the maximum allowed size',
        }, 413),
      );
      final medios = MediosPublicidad(
        cliente: s.cliente(),
        idDeUsuario: () => uidPub,
        reencodar: (b) async => b,
      );
      final fallo = await medios
          .subir(jpeg)
          .then<Object?>((_) => null, onError: (Object e) => e);
      expect(fallo, isA<StorageException>());
      expect(
        traducirErrorPublicidad(fallo!).problema,
        ProblemaPublicidad.fotoPesada,
      );
    });

    test('la dirección pública sale de la ruta sin usar la red', () {
      final s = _Servidor((_) => _json({}));
      final medios = MediosPublicidad(cliente: s.cliente());
      expect(
        medios.urlPublica('$uidPub/anuncio_1.jpg'),
        contains('/storage/v1/object/public/anuncios/$uidPub/anuncio_1.jpg'),
      );
      expect(s.llamadas, isEmpty);
    });

    test('borrar no falla aunque el servidor diga que no', () async {
      final s = _Servidor((_) => _json({'message': 'no'}, 500));
      final medios = MediosPublicidad(cliente: s.cliente());
      await medios.borrar('$uidPub/anuncio_1.jpg');
      await medios.borrar(null);
      await medios.borrar('');
      expect(s.llamadas.length, 1);
    });

    test('el nombre para el servidor lleva .jpg y cabe en 100 letras', () {
      expect(
        MediosPublicidad.nombreParaServidor('IMG_1234.png'),
        'IMG_1234.jpg',
      );
      expect(MediosPublicidad.nombreParaServidor('foto'), 'foto.jpg');
      expect(MediosPublicidad.nombreParaServidor('a/b\\c.d.HEIC'), 'c.d.jpg');
      expect(MediosPublicidad.nombreParaServidor(''), 'anuncio.jpg');
      expect(MediosPublicidad.nombreParaServidor(null), 'anuncio.jpg');
      expect(MediosPublicidad.nombreParaServidor('  .png'), 'anuncio.jpg');
      final largo = MediosPublicidad.nombreParaServidor('${'x' * 300}.jpeg');
      expect(largo.length, 100);
      expect(largo.endsWith('.jpg'), isTrue);
    });
  });
}
