import '../../partners/logica/fecha_la_paz.dart';
import '../logica/reloj_publicidad.dart';
import '../modelos/catalogo_publicidad.dart';
import '../modelos/modelos_publicidad.dart';

/// De lo que devuelve el servidor (jsonb) a los modelos de Publicidad.
///
/// Las formas salen de `20261203130500_publicidad.sql` (`publicidad_catalogo`,
/// `publicidad_estado`, `publicidad_campana_json`). Los números pueden llegar
/// como `20`, `20.0` o `"20.00"` según la columna (`numeric`), así que
/// siempre pasan por [numero]. El `dia` es un 'YYYY-MM-DD' y se lee con
/// [FechaLaPaz] a mano: nunca con `toUtc`, que a las 22:30 de Bolivia ya
/// sería "mañana".
abstract final class JsonPublicidad {
  // ============================================================ Básicos

  static double numero(Object? valor) => switch (valor) {
    final num n => n.toDouble(),
    final String s => double.parse(s),
    _ => throw FormatException('Se esperaba un número y llegó $valor'),
  };

  static int entero(Object? valor) => numero(valor).round();

  static Map<String, dynamic> mapa(Object? valor) =>
      Map<String, dynamic>.from(valor as Map);

  static List<Map<String, dynamic>> lista(Object? valor) => [
    for (final e in (valor as List?) ?? const []) mapa(e),
  ];

  static List<int> enteros(Object? valor) => [
    for (final e in (valor as List?) ?? const []) entero(e),
  ];

  // ============================================================ Catálogo

  static CatalogoPublicidad catalogoDesdeJson(Map<String, dynamic> json) {
    final config = mapa(json['config']);
    final curvas = <String, List<PuntoCurva>>{};
    for (final c in lista(json['curvas'])) {
      curvas[CatalogoPublicidad.claveCurva(
        '${c['categoria']}',
        '${c['subcategoria']}',
      )] = [
        for (final h in lista(c['horas']))
          PuntoCurva(
            hora: entero(h['hora']),
            puntaje: numero(h['puntaje']),
            motivo: '${h['motivo']}',
          ),
      ];
    }
    final tarifas = <String, TarifaFormato>{};
    for (final e in mapa(json['tarifas']).entries) {
      final t = mapa(e.value);
      tarifas[e.key] = TarifaFormato(
        tabla: [
          for (final f in lista(t['tabla']))
            (horas: entero(f['horas']), creditos: entero(f['creditos'])),
        ]..sort((a, b) => a.horas.compareTo(b.horas)),
        porHoraExtra: entero(t['por_hora_extra']),
      );
    }
    return CatalogoPublicidad(
      config: ConfigPublicidad(
        horaApertura: entero(config['hora_apertura']),
        horaCierre: entero(config['hora_cierre']),
        lugaresPorHora: entero(config['lugares_por_hora']),
        maxPorLocalPorHora: config['max_por_local_por_hora'] == null
            ? 1
            : entero(config['max_por_local_por_hora']),
        creditosBienvenida: config['creditos_bienvenida'] == null
            ? 0
            : entero(config['creditos_bienvenida']),
      ),
      categorias: [
        for (final c in lista(json['categorias']))
          CategoriaAnuncio(
            id: '${c['id']}',
            nombre: '${c['nombre']}',
            subcategorias: [
              for (final s in (c['subcategorias'] as List? ?? const [])) '$s',
            ],
          ),
      ],
      curvas: curvas,
      tarifas: tarifas,
      paquetes: [
        for (final p in lista(json['paquetes']))
          PaqueteCreditos(
            creditos: entero(p['creditos']),
            precioBs: numero(p['precio_bs']),
            regalo: p['regalo'] == null ? 0 : entero(p['regalo']),
            recomendado: p['recomendado'] == true,
          ),
      ],
      formatos: [
        for (final f in lista(json['formatos']))
          FormatoPublicidad(
            id: '${f['id']}',
            nombre: '${f['nombre']}',
            activo: f['activo'] != false,
          ),
      ],
    );
  }

  // ============================================================ Estado

  /// [urlPublica] arma la dirección de un archivo de `anuncios` a partir de
  /// su ruta (en la app, `getPublicUrl`, que no usa la red).
  static EstadoServidorPublicidad estadoDesdeJson(
    Map<String, dynamic> json, {
    required String Function(String ruta) urlPublica,
  }) {
    final campanas = <Campana>[];
    for (final c in lista(json['campanas'])) {
      final campana = campanaDesdeJson(c, urlPublica: urlPublica);
      if (campana != null) campanas.add(campana);
    }
    return EstadoServidorPublicidad(
      ahora: DateTime.parse('${json['ahora']}'),
      hoy: FechaLaPaz.desdeServidor(json['hoy']),
      saldo: entero(json['saldo']),
      horasLlenas: enteros(json['horas_llenas']),
      horasDelLocal: enteros(json['horas_del_local']),
      inventario: [
        for (final p in lista(json['inventario'])) productoDesdeJson(p),
      ],
      campanas: campanas,
      movimientos: [
        for (final m in lista(json['movimientos'])) movimientoDesdeJson(m),
      ],
      // Lo del regalo es opcional: un servidor sin esa migración no lo manda.
      puedePedirCreditos: json['puede_pedir_creditos'] is bool
          ? json['puede_pedir_creditos'] as bool
          : null,
      proximoPedido: fechaOpcional(json['proximo_pedido']),
      regaloCreditos: enteroOpcional(json['regalo_creditos']),
      regaloSaldoMaximo: enteroOpcional(json['regalo_saldo_maximo']),
      // Mañana también es opcional: sin la migración de "programar para
      // mañana" las tres claves no vienen y no se ofrece mañana.
      manana: json['manana'] == null
          ? null
          : FechaLaPaz.desdeServidor(json['manana']),
      horasLlenasManana: enteros(json['horas_llenas_manana']),
      horasDelLocalManana: enteros(json['horas_del_local_manana']),
    );
  }

  /// Un entero que puede no venir (o venir null).
  static int? enteroOpcional(Object? valor) =>
      valor == null ? null : entero(valor);

  /// Un instante que puede no venir: el servidor lo manda en UTC y se lee
  /// como la hora de pared de Bolivia, la misma con que se comparan las
  /// campañas (`RelojPublicidad.ahora`). Un texto que no es fecha es null.
  static DateTime? fechaOpcional(Object? valor) {
    if (valor == null) return null;
    final instante = DateTime.tryParse('$valor');
    return instante == null ? null : RelojPublicidad.paredLaPaz(instante);
  }

  static ProductoInventario productoDesdeJson(Map<String, dynamic> json) =>
      ProductoInventario(
        id: '${json['id']}',
        nombre: '${json['nombre']}',
        emoji: json['emoji'] == null ? '' : '${json['emoji']}',
      );

  static MovimientoCredito movimientoDesdeJson(Map<String, dynamic> json) =>
      MovimientoCredito(
        tipo: json['tipo'] == null ? null : '${json['tipo']}',
        concepto: '${json['concepto']}',
        cantidad: entero(json['cantidad']),
        fecha: FechaLaPaz.momento(json['fecha']),
      );

  // ============================================================ Campañas

  /// Una campaña del servidor. Devuelve null si no tiene ninguna hora: no se
  /// podría calcular su estado y no hay nada que mostrar.
  static Campana? campanaDesdeJson(
    Map<String, dynamic> json, {
    required String Function(String ruta) urlPublica,
  }) {
    final franjas = enteros(json['franjas'])..sort();
    if (franjas.isEmpty) return null;
    final medio = mapa(json['medio']);
    final ruta = '${medio['path']}';
    final clasif = mapa(json['clasificacion']);
    final resultados = json['resultados'] == null
        ? null
        : mapa(json['resultados']);
    return Campana(
      id: '${json['id']}',
      nombre: '${json['nombre']}',
      contenido: ContenidoAnuncio(
        nombreArchivo: '${medio['nombre']}',
        url: urlPublica(ruta),
        ruta: ruta,
        esVideo: medio['tipo'] == 'video',
      ),
      anunciado: '${json['anunciado']}',
      clasificacion: Clasificacion(
        '${clasif['categoria']}',
        '${clasif['subcategoria']}',
      ),
      destino: destinoDesdeJson(json['destino']),
      dia: FechaLaPaz.desdeServidor(json['dia']),
      franjas: franjas,
      costo: entero(json['costo']),
      pausada: json['pausada'] == true,
      resultados: resultados == null
          ? ResultadosCampana.vacios
          : ResultadosCampana(
              vecesMostrada: entero(resultados['veces_mostrada']),
              toques: entero(resultados['toques']),
              pedidos: entero(resultados['pedidos']),
              ventasBs: numero(resultados['ventas_bs']),
            ),
      formato: json['formato'] == null ? 'directa' : '${json['formato']}',
      detalles: json['detalles'] is Map ? mapa(json['detalles']) : const {},
    );
  }

  /// A dónde lleva el anuncio. Un producto borrado, o un tipo que esta
  /// versión no conoce, lleva al local.
  static DestinoAnuncio destinoDesdeJson(Object? valor) {
    const alLocal = DestinoAnuncio(TipoDestino.local);
    if (valor is! Map) return alLocal;
    final d = mapa(valor);
    if (d['producto_borrado'] == true) return alLocal;
    final tipo = TipoDestino.values.where((t) => t.name == d['tipo']);
    if (tipo.isEmpty) return alLocal;
    switch (tipo.first) {
      case TipoDestino.local:
        return alLocal;
      case TipoDestino.producto:
        if (d['producto'] is! Map) return alLocal;
        return DestinoAnuncio(
          TipoDestino.producto,
          producto: productoDesdeJson(mapa(d['producto'])),
        );
      case TipoDestino.enlace:
        final enlace = d['enlace'];
        if (enlace == null || '$enlace'.isEmpty) return alLocal;
        return DestinoAnuncio(TipoDestino.enlace, enlace: '$enlace');
    }
  }
}
