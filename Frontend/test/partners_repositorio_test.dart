import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/fotos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/repositorio_partners_supabase.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/errores_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/problema_partners.dart';

const _uid = '11111111-1111-4111-8111-111111111111';
const _local = '33333333-3333-4333-8333-333333333333';
const _acuerdo = '44444444-4444-4444-8444-444444444444';
const _conv = '55555555-5555-4555-8555-555555555555';
const _jornada = '66666666-6666-4666-8666-666666666666';
const _clave = '77777777-7777-4777-8777-777777777777';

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

  /// Recibe la llamada y devuelve el cuerpo JSON; o lanza una
  /// [http.Response] con otro estado con [respuesta].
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
      // Postgrest necesita saber a qué pedido contesta.
      return http.Response.bytes(
        r.bodyBytes,
        r.statusCode,
        headers: r.headers,
        request: pedido,
      );
    }),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  RepositorioPartnersSupabase repositorio() =>
      RepositorioPartnersSupabase(cliente: cliente());

  _Llamada get ultima => llamadas.last;
}

http.Response _json(Object? cuerpo, [int estado = 200]) => http.Response(
  jsonEncode(cuerpo),
  estado,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _acuerdoJson() => {
  'id': _acuerdo,
  'local': {'id': _local, 'nombre': 'Café Altura'},
  'partner_id': _uid,
  'partner_nombre': 'Ana',
  'partner_foto_path': null,
  'inicio': '2026-12-07',
  'fin': null,
  'dias': [1],
  'desde': 8,
  'hasta': 12,
  'pago_diario_bs': 60,
  'estado': 'invitada',
  'estado_visible': 'invitada',
  'creado_en': '2026-12-04T12:00:00+00:00',
  'conversacion_id': _conv,
  'jornada_hoy_id': null,
};

void main() {
  group('RepositorioPartnersSupabase', () {
    test(
      'invitar manda el nombre de la función y las fechas como texto',
      () async {
        final s = _Servidor((_) => _json(_acuerdo));
        final id = await s.repositorio().invitar(
          localId: _local,
          partnerId: _uid,
          // 22:30: en UTC ya sería el día siguiente.
          inicio: DateTime(2026, 12, 7, 22, 30),
          fin: null,
          dias: {3, 1},
          horario: const Intervalo(8, 12),
          pagoDiarioBs: 60,
        );
        expect(id, _acuerdo);
        expect(s.ultima.metodo, 'POST');
        expect(s.ultima.rpc, 'partners_invitar');
        expect(s.ultima.json, {
          'p_local': _local,
          'p_partner': _uid,
          'p_inicio': '2026-12-07',
          'p_fin': null,
          'p_dias': [1, 3],
          'p_desde': 8,
          'p_hasta': 12,
          'p_pago': 60,
        });
      },
    );

    test('invitar con fin manda las dos fechas', () async {
      final s = _Servidor((_) => _json(_acuerdo));
      await s.repositorio().invitar(
        localId: _local,
        partnerId: _uid,
        inicio: DateTime(2026, 12, 7),
        fin: DateTime(2026, 12, 14),
        dias: {1},
        horario: const Intervalo(9, 11),
        pagoDiarioBs: 45.5,
      );
      expect(s.ultima.json['p_fin'], '2026-12-14');
      expect(s.ultima.json['p_pago'], 45.5);
    });

    test(
      'inscribirme manda foto, habilidades por nombre y disponibilidad',
      () async {
        final s = _Servidor(
          (_) => _json({
            'inscrito': true,
            'hoy': '2026-12-04',
            'perfil': null,
            'acuerdos': [],
            'jornada_hoy': null,
          }),
        );
        final estado = await s.repositorio().inscribirme(
          fotoPath: '$_uid/carnet_1.jpg',
          presentacion: 'Hola',
          experiencia: '',
          habilidades: {Habilidad.videos, Habilidad.ventas},
          otras: '',
          pagoDiarioBs: 50,
          disponibilidad: {
            1: [const Intervalo(8, 12)],
            2: [],
          },
        );
        expect(estado.inscrito, isTrue);
        expect(s.ultima.rpc, 'partners_inscribirme');
        expect(s.ultima.json, {
          'p_foto_path': '$_uid/carnet_1.jpg',
          'p_presentacion': 'Hola',
          'p_experiencia': '',
          'p_habilidades': ['ventas', 'videos'],
          'p_otras': '',
          'p_pago': 50,
          'p_disponibilidad': {
            '1': [
              [8, 12],
            ],
          },
        });
      },
    );

    test('registrar venta manda la clave y el método por nombre', () async {
      final s = _Servidor((_) => _json('88888888-8888-4888-8888-888888888888'));
      final id = await s.repositorio().registrarVenta(
        jornadaId: _jornada,
        jornadaProductoId: 'jp1',
        cantidad: 2,
        metodo: MetodoPago.qr,
        clave: _clave,
      );
      expect(id, '88888888-8888-4888-8888-888888888888');
      expect(s.ultima.rpc, 'partners_registrar_venta');
      expect(s.ultima.json, {
        'p_jornada': _jornada,
        'p_jornada_producto': 'jp1',
        'p_cantidad': 2,
        'p_metodo': 'qr',
        'p_clave': _clave,
      });
    });

    test('entregar productos manda product_id y cantidad', () async {
      final s = _Servidor((_) => _json(_jornada));
      final id = await s.repositorio().entregarProductos(_acuerdo, const [
        ItemEntrega(productId: 'p1', cantidad: 3),
        ItemEntrega(productId: 'p2', cantidad: 1),
      ]);
      expect(id, _jornada);
      expect(s.ultima.rpc, 'partners_entregar_productos');
      expect(s.ultima.json, {
        'p_acuerdo': _acuerdo,
        'p_items': [
          {'product_id': 'p1', 'cantidad': 3},
          {'product_id': 'p2', 'cantidad': 1},
        ],
      });
    });

    test('retirar una invitación devuelve el acuerdo', () async {
      final s = _Servidor(
        (_) => _json({..._acuerdoJson(), 'estado': 'cancelada'}),
      );
      final a = await s.repositorio().retirarInvitacion(_acuerdo);
      expect(s.ultima.rpc, 'partners_retirar_invitacion');
      expect(s.ultima.json, {'p_acuerdo': _acuerdo});
      expect(a.estado, EstadoAcuerdo.cancelada);
    });

    test('responder, cancelar y terminar usan su función', () async {
      final s = _Servidor((_) => _json(_acuerdoJson()));
      final r = s.repositorio();
      await r.responder(_acuerdo, acepta: true);
      expect(s.ultima.rpc, 'partners_responder');
      expect(s.ultima.json, {'p_acuerdo': _acuerdo, 'p_acepta': true});
      await r.cancelar(_acuerdo);
      expect(s.ultima.rpc, 'partners_cancelar');
      await r.terminar(_acuerdo);
      expect(s.ultima.rpc, 'partners_terminar');
    });

    test('cerrar jornada, valorar y el historial', () async {
      final s = _Servidor((l) {
        if (l.rpc == 'partners_valorar_jornada') return _json(null, 204);
        if (l.rpc == 'partners_mis_jornadas') return _json([]);
        return _json({
          'id': _jornada,
          'acuerdo_id': _acuerdo,
          'fecha': '2026-12-04',
          'estado': 'cerrada',
          'local': {'id': _local, 'nombre': 'L'},
          'partner': {'id': _uid, 'nombre': 'A'},
          'desde': 8,
          'hasta': 12,
          'productos': [],
          'ventas': [],
          'total_qr': 0,
          'total_efectivo': 0,
          'cierre': {
            'efectivo_esperado': 0,
            'efectivo_contado': 0,
            'qr': 0,
            'devueltas': {},
          },
        });
      });
      final r = s.repositorio();
      final j = await r.cerrarJornada(_jornada, 12.5);
      expect(j.cerrada, isTrue);
      expect(s.ultima.json, {
        'p_jornada': _jornada,
        'p_efectivo_contado': 12.5,
      });

      await r.valorarJornada(_jornada, puntualidad: 5, trato: 4, ventas: 3);
      expect(s.ultima.json, {
        'p_jornada': _jornada,
        'p_puntualidad': 5,
        'p_trato': 4,
        'p_ventas': 3,
      });

      expect(await r.misJornadas(), isEmpty);
      // Sin local: va con p_local nulo (si faltara el nombre, la función no
      // se encontraría).
      expect(s.ultima.json, {'p_local': null, 'p_dias': 30});
      await r.misJornadas(localId: _local, dias: 14);
      expect(s.ultima.json, {'p_local': _local, 'p_dias': 14});
    });

    test('chat: contactar, enviar, leer y marcar leídos', () async {
      final s = _Servidor((l) {
        return switch (l.rpc) {
          'partners_contactar' => _json(_conv),
          'partners_enviar_mensaje' => _json({
            'id': 'm1',
            'autor_id': _uid,
            'autor_nombre': 'Ana',
            'mio': true,
            'cuerpo': 'Hola',
            'creado_en': '2026-12-04T12:00:00+00:00',
            'leido_en': null,
            'acuerdo_id': null,
          }),
          'partners_leer_chat' => _json([]),
          _ => _json(null, 204),
        };
      });
      final r = s.repositorio();
      expect(await r.contactar(_local, _uid), _conv);
      expect(s.ultima.json, {'p_local': _local, 'p_partner': _uid});
      final m = await r.enviarMensaje(_conv, 'Hola');
      expect(m.mio, isTrue);
      expect(s.ultima.json, {'p_conv': _conv, 'p_cuerpo': 'Hola'});
      expect(await r.leerChat(_conv), isEmpty);
      await r.marcarLeidos(_conv);
      expect(s.ultima.rpc, 'partners_marcar_leidos');
    });

    test('las insignias mandan la lista de locales', () async {
      final s = _Servidor((_) => _json([_local]));
      final con = await s.repositorio().localesConPartner([_local, _uid]);
      expect(con, {_local});
      expect(s.ultima.rpc, 'locales_con_partner');
      expect(s.ultima.json, {
        'p_locales': [_local, _uid],
      });
    });

    test('mi estado, darme de baja y reactivar no llevan parámetros', () async {
      final s = _Servidor(
        (_) => _json({
          'inscrito': false,
          'hoy': '2026-12-04',
          'perfil': null,
          'acuerdos': [],
          'jornada_hoy': null,
        }),
      );
      final r = s.repositorio();
      await r.miEstado();
      expect(s.ultima.rpc, 'partners_mi_estado');
      await r.darmeDeBaja();
      expect(s.ultima.rpc, 'partners_darme_de_baja');
      await r.reactivar();
      expect(s.ultima.rpc, 'partners_reactivar');
    });

    test('un error del servidor sale traducible', () async {
      final s = _Servidor(
        (_) => _json({
          'code': '22023',
          'message': 'CHOCA',
          'details': null,
          'hint': null,
        }, 400),
      );
      Object? fallo;
      try {
        await s.repositorio().invitar(
          localId: _local,
          partnerId: _uid,
          inicio: DateTime(2026, 12, 7),
          fin: null,
          dias: {1},
          horario: const Intervalo(8, 12),
          pagoDiarioBs: 60,
        );
      } catch (e) {
        fallo = e;
      }
      expect(fallo, isA<PostgrestException>());
      expect(traducirErrorPartners(fallo!).problema, ProblemaAcuerdo.choca);
    });

    test(
      'los productos para entregar salen con stock mayor que cero',
      () async {
        final s = _Servidor(
          (_) => _json([
            {
              'id': 'p1',
              'name': 'Salteña',
              'emoji': '🥟',
              'price': 9.5,
              'stock': 4,
            },
          ]),
        );
        final productos = await s.repositorio().productosParaEntregar(_local);
        expect(productos.single.nombre, 'Salteña');
        expect(productos.single.precioBs, 9.5);
        expect(productos.single.stock, 4);
        expect(s.ultima.ruta, '/rest/v1/products');
        expect(s.ultima.metodo, 'GET');
      },
    );
  });

  group('FotosPartners', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

    test(
      'sube reencodada a <uid>/carnet_<millis>.jpg sin reemplazar',
      () async {
        final s = _Servidor((_) => _json({'Key': 'partners/x'}));
        Uint8List? reencodado;
        final fotos = FotosPartners(
          cliente: s.cliente(),
          idDeUsuario: () => _uid,
          reloj: () => DateTime.fromMillisecondsSinceEpoch(1700000000123),
          reencodar: (bytes) async {
            reencodado = bytes;
            return jpeg;
          },
        );
        final ruta = await fotos.subir(Uint8List.fromList([9, 9, 9]));
        expect(ruta, '$_uid/carnet_1700000000123.jpg');
        expect(reencodado, [9, 9, 9]);
        expect(s.ultima.metodo, 'POST');
        expect(s.ultima.ruta, '/storage/v1/object/partners/$ruta');
        expect(s.ultima.cabeceras['x-upsert'], 'false');
        // Es multipart: el tipo de la foto va dentro de la parte del archivo.
        expect(
          s.ultima.cuerpo.toLowerCase(),
          contains('content-type: image/jpeg'),
        );
      },
    );

    test(
      'más de 5 MB o una imagen ilegible: "Vuelve a elegir la foto"',
      () async {
        final s = _Servidor((_) => _json({'Key': 'x'}));
        final grande = FotosPartners(
          cliente: s.cliente(),
          idDeUsuario: () => _uid,
          reencodar: (_) async => Uint8List(FotosPartners.maximoBytes + 1),
        );
        final rota = FotosPartners(
          cliente: s.cliente(),
          idDeUsuario: () => _uid,
          reencodar: (_) async => throw StateError('no es una imagen'),
        );
        for (final f in [grande, rota]) {
          await expectLater(
            f.subir(Uint8List(3)),
            throwsA(
              isA<FalloPartners>().having(
                (e) => e.problema,
                'problema',
                ProblemaAcuerdo.fotoInvalida,
              ),
            ),
          );
        }
        // Nada se subió.
        expect(s.llamadas, isEmpty);
      },
    );

    test('sin sesión no sube', () async {
      final s = _Servidor((_) => _json({}));
      final fotos = FotosPartners(
        cliente: s.cliente(),
        idDeUsuario: () => null,
        reencodar: (b) async => b,
      );
      await expectLater(fotos.subir(jpeg), throwsA(isA<FalloPartners>()));
    });

    test(
      'firma en lote, guarda por ruta y renueva antes de que venza',
      () async {
        var ahora = DateTime(2026, 12, 4, 10);
        var firmas = 0;
        final s = _Servidor((l) {
          firmas++;
          final rutas = (l.json['paths'] as List).cast<String>();
          return _json([
            for (final r in rutas)
              {
                'path': r,
                'signedURL': '/object/sign/partners/$r?token=t$firmas',
              },
          ]);
        });
        final fotos = FotosPartners(
          cliente: s.cliente(),
          idDeUsuario: () => _uid,
          reloj: () => ahora,
        );

        final primera = await fotos.urls(['a.jpg', 'b.jpg', 'a.jpg', '']);
        expect(primera.keys, {'a.jpg', 'b.jpg'});
        expect(firmas, 1, reason: 'las dos rutas van en una sola llamada');
        expect(s.ultima.ruta, '/storage/v1/object/sign/partners');
        expect(s.ultima.json['expiresIn'], 3600);
        expect(primera['a.jpg'], contains('t1'));

        // Pasan 30 minutos: sigue valiendo, no se vuelve a firmar.
        ahora = ahora.add(const Duration(minutes: 30));
        await fotos.urls(['a.jpg']);
        expect(firmas, 1);

        // Faltan menos de 5 minutos: se renueva solo esa ruta.
        ahora = ahora.add(const Duration(minutes: 27));
        final renovada = await fotos.urls(['a.jpg']);
        expect(firmas, 2);
        expect(renovada['a.jpg'], contains('t2'));
      },
    );

    test('si la firma falla no se lanza nada: la ruta no aparece', () async {
      final s = _Servidor((_) => _json({'message': 'x'}, 500));
      final fotos = FotosPartners(
        cliente: s.cliente(),
        idDeUsuario: () => _uid,
      );
      expect(await fotos.urls(['a.jpg']), isEmpty);
      expect(fotos.urlEnCache('a.jpg'), isNull);
    });

    test('limpiar olvida lo firmado', () async {
      final s = _Servidor((l) {
        final rutas = (l.json['paths'] as List).cast<String>();
        return _json([
          for (final r in rutas)
            {'path': r, 'signedURL': '/object/sign/partners/$r?token=t'},
        ]);
      });
      final fotos = FotosPartners(
        cliente: s.cliente(),
        idDeUsuario: () => _uid,
      );
      await fotos.urls(['a.jpg']);
      expect(fotos.urlEnCache('a.jpg'), isNotNull);
      fotos.limpiar();
      expect(fotos.urlEnCache('a.jpg'), isNull);
    });

    test('borrar es limpieza: un fallo no se lanza', () async {
      final s = _Servidor((_) => _json({'message': 'x'}, 500));
      final fotos = FotosPartners(
        cliente: s.cliente(),
        idDeUsuario: () => _uid,
      );
      await fotos.borrar('$_uid/carnet_1.jpg');
      await fotos.borrar(null);
      expect(s.llamadas, hasLength(1));
    });
  });
}
