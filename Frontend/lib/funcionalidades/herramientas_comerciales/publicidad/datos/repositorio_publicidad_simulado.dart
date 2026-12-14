import 'dart:math' as math;

import '../modelos/modelos_publicidad.dart';
import 'repositorio_publicidad.dart';

/// Datos de ejemplo: no toca Supabase, no cobra y no aprende nada. Las
/// curvas de Smart Timing están escritas a mano para que la vista previa
/// sea creíble; no son un modelo.
class RepositorioPublicidadSimulado implements RepositorioPublicidad {
  RepositorioPublicidadSimulado({
    this.demora = const Duration(milliseconds: 400),
    DateTime Function()? reloj,
  }) : _reloj = reloj ?? DateTime.now;

  final Duration demora;
  final DateTime Function() _reloj;

  @override
  bool get esSimulado => true;

  @override
  DateTime ahora() => _reloj();

  /// Horario del local en la vista previa.
  static const apertura = 7;
  static const cierre = 22;

  /// Horas en que el espacio publicitario ya se vendió entero.
  static const horasLlenas = {12, 13};

  // ------------------------------------------------------------ Catálogo

  static const _categorias = [
    CategoriaAnuncio(
      id: 'comida',
      nombre: 'Comida',
      subcategorias: ['Desayuno', 'Almuerzo', 'Snacks'],
    ),
    CategoriaAnuncio(
      id: 'bebidas',
      nombre: 'Bebidas',
      subcategorias: ['Café', 'Jugos', 'Refrescos'],
    ),
    CategoriaAnuncio(
      id: 'postres',
      nombre: 'Postres',
      subcategorias: ['Repostería', 'Helados'],
    ),
    CategoriaAnuncio(
      id: 'tecnologia',
      nombre: 'Tecnología',
      subcategorias: ['Celulares', 'Accesorios'],
    ),
    CategoriaAnuncio(
      id: 'servicios',
      nombre: 'Servicios',
      subcategorias: ['Tutorías', 'Impresiones', 'Diseño'],
    ),
    CategoriaAnuncio(
      id: 'ropa',
      nombre: 'Ropa y accesorios',
      subcategorias: ['Ropa', 'Accesorios'],
    ),
  ];

  @override
  List<CategoriaAnuncio> categorias() => _categorias;

  /// Palabra → clasificación. Lo primero que coincide gana.
  static const _palabras = <(String, Clasificacion)>[
    ('brownie', Clasificacion('postres', 'Repostería')),
    ('galleta', Clasificacion('postres', 'Repostería')),
    ('torta', Clasificacion('postres', 'Repostería')),
    ('helado', Clasificacion('postres', 'Helados')),
    ('salteña', Clasificacion('comida', 'Snacks')),
    ('empanada', Clasificacion('comida', 'Snacks')),
    ('hamburguesa', Clasificacion('comida', 'Almuerzo')),
    ('almuerzo', Clasificacion('comida', 'Almuerzo')),
    ('menú', Clasificacion('comida', 'Almuerzo')),
    ('desayuno', Clasificacion('comida', 'Desayuno')),
    ('café', Clasificacion('bebidas', 'Café')),
    ('cafe', Clasificacion('bebidas', 'Café')),
    ('jugo', Clasificacion('bebidas', 'Jugos')),
    ('refresco', Clasificacion('bebidas', 'Refrescos')),
    ('celular', Clasificacion('tecnologia', 'Celulares')),
    ('audífono', Clasificacion('tecnologia', 'Accesorios')),
    ('cargador', Clasificacion('tecnologia', 'Accesorios')),
    ('tutoría', Clasificacion('servicios', 'Tutorías')),
    ('tutoria', Clasificacion('servicios', 'Tutorías')),
    ('clase', Clasificacion('servicios', 'Tutorías')),
    ('impresi', Clasificacion('servicios', 'Impresiones')),
    ('polera', Clasificacion('ropa', 'Ropa')),
    ('ropa', Clasificacion('ropa', 'Ropa')),
  ];

  static const _sugerencias = [
    'Brownies',
    'Galletas',
    'Salteñas de pollo',
    'Empanadas de queso',
    'Hamburguesas',
    'Almuerzo del día',
    'Café americano',
    'Jugo de naranja',
    'Helados',
    'Celulares',
    'Cargadores y audífonos',
    'Tutorías de Cálculo',
    'Impresiones',
    'Poleras',
  ];

  @override
  List<String> sugerencias(String texto) {
    final t = texto.trim().toLowerCase();
    if (t.isEmpty) return const [];
    return [
      for (final s in _sugerencias)
        if (s.toLowerCase().contains(t)) s,
    ].take(5).toList();
  }

  @override
  Clasificacion clasificar(String texto) {
    final t = texto.toLowerCase();
    for (final (palabra, c) in _palabras) {
      if (t.contains(palabra)) return c;
    }
    return const Clasificacion('comida', 'Snacks');
  }

  @override
  List<ProductoInventario> inventario() => const [
    ProductoInventario(
      id: 'p1',
      nombre: 'Salteña de pollo',
      emoji: '🥟',
      horaApertura: 8,
      horaCierre: 13,
    ),
    ProductoInventario(id: 'p2', nombre: 'Menú del día', emoji: '🍛'),
    ProductoInventario(id: 'p3', nombre: 'Café americano', emoji: '☕'),
    ProductoInventario(
      id: 'p4',
      nombre: 'Brownie',
      emoji: '🍫',
      horaApertura: 10,
      horaCierre: 20,
    ),
  ];

  @override
  List<PaqueteCreditos> paquetes() => const [
    PaqueteCreditos(creditos: 50, precioBs: 20),
    PaqueteCreditos(creditos: 120, precioBs: 45, regalo: 10, recomendado: true),
    PaqueteCreditos(creditos: 280, precioBs: 99, regalo: 30),
  ];

  // ------------------------------------------------------------ Horas

  @override
  DateTime manana() {
    final t = ahora();
    return DateTime(t.year, t.month, t.day + 1);
  }

  /// Mañana vale todo el horario del local y del producto: la simulación no
  /// tiene lugares llenos de mañana (el controlador resta lo ya contratado).
  @override
  List<int> horasLibresEn(DiaCampana dia, {ProductoInventario? producto}) {
    if (dia == DiaCampana.hoy) return horasLibresHoy(producto: producto);
    final desde = math.max(apertura, producto?.horaApertura ?? apertura);
    final hasta = math.min(cierre, producto?.horaCierre ?? cierre);
    return [for (var h = desde; h < hasta; h++) h];
  }

  @override
  List<int> horasLibresHoy({ProductoInventario? producto}) {
    final t = ahora();
    final desde = math.max(apertura, producto?.horaApertura ?? apertura);
    final hasta = math.min(cierre, producto?.horaCierre ?? cierre);
    return [
      for (var h = desde; h < hasta; h++)
        // Solo horas que todavía no empezaron.
        if (h > t.hour && !horasLlenas.contains(h)) h,
    ];
  }

  @override
  List<FranjaHoraria> mejoresHoras({
    required Clasificacion clasificacion,
    required List<int> libres,
    required int cantidad,
  }) {
    if (libres.isEmpty || cantidad <= 0) return const [];
    final puntajes = {for (final h in libres) h: _curva(clasificacion, h)};
    final maximo = puntajes.values.reduce(math.max);
    final mejores = [...libres]
      ..sort((a, b) => puntajes[b]!.compareTo(puntajes[a]!));
    return [
      for (final h in mejores.take(cantidad))
        FranjaHoraria(
          hora: h,
          puntaje: maximo == 0 ? 0 : puntajes[h]! / maximo,
          motivo: _motivo(clasificacion, h),
        ),
    ]..sort((a, b) => a.hora.compareTo(b.hora));
  }

  /// Cuánta gente mira cada cosa a cada hora del día.
  static double _curva(Clasificacion c, int hora) {
    double pico(double centro, double ancho) =>
        math.exp(-math.pow(hora - centro, 2) / (2 * ancho * ancho));
    return switch ((c.categoriaId, c.subcategoria)) {
      ('comida', 'Desayuno') => pico(8, 1.2) + .3 * pico(10, 1),
      ('comida', 'Almuerzo') => pico(12.2, 1.1) + .25 * pico(19.5, 1),
      ('comida', _) => .8 * pico(11, 1.5) + .7 * pico(17, 1.5),
      ('bebidas', 'Café') => pico(8.5, 1.3) + .7 * pico(15.5, 1.2),
      ('bebidas', _) => .7 * pico(12, 2) + pico(16, 1.5),
      ('postres', _) => .8 * pico(9.5, 1) + pico(17, 1.4),
      ('tecnologia', _) => .6 * pico(13, 2) + pico(19, 1.8),
      ('servicios', 'Tutorías') => pico(19, 1.6) + .5 * pico(10, 1.5),
      ('servicios', _) => pico(10, 1.8) + .6 * pico(15, 1.5),
      ('ropa', _) => .6 * pico(13, 2) + pico(19, 1.8),
      _ => .7 * pico(12, 2.5) + .5 * pico(18, 2),
    };
  }

  static String _motivo(Clasificacion c, int hora) =>
      switch ((c.categoriaId, c.subcategoria)) {
        ('comida', 'Desayuno') when hora <= 10 => 'antes de la primera clase',
        ('comida', _) when hora >= 11 && hora <= 14 => 'la salida del mediodía',
        ('bebidas', 'Café') when hora <= 10 => 'el café antes de clases',
        ('postres', _) when hora <= 11 => 'el recreo de la mañana',
        ('postres', _) when hora >= 15 => 'el antojo de la tarde',
        ('servicios', 'Tutorías') when hora >= 18 => 'la hora de estudiar',
        (_, _) when hora >= 18 => 'la salida de la U',
        _ => 'muchas personas mirando',
      };

  // ------------------------------------------------------------ Estado

  @override
  Future<EstadoPublicidad> cargar() async {
    if (demora > Duration.zero) await Future<void>.delayed(demora);
    final t = ahora();
    final hoy = DateTime(t.year, t.month, t.day);
    final ayer = hoy.subtract(const Duration(days: 1));
    // Horas válidas de hoy relativas a la hora actual.
    List<int> horas(List<int> desplazamientos) => [
      for (final d in desplazamientos)
        if (t.hour + d >= 0 && t.hour + d <= 23) t.hour + d,
    ];
    const saltenas = ContenidoAnuncio(
      nombreArchivo: 'salteñas.jpg',
      asset: 'assets/images/banners/comida-buho.jpg',
    );
    const campus = ContenidoAnuncio(
      nombreArchivo: 'promo-campus.jpg',
      asset: 'assets/images/banners/campus-buhos.jpg',
    );
    const deporte = ContenidoAnuncio(
      nombreArchivo: 'video-torneo.mp4',
      asset: 'assets/images/banners/deportes-buho.jpg',
      esVideo: true,
    );
    final campanas = <Campana>[
      Campana(
        id: 'c1',
        nombre: 'Salteñas recién salidas',
        contenido: saltenas,
        anunciado: 'Salteñas de pollo',
        clasificacion: const Clasificacion('comida', 'Snacks'),
        destino: const DestinoAnuncio(TipoDestino.local),
        dia: hoy,
        franjas: horas([0, 6]),
        costo: TarifasPublicidad.costo(2),
      ),
      Campana(
        id: 'c2',
        nombre: 'Café para el parcial',
        contenido: campus,
        anunciado: 'Café americano',
        clasificacion: const Clasificacion('bebidas', 'Café'),
        destino: const DestinoAnuncio(TipoDestino.local),
        dia: hoy,
        franjas: horas([2, 3, 5]),
        costo: TarifasPublicidad.costo(3),
      ),
      Campana(
        id: 'c3',
        nombre: 'Torneo de fútbol',
        contenido: deporte,
        anunciado: 'Inscripciones al torneo',
        clasificacion: const Clasificacion('servicios', 'Diseño'),
        destino: const DestinoAnuncio(
          TipoDestino.enlace,
          enlace: 'https://instagram.com/torneo.upsa',
        ),
        dia: hoy,
        franjas: horas([1, 4]),
        costo: TarifasPublicidad.costo(2),
        pausada: true,
      ),
      Campana(
        id: 'c4',
        nombre: 'Almuerzo express',
        contenido: saltenas,
        anunciado: 'Almuerzo del día',
        clasificacion: const Clasificacion('comida', 'Almuerzo'),
        destino: const DestinoAnuncio(TipoDestino.local),
        dia: ayer,
        franjas: const [11, 12, 13],
        costo: TarifasPublicidad.costo(3),
        resultados: const ResultadosCampana(
          vecesMostrada: 1840,
          toques: 152,
          pedidos: 23,
          ventasBs: 414,
        ),
      ),
    ];
    return EstadoPublicidad(
      saldo: 120,
      campanas: [
        for (final c in campanas)
          if (c.franjas.isNotEmpty) c,
      ],
      movimientos: [
        MovimientoCredito(
          concepto: 'Campaña «Almuerzo express»',
          cantidad: -TarifasPublicidad.costo(3),
          fecha: ayer,
        ),
        MovimientoCredito(
          concepto: 'Créditos de bienvenida',
          cantidad: 150,
          fecha: hoy.subtract(const Duration(days: 14)),
        ),
      ],
    );
  }
}
