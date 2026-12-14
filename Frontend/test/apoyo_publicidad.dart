// Lo que comparten las pruebas de Publicidad con el servidor: las formas del
// jsonb copiadas de `20261203130500_publicidad.sql`.

const uidPub = '11111111-1111-4111-8111-111111111111';
const localPub = '33333333-3333-4333-8333-333333333333';
const campanaPub = '88888888-8888-4888-8888-888888888888';
const productoPub = '99999999-9999-4999-8999-999999999999';
const clavePub = '77777777-7777-4777-8777-777777777777';

String urlPub(String ruta) => 'https://ejemplo.supabase.co/anuncios/$ruta';

/// Lo que devuelve `publicidad_campana_json` (sección 6).
Map<String, dynamic> campanaJson({
  String id = campanaPub,
  Map<String, dynamic>? destino,
  List<int> franjas = const [11, 13],
  bool pausada = false,
  Object? costo = 12,
  Object? ventas = 414,
  String dia = '2026-12-07',
  String estado = 'esperando',
  String nombre = 'Brownies del recreo',
}) => {
  'id': id,
  'local_id': localPub,
  'nombre': nombre,
  'medio': {
    'path': '$uidPub/anuncio_1765000000000.jpg',
    'tipo': 'foto',
    'nombre': 'brownies.jpg',
  },
  'anunciado': 'Brownies',
  'clasificacion': {'categoria': 'postres', 'subcategoria': 'Repostería'},
  'destino':
      destino ??
      {
        'tipo': 'local',
        'enlace': null,
        'producto': null,
        'producto_borrado': false,
      },
  'dia': dia,
  'franjas': franjas,
  'costo': costo,
  'pausada': pausada,
  'estado': estado,
  'formato': 'directa',
  'detalles': <String, dynamic>{},
  'resultados': {
    'veces_mostrada': 1840,
    'toques': 152,
    'pedidos': 23,
    'ventas_bs': ventas,
  },
  'creada_en': '2026-12-07T12:00:00+00:00',
};

/// Los puntajes de Repostería, de las 7 a las 21 (la curva sembrada).
const _reposteria = <(int, double, String)>[
  (7, 0.0351, 'el recreo de la mañana'),
  (8, 0.2597, 'el recreo de la mañana'),
  (9, 0.7060, 'el recreo de la mañana'),
  (10, 0.7060, 'el recreo de la mañana'),
  (11, 0.2598, 'el recreo de la mañana'),
  (12, 0.0368, 'muchas personas mirando'),
  (13, 0.0186, 'muchas personas mirando'),
  (14, 0.1007, 'muchas personas mirando'),
  (15, 0.3604, 'el antojo de la tarde'),
  (16, 0.7748, 'el antojo de la tarde'),
  (17, 1.0000, 'el antojo de la tarde'),
  (18, 0.7748, 'el antojo de la tarde'),
  (19, 0.3604, 'el antojo de la tarde'),
  (20, 0.1007, 'el antojo de la tarde'),
  (21, 0.0169, 'el antojo de la tarde'),
];

/// Lo que devuelve `publicidad_catalogo()` (sección 7).
Map<String, dynamic> catalogoJson({int cierre = 22, int horaExtra = 4}) => {
  'config': {
    'hora_apertura': 7,
    'hora_cierre': cierre,
    'lugares_por_hora': 4,
    'max_por_local_por_hora': 1,
    'creditos_bienvenida': 150,
  },
  'categorias': [
    {
      'id': 'comida',
      'nombre': 'Comida',
      'subcategorias': ['Desayuno', 'Almuerzo', 'Snacks'],
    },
    {
      'id': 'postres',
      'nombre': 'Postres',
      'subcategorias': ['Repostería', 'Helados'],
    },
  ],
  'curvas': [
    {
      'categoria': 'postres',
      'subcategoria': 'Repostería',
      'horas': [
        for (final (h, p, m) in _reposteria)
          {
            'hora': h,
            // numeric(7,4): a veces llega como texto.
            'puntaje': h == 17 ? '1.0000' : p,
            'motivo': m,
          },
      ],
    },
  ],
  'tarifas': {
    'directa': {
      'tabla': [
        for (final (h, c) in [
          (1, 7),
          (2, 12),
          (3, 15),
          (4, 19),
          (5, 23),
          (6, 26),
        ])
          {'horas': h, 'creditos': c},
      ],
      'por_hora_extra': horaExtra,
    },
  },
  'paquetes': [
    {'creditos': 50, 'precio_bs': 20, 'regalo': 0, 'recomendado': false},
    {'creditos': 120, 'precio_bs': '45.00', 'regalo': 10, 'recomendado': true},
  ],
  'formatos': [
    {'id': 'directa', 'nombre': 'Promoción directa', 'activo': true},
  ],
};

/// Lo que devuelve `publicidad_estado(p_local)` (sección 7). [ahora] es el
/// instante del servidor.
Map<String, dynamic> estadoJson({
  String ahora = '2026-12-07T14:00:00+00:00', // 10:00 en La Paz
  Object? saldo = 150,
  List<int> horasLlenas = const [],
  List<int> horasDelLocal = const [],
  List<Map<String, dynamic>>? campanas,
  List<Map<String, dynamic>>? movimientos,
  String hoy = '2026-12-07',
  // Las tres claves de "programar para mañana" (migración 20261214120000):
  // solo van si se da [manana].
  String? manana,
  List<int> horasLlenasManana = const [],
  List<int> horasDelLocalManana = const [],
}) => {
  'ahora': ahora,
  'hoy': hoy,
  'saldo': saldo,
  'horas_llenas': horasLlenas,
  'horas_del_local': horasDelLocal,
  'inventario': [
    {'id': productoPub, 'nombre': 'Brownie con nuez', 'emoji': '🍫'},
  ],
  'campanas': campanas ?? <Map<String, dynamic>>[],
  'movimientos':
      movimientos ??
      [
        {
          'tipo': 'bienvenida',
          'concepto': 'Créditos de bienvenida',
          'cantidad': 150,
          'fecha': '2026-12-07T13:00:00+00:00',
        },
      ],
  if (manana != null) ...{
    'manana': manana,
    'horas_llenas_manana': horasLlenasManana,
    'horas_del_local_manana': horasDelLocalManana,
  },
};
