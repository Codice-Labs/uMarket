import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/datos/json_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/fecha_la_paz.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/modelos_servidor_partners.dart';

const _uid = '11111111-1111-4111-8111-111111111111';
const _otro = '22222222-2222-4222-8222-222222222222';
const _local = '33333333-3333-4333-8333-333333333333';
const _acuerdo = '44444444-4444-4444-8444-444444444444';
const _conv = '55555555-5555-4555-8555-555555555555';
const _jornada = '66666666-6666-4666-8666-666666666666';

Map<String, dynamic> _acuerdoJson({
  String estado = 'aceptada',
  String estadoVisible = 'aceptada',
  String? fin,
}) => {
  'id': _acuerdo,
  'local': {'id': _local, 'nombre': 'Café Altura'},
  'partner_id': _uid,
  'partner_nombre': 'Ana Rojas',
  'partner_foto_path': '$_uid/carnet_1.jpg',
  'inicio': '2026-12-07',
  'fin': fin,
  'dias': [1, 2],
  'desde': 8,
  'hasta': 12,
  'pago_diario_bs': 60,
  'estado': estado,
  'estado_visible': estadoVisible,
  'creado_en': '2026-12-04T12:30:00.123456+00:00',
  'conversacion_id': _conv,
  'jornada_hoy_id': null,
};

Map<String, dynamic> _perfilJson({bool conReputacion = false}) => {
  'id': _uid,
  'nombre': 'Ana Rojas',
  'carrera': null,
  'foto_path': '$_uid/carnet_1.jpg',
  'presentacion': 'Me gusta vender.',
  'experiencia': '',
  'habilidades': ['ventas', 'redes', 'inventada'],
  'otras_habilidades': '',
  'pago_diario_bs': 60.5,
  'disponibilidad': {
    '1': [
      [8, 12],
      [15, 18],
    ],
    '3': [
      [8, 12],
    ],
  },
  'libres': [
    {
      'fecha': '2026-12-04',
      'tramos': [
        [8, 12],
      ],
    },
    {'fecha': '2026-12-05', 'tramos': []},
  ],
  'horas_libres_semana': 4,
  if (conReputacion) ...{
    'jornadas': 23,
    'valoraciones': {
      'puntualidad': 4.9,
      'trato': 4.8,
      'ventas': 5,
      'cantidad': 19,
    },
  },
};

void main() {
  group('fechas', () {
    test('una fecha se envía como YYYY-MM-DD, sin pasar por UTC', () {
      expect(FechaLaPaz.paraServidor(DateTime(2026, 12, 3)), '2026-12-03');
      expect(FechaLaPaz.paraServidor(DateTime(2026, 1, 9)), '2026-01-09');
      // A las 23:30 el día sigue siendo el mismo, aunque en UTC ya sea otro.
      expect(
        FechaLaPaz.paraServidor(DateTime(2026, 12, 3, 23, 30)),
        '2026-12-03',
      );
    });

    test('a las 03:30Z del 4/12 hoy en La Paz es el 3', () {
      expect(
        FechaLaPaz.hoy(DateTime.utc(2026, 12, 4, 3, 30)),
        DateTime(2026, 12, 3),
      );
      expect(
        FechaLaPaz.hoy(DateTime.utc(2026, 12, 4, 4, 0)),
        DateTime(2026, 12, 4),
      );
    });

    test('un date del servidor es un día sin hora', () {
      expect(FechaLaPaz.desdeServidor('2026-12-03'), DateTime(2026, 12, 3));
    });

    test('un timestamptz se lee como un instante', () {
      final t = FechaLaPaz.momento('2026-12-04T03:30:00+00:00');
      expect(t.toUtc(), DateTime.utc(2026, 12, 4, 3, 30));
      expect(t.isUtc, isFalse);
    });
  });

  group('disponibilidad', () {
    test('va y vuelve con la forma {"1": [[8,12]]}', () {
      final d = JsonPartners.disponibilidadDesdeJson({
        '1': [
          [8, 12],
          [15, 18],
        ],
        '2': [],
      });
      expect(d.keys, [1]);
      expect(d[1], const [Intervalo(8, 12), Intervalo(15, 18)]);
      expect(JsonPartners.disponibilidadAJson(d), {
        '1': [
          [8, 12],
          [15, 18],
        ],
      });
    });
  });

  group('acuerdo', () {
    test('lee todas las claves y las fechas como días', () {
      final a = JsonPartners.acuerdoDesdeJson(_acuerdoJson());
      expect(a.id, _acuerdo);
      expect(a.local.nombre, 'Café Altura');
      expect(a.partnerId, _uid);
      expect(a.inicio, DateTime(2026, 12, 7));
      expect(a.fin, isNull);
      expect(a.esSemanal, isTrue);
      expect(a.dias, {1, 2});
      expect(a.horario, const Intervalo(8, 12));
      expect(a.pagoDiarioBs, 60);
      expect(a.estado, EstadoAcuerdo.aceptada);
      expect(a.estadoVisible, EstadoAcuerdo.aceptada);
      expect(a.conversacionId, _conv);
      expect(a.jornadaHoyId, isNull);
      expect(a.partnerFotoPath, '$_uid/carnet_1.jpg');
      expect(a.creadoEn, isNotNull);
    });

    test('una invitación vencida se ve cancelada aunque siga invitada', () {
      final a = JsonPartners.acuerdoDesdeJson(
        _acuerdoJson(estado: 'invitada', estadoVisible: 'cancelada'),
      );
      expect(a.estado, EstadoAcuerdo.invitada);
      expect(a.estadoVisible, EstadoAcuerdo.cancelada);
    });

    test('con fin deja de ser semanal', () {
      final a = JsonPartners.acuerdoDesdeJson(_acuerdoJson(fin: '2026-12-08'));
      expect(a.fin, DateTime(2026, 12, 8));
      expect(a.esSemanal, isFalse);
    });

    test('cambiar el estado borra el estado visible que ya no vale', () {
      final a = JsonPartners.acuerdoDesdeJson(_acuerdoJson());
      final c = a.con(EstadoAcuerdo.cancelada);
      expect(c.estadoVisible, isNull);
      expect(c.conversacionId, _conv);
    });
  });

  group('perfil', () {
    test('de un local: con jornadas y valoraciones', () {
      final p = JsonPartners.perfilDesdeJson(_perfilJson(conReputacion: true));
      expect(p.id, _uid);
      expect(p.carrera, isEmpty);
      expect(p.foto.ruta, '$_uid/carnet_1.jpg');
      expect(p.foto.esDemo, isFalse);
      // La habilidad desconocida se ignora.
      expect(p.habilidades, {Habilidad.ventas, Habilidad.redes});
      expect(p.pagoDiarioBs, 60.5);
      expect(p.jornadas, 23);
      expect(p.valoraciones?.cantidad, 19);
      expect(p.valoraciones?.ventas, 5);
      expect(p.activo, isTrue);
      expect(p.horasLibresSemana, 4);
      expect(p.libres, hasLength(2));
      expect(p.libres!.first.$1, DateTime(2026, 12, 4));
      expect(p.libres!.first.$2, const [Intervalo(8, 12)]);
      expect(p.libres!.last.$2, isEmpty);
    });

    test('sin reputación: ni jornadas ni valoraciones', () {
      final p = JsonPartners.perfilDesdeJson(_perfilJson());
      expect(p.jornadas, 0);
      expect(p.valoraciones, isNull);
    });

    test('con() conserva lo del servidor', () {
      final p = JsonPartners.perfilDesdeJson(_perfilJson());
      final c = p.con(disponibilidad: const {});
      expect(c.libres, p.libres);
      expect(c.horasLibresSemana, 4);
      expect(c.activo, isTrue);
    });
  });

  group('mi estado', () {
    test('inscrito: perfil, acuerdos y jornada de hoy', () {
      final e = JsonPartners.estadoPartnerDesdeJson({
        'inscrito': true,
        'hoy': '2026-12-03',
        'perfil': {..._perfilJson(), 'activo': true},
        'acuerdos': [_acuerdoJson()],
        'jornada_hoy': {'acuerdo_id': _acuerdo, 'jornada_id': null},
      });
      expect(e.inscrito, isTrue);
      expect(e.deBaja, isFalse);
      expect(e.hoy, DateTime(2026, 12, 3));
      expect(e.perfil?.id, _uid);
      expect(e.acuerdos, hasLength(1));
      expect(e.jornadaHoy?.acuerdoId, _acuerdo);
      expect(e.jornadaHoy?.jornadaId, isNull);
    });

    test('sin inscribir: el perfil llega nulo', () {
      final e = JsonPartners.estadoPartnerDesdeJson({
        'inscrito': false,
        'hoy': '2026-12-03',
        'perfil': null,
        'acuerdos': [],
        'jornada_hoy': null,
      });
      expect(e.inscrito, isFalse);
      expect(e.perfil, isNull);
      expect(e.deBaja, isFalse);
      expect(e.acuerdos, isEmpty);
      expect(e.jornadaHoy, isNull);
    });

    test('de baja: el perfil sigue y dice que no está activo', () {
      final e = JsonPartners.estadoPartnerDesdeJson({
        'inscrito': false,
        'hoy': '2026-12-03',
        'perfil': {..._perfilJson(), 'activo': false},
        'acuerdos': [],
        'jornada_hoy': null,
      });
      expect(e.deBaja, isTrue);
      expect(e.perfil?.activo, isFalse);
    });
  });

  group('chat', () {
    test('un mensaje trae si es mío y si es una invitación', () {
      final m = JsonPartners.mensajeDesdeJson({
        'id': _conv,
        'autor_id': _otro,
        'autor_nombre': 'Café Altura',
        'mio': false,
        'cuerpo': 'Invitación a colaborar',
        'creado_en': '2026-12-04T12:00:00+00:00',
        'leido_en': null,
        'acuerdo_id': _acuerdo,
      });
      expect(m.mio, isFalse);
      expect(m.acuerdoId, _acuerdo);
      expect(m.leidoEn, isNull);
      expect(m.creadoEn.toUtc(), DateTime.utc(2026, 12, 4, 12));
    });

    test('la bandeja trae el último mensaje y los sin leer', () {
      final c = JsonPartners.conversacionDesdeJson({
        'id': _conv,
        'local': {'id': _local, 'nombre': 'Café Altura'},
        'partner': {'id': _uid, 'nombre': 'Ana', 'foto_path': '$_uid/a.jpg'},
        'ultimo_mensaje_en': '2026-12-04T12:00:00+00:00',
        'ultimo_cuerpo': 'Hola',
        'sin_leer': 3,
      });
      expect(c.local.id, _local);
      expect(c.partnerId, _uid);
      expect(c.partnerFotoPath, '$_uid/a.jpg');
      expect(c.ultimoCuerpo, 'Hola');
      expect(c.sinLeer, 3);
    });

    test('los sin leer vienen por conversación', () {
      expect(
        JsonPartners.sinLeerDesdeJson([
          {
            'conversacion_id': _conv,
            'local_id': _local,
            'partner_id': _uid,
            'sin_leer': 2,
          },
        ]),
        {_conv: 2},
      );
    });
  });

  group('jornada', () {
    Map<String, dynamic> base({String estado = 'abierta', Object? cierre}) => {
      'id': _jornada,
      'acuerdo_id': _acuerdo,
      'fecha': '2026-12-03',
      'estado': estado,
      'local': {'id': _local, 'nombre': 'Café Altura'},
      'partner': {'id': _uid, 'nombre': 'Ana Rojas'},
      'desde': 8,
      'hasta': 12,
      'productos': [
        {
          'id': 'jp1',
          'product_id': 'p1',
          'nombre': 'Salteña',
          'emoji': '🥟',
          'precio_bs': 9.5,
          'entregadas': 10,
          'vendidas': 3,
          'quedan': 7,
        },
      ],
      'ventas': [
        {
          'id': 'v1',
          'jornada_producto_id': 'jp1',
          'producto': 'Salteña',
          'cantidad': 2,
          'total_bs': 19,
          'metodo': 'qr',
          'hora': '2026-12-03T13:00:00+00:00',
        },
        {
          'id': 'v2',
          'jornada_producto_id': null,
          'producto': 'Brownie',
          'cantidad': 1,
          'total_bs': 8,
          'metodo': 'efectivo',
          'hora': '2026-12-03T13:10:00+00:00',
        },
      ],
      'total_qr': 19,
      'total_efectivo': 8,
      'cierre': cierre,
      'valorada': false,
    };

    test('abierta: productos, ventas (una sin producto) y totales', () {
      final j = JsonPartners.jornadaDesdeJson(base());
      expect(j.abierta, isTrue);
      expect(j.cerrada, isFalse);
      expect(j.fecha, DateTime(2026, 12, 3));
      expect(j.horario, const Intervalo(8, 12));
      expect(j.productos.single.id, 'jp1');
      expect(j.productos.single.productId, 'p1');
      expect(j.productos.single.precioBs, 9.5);
      expect(j.ventas, hasLength(2));
      expect(j.ventas.first.productoId, 'jp1');
      expect(j.ventas.first.metodo, MetodoPago.qr);
      expect(j.ventas.last.productoId, isNull);
      expect(j.ventas.last.productoNombre, 'Brownie');
      expect(j.totalQrBs, 19);
      expect(j.totalEfectivoBs, 8);
      expect(j.cierre, isNull);
      expect(j.valorada, isFalse);
    });

    test('cerrada: el cierre trae lo devuelto por fila de jornada', () {
      final j = JsonPartners.jornadaDesdeJson(
        base(
          estado: 'cerrada',
          cierre: {
            'efectivo_esperado': 8,
            'efectivo_contado': 7.5,
            'qr': 19,
            'diferencia': -0.5,
            'autocerrada': false,
            'cerrada_en': '2026-12-03T16:00:00+00:00',
            'devueltas': {'jp1': 7},
          },
        ),
      );
      final c = j.cierre!;
      expect(j.cerrada, isTrue);
      expect(c.efectivoEsperadoBs, 8);
      expect(c.efectivoContadoBs, 7.5);
      expect(c.diferenciaBs, -0.5);
      expect(c.qrBs, 19);
      expect(c.devueltas, {'jp1': 7});
      expect(c.autocerrada, isFalse);
    });

    test('autocerrada: nadie contó el efectivo', () {
      final j = JsonPartners.jornadaDesdeJson(
        base(
          estado: 'cerrada',
          cierre: {
            'efectivo_esperado': 8,
            'efectivo_contado': null,
            'qr': 19,
            'diferencia': null,
            'autocerrada': true,
            'cerrada_en': '2026-12-04T04:05:00+00:00',
            'devueltas': {'jp1': 7},
          },
        ),
      );
      expect(j.cierre!.autocerrada, isTrue);
      expect(j.cierre!.diferenciaBs, 0);
    });

    test('el Partner no recibe "valorada"', () {
      final sin = base()..remove('valorada');
      expect(JsonPartners.jornadaDesdeJson(sin).valorada, isNull);
    });

    test('los items de entrega van como product_id y cantidad', () {
      expect(
        JsonPartners.itemsAJson(const [
          ItemEntrega(productId: 'p1', cantidad: 3),
        ]),
        [
          {'product_id': 'p1', 'cantidad': 3},
        ],
      );
    });
  });

  group('historial de jornadas', () {
    Map<String, dynamic> fila({bool dueno = true, bool auto = false}) => {
      'jornada_id': _jornada,
      'acuerdo_id': _acuerdo,
      'fecha': '2026-12-02',
      'estado': 'cerrada',
      'local': {'id': _local, 'nombre': 'Café Altura'},
      'partner': {'id': _uid, 'nombre': 'Ana', 'foto_path': null},
      'ventas_bs': 27,
      'qr_bs': 19,
      'efectivo_esperado': 8,
      'efectivo_contado': auto ? null : 8,
      'diferencia': auto ? null : 0,
      'autocerrada': auto,
      if (dueno) ...{'valorable': true, 'valorada': false},
    };

    test('el dueño ve si puede valorar', () {
      final r = JsonPartners.resumenesJornadaDesdeJson([fila()]).single;
      expect(r.fecha, DateTime(2026, 12, 2));
      expect(r.cerrada, isTrue);
      expect(r.ventasBs, 27);
      expect(r.efectivoContadoBs, 8);
      expect(r.diferenciaBs, 0);
      expect(r.valorable, isTrue);
      expect(r.valorada, isFalse);
      expect(r.partnerFotoPath, isNull);
    });

    test('el Partner no recibe nada de valoraciones', () {
      final r = JsonPartners.resumenesJornadaDesdeJson([
        fila(dueno: false),
      ]).single;
      expect(r.valorable, isNull);
      expect(r.valorada, isNull);
    });

    test('autocerrada: sin efectivo contado ni diferencia', () {
      final r = JsonPartners.resumenesJornadaDesdeJson([
        fila(auto: true),
      ]).single;
      expect(r.autocerrada, isTrue);
      expect(r.efectivoContadoBs, isNull);
      expect(r.diferenciaBs, isNull);
    });
  });

  group('insignias', () {
    test('locales_con_partner: lista de textos o de filas', () {
      expect(JsonPartners.localesDesdeJson([_local, _otro]), {_local, _otro});
      expect(
        JsonPartners.localesDesdeJson([
          {'locales_con_partner': _local},
        ]),
        {_local},
      );
      expect(JsonPartners.localesDesdeJson(null), isEmpty);
    });
  });
}
