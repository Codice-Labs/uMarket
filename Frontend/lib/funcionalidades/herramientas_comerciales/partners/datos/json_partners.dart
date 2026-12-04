import '../logica/fecha_la_paz.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';

/// De lo que devuelve el servidor (jsonb) a los modelos de la app, y de vuelta
/// para lo que se envía.
///
/// Las formas salen de las migraciones `20261203130200_partners.sql`,
/// `..130300_partners_chat.sql`, `..130400_partners_jornadas.sql` y
/// `20261204120000_partners_baja_retiro_y_historial.sql`. Los números pueden
/// llegar como entero o decimal según el valor (`numeric` en la base), así que
/// siempre pasan por [numero]; las fechas `date` y los `timestamptz` se leen
/// con [FechaLaPaz].
abstract final class JsonPartners {
  // ============================================================ Básicos

  static double numero(Object? valor) => switch (valor) {
    final num n => n.toDouble(),
    final String s => double.parse(s),
    _ => throw FormatException('Se esperaba un número y llegó $valor'),
  };

  static double? numeroONulo(Object? valor) =>
      valor == null ? null : numero(valor);

  static int entero(Object? valor) => numero(valor).round();

  static Map<String, dynamic> mapa(Object? valor) =>
      Map<String, dynamic>.from(valor as Map);

  static List<Map<String, dynamic>> lista(Object? valor) => [
    for (final e in (valor as List?) ?? const []) mapa(e),
  ];

  static String? textoONulo(Object? valor) => valor == null ? null : '$valor';

  // ============================================================ Disponibilidad

  /// {"1": [[8,12],[15,18]]} a días con tramos. Un día sin tramos no sale.
  static DisponibilidadSemanal disponibilidadDesdeJson(Object? json) {
    final salida = <int, List<Intervalo>>{};
    for (final e in ((json as Map?) ?? const {}).entries) {
      final tramos = tramosDesdeJson(e.value);
      if (tramos.isNotEmpty) salida[int.parse('${e.key}')] = tramos;
    }
    return salida;
  }

  /// [[8,13],[15,18]] a tramos.
  static List<Intervalo> tramosDesdeJson(Object? json) => [
    for (final t in (json as List?) ?? const [])
      Intervalo(entero((t as List)[0]), entero(t[1])),
  ];

  /// Lo que se envía como `p_disp` / `p_disponibilidad`. Los días sin tramos
  /// no van.
  static Map<String, List<List<int>>> disponibilidadAJson(
    DisponibilidadSemanal disponibilidad,
  ) => {
    for (final e in disponibilidad.entries)
      if (e.value.isNotEmpty)
        '${e.key}': [
          for (final t in e.value) [t.desde, t.hasta],
        ],
  };

  // ============================================================ Perfil

  static Valoraciones? valoracionesDesdeJson(Object? json) {
    if (json == null) return null;
    final m = mapa(json);
    return Valoraciones(
      puntualidad: numero(m['puntualidad']),
      trato: numero(m['trato']),
      ventas: numero(m['ventas']),
      cantidad: entero(m['cantidad']),
    );
  }

  static Set<Habilidad> habilidadesDesdeJson(Object? json) => {
    for (final nombre in (json as List?) ?? const [])
      ...Habilidad.values.where((h) => h.name == '$nombre'),
  };

  /// El perfil de un Partner: el del directorio y el de un local (con
  /// `jornadas` y `valoraciones`), o el propio de `partners_mi_estado` (sin
  /// ellas y con `activo`).
  static PerfilPartner perfilDesdeJson(Map<String, dynamic> j) {
    final libres = j['libres'];
    return PerfilPartner(
      id: '${j['id']}',
      nombre: (j['nombre'] as String?) ?? '',
      // La carrera puede faltar: el modelo la guarda vacía.
      carrera: (j['carrera'] as String?) ?? '',
      foto: FotoPartner.remota((j['foto_path'] as String?) ?? ''),
      presentacion: (j['presentacion'] as String?) ?? '',
      experiencia: (j['experiencia'] as String?) ?? '',
      habilidades: habilidadesDesdeJson(j['habilidades']),
      otrasHabilidades: (j['otras_habilidades'] as String?) ?? '',
      disponibilidad: disponibilidadDesdeJson(j['disponibilidad']),
      pagoDiarioBs: numero(j['pago_diario_bs']),
      jornadas: j['jornadas'] == null ? 0 : entero(j['jornadas']),
      valoraciones: valoracionesDesdeJson(j['valoraciones']),
      activo: (j['activo'] as bool?) ?? true,
      libres: libres == null
          ? null
          : [
              for (final d in lista(libres))
                (
                  FechaLaPaz.desdeServidor(d['fecha']),
                  tramosDesdeJson(d['tramos']),
                ),
            ],
      horasLibresSemana: j['horas_libres_semana'] == null
          ? null
          : entero(j['horas_libres_semana']),
    );
  }

  // ============================================================ Acuerdos

  static EstadoAcuerdo estadoDesdeJson(Object? valor) =>
      EstadoAcuerdo.values.firstWhere(
        (e) => e.name == '$valor',
        orElse: () => EstadoAcuerdo.cancelada,
      );

  static LocalContratante localDesdeJson(Object? json) {
    final m = mapa(json);
    return LocalContratante('${m['id']}', (m['nombre'] as String?) ?? '');
  }

  static Acuerdo acuerdoDesdeJson(Map<String, dynamic> j) => Acuerdo(
    id: '${j['id']}',
    partnerId: '${j['partner_id']}',
    partnerNombre: (j['partner_nombre'] as String?) ?? '',
    local: localDesdeJson(j['local']),
    inicio: FechaLaPaz.desdeServidor(j['inicio']),
    fin: j['fin'] == null ? null : FechaLaPaz.desdeServidor(j['fin']),
    dias: {for (final d in (j['dias'] as List?) ?? const []) entero(d)},
    horario: Intervalo(entero(j['desde']), entero(j['hasta'])),
    pagoDiarioBs: numero(j['pago_diario_bs']),
    estado: estadoDesdeJson(j['estado']),
    estadoVisible: j['estado_visible'] == null
        ? null
        : estadoDesdeJson(j['estado_visible']),
    conversacionId: textoONulo(j['conversacion_id']),
    jornadaHoyId: textoONulo(j['jornada_hoy_id']),
    partnerFotoPath: textoONulo(j['partner_foto_path']),
    creadoEn: j['creado_en'] == null
        ? null
        : FechaLaPaz.momento(j['creado_en']),
  );

  static List<Acuerdo> acuerdosDesdeJson(Object? json) => [
    for (final j in lista(json)) acuerdoDesdeJson(j),
  ];

  /// `partners_mi_estado` y lo que devuelven darme de baja y reactivar. Con el
  /// estudiante sin inscribir, `perfil` llega nulo.
  static EstadoPartner estadoPartnerDesdeJson(Map<String, dynamic> j) {
    final ref = j['jornada_hoy'];
    return EstadoPartner(
      inscrito: (j['inscrito'] as bool?) ?? false,
      hoy: FechaLaPaz.desdeServidor(j['hoy']),
      perfil: j['perfil'] == null ? null : perfilDesdeJson(mapa(j['perfil'])),
      acuerdos: acuerdosDesdeJson(j['acuerdos']),
      jornadaHoy: ref == null
          ? null
          : JornadaHoyRef(
              acuerdoId: '${mapa(ref)['acuerdo_id']}',
              jornadaId: textoONulo(mapa(ref)['jornada_id']),
            ),
    );
  }

  /// Lo que se envía como `p_dias` (smallint[]): ordenado y sin repetidos.
  static List<int> diasAJson(Set<int> dias) => (dias.toList()..sort());

  // ============================================================ Chat

  static MensajePartners mensajeDesdeJson(Map<String, dynamic> j) =>
      MensajePartners(
        id: '${j['id']}',
        autorId: '${j['autor_id']}',
        autorNombre: (j['autor_nombre'] as String?) ?? '',
        cuerpo: (j['cuerpo'] as String?) ?? '',
        creadoEn: FechaLaPaz.momento(j['creado_en']),
        acuerdoId: textoONulo(j['acuerdo_id']),
        mio: j['mio'] as bool?,
        leidoEn: j['leido_en'] == null
            ? null
            : FechaLaPaz.momento(j['leido_en']),
      );

  static List<MensajePartners> mensajesDesdeJson(Object? json) => [
    for (final j in lista(json)) mensajeDesdeJson(j),
  ];

  static ConversacionPartners conversacionDesdeJson(Map<String, dynamic> j) {
    final partner = mapa(j['partner']);
    return ConversacionPartners(
      id: '${j['id']}',
      local: localDesdeJson(j['local']),
      partnerId: '${partner['id']}',
      partnerNombre: (partner['nombre'] as String?) ?? '',
      partnerFotoPath: textoONulo(partner['foto_path']),
      ultimoMensajeEn: j['ultimo_mensaje_en'] == null
          ? null
          : FechaLaPaz.momento(j['ultimo_mensaje_en']),
      ultimoCuerpo: textoONulo(j['ultimo_cuerpo']),
      sinLeer: j['sin_leer'] == null ? 0 : entero(j['sin_leer']),
    );
  }

  static List<ConversacionPartners> conversacionesDesdeJson(Object? json) => [
    for (final j in lista(json)) conversacionDesdeJson(j),
  ];

  /// `partners_mensajes_sin_leer`: una fila por conversación con algo sin
  /// leer, a [conversacion_id] -> cuántos.
  static Map<String, int> sinLeerDesdeJson(Object? json) => {
    for (final j in lista(json))
      '${j['conversacion_id']}': entero(j['sin_leer']),
  };

  // ============================================================ Jornada

  static MetodoPago metodoDesdeJson(Object? valor) => MetodoPago.values
      .firstWhere((m) => m.name == '$valor', orElse: () => MetodoPago.efectivo);

  static ProductoAsignado productoAsignadoDesdeJson(Map<String, dynamic> j) =>
      ProductoAsignado(
        id: '${j['id']}',
        productId: textoONulo(j['product_id']),
        nombre: (j['nombre'] as String?) ?? '',
        emoji: (j['emoji'] as String?) ?? '',
        precioBs: numero(j['precio_bs']),
        entregadas: entero(j['entregadas']),
      );

  static VentaJornada ventaDesdeJson(Map<String, dynamic> j) => VentaJornada(
    id: textoONulo(j['id']),
    // Puede ser null: el producto de la jornada ya no existe.
    productoId: textoONulo(j['jornada_producto_id']),
    productoNombre: j['producto'] as String?,
    cantidad: entero(j['cantidad']),
    totalBs: numero(j['total_bs']),
    metodo: metodoDesdeJson(j['metodo']),
    hora: FechaLaPaz.momento(j['hora']),
  );

  /// El cierre. Con una jornada autocerrada, `efectivo_contado` llega nulo:
  /// se toma lo esperado y se marca [CierreJornada.autocerrada].
  static CierreJornada cierreDesdeJson(Map<String, dynamic> j) {
    final esperado = numero(j['efectivo_esperado']);
    final devueltas = mapa(j['devueltas'] ?? const <String, dynamic>{});
    return CierreJornada(
      efectivoEsperadoBs: esperado,
      efectivoContadoBs: numeroONulo(j['efectivo_contado']) ?? esperado,
      qrBs: numero(j['qr']),
      devueltas: {for (final e in devueltas.entries) e.key: entero(e.value)},
      autocerrada: (j['autocerrada'] as bool?) ?? false,
      cerradaEn: j['cerrada_en'] == null
          ? null
          : FechaLaPaz.momento(j['cerrada_en']),
    );
  }

  static JornadaPartners jornadaDesdeJson(Map<String, dynamic> j) {
    final partner = mapa(j['partner']);
    return JornadaPartners(
      id: '${j['id']}',
      acuerdoId: '${j['acuerdo_id']}',
      fecha: FechaLaPaz.desdeServidor(j['fecha']),
      abierta: j['estado'] == 'abierta',
      local: localDesdeJson(j['local']),
      partnerId: '${partner['id']}',
      partnerNombre: (partner['nombre'] as String?) ?? '',
      horario: Intervalo(entero(j['desde']), entero(j['hasta'])),
      productos: [
        for (final p in lista(j['productos'])) productoAsignadoDesdeJson(p),
      ],
      ventas: [for (final v in lista(j['ventas'])) ventaDesdeJson(v)],
      totalQrBs: numero(j['total_qr']),
      totalEfectivoBs: numero(j['total_efectivo']),
      cierre: j['cierre'] == null ? null : cierreDesdeJson(mapa(j['cierre'])),
      valorada: j['valorada'] as bool?,
    );
  }

  static ResumenJornada resumenJornadaDesdeJson(Map<String, dynamic> j) {
    final partner = mapa(j['partner']);
    return ResumenJornada(
      jornadaId: '${j['jornada_id']}',
      acuerdoId: '${j['acuerdo_id']}',
      fecha: FechaLaPaz.desdeServidor(j['fecha']),
      cerrada: j['estado'] == 'cerrada',
      local: localDesdeJson(j['local']),
      partnerId: '${partner['id']}',
      partnerNombre: (partner['nombre'] as String?) ?? '',
      partnerFotoPath: textoONulo(partner['foto_path']),
      ventasBs: numero(j['ventas_bs']),
      qrBs: numero(j['qr_bs']),
      efectivoEsperadoBs: numeroONulo(j['efectivo_esperado']) ?? 0,
      efectivoContadoBs: numeroONulo(j['efectivo_contado']),
      diferenciaBs: numeroONulo(j['diferencia']),
      autocerrada: (j['autocerrada'] as bool?) ?? false,
      valorable: j['valorable'] as bool?,
      valorada: j['valorada'] as bool?,
    );
  }

  static List<ResumenJornada> resumenesJornadaDesdeJson(Object? json) => [
    for (final j in lista(json)) resumenJornadaDesdeJson(j),
  ];

  /// Lo que se envía como `p_items` al entregar productos.
  static List<Map<String, Object>> itemsAJson(List<ItemEntrega> items) => [
    for (final i in items) {'product_id': i.productId, 'cantidad': i.cantidad},
  ];

  // ============================================================ Insignias

  /// `locales_con_partner` devuelve un `setof uuid`: PostgREST lo manda como
  /// lista de textos. Por si algún día pasa a filas, también se lee una lista
  /// de mapas con `store_id` o `id`.
  static Set<String> localesDesdeJson(Object? json) => {
    for (final e in (json as List?) ?? const [])
      if (e is Map)
        '${e['store_id'] ?? e['id'] ?? e['locales_con_partner']}'
      else
        '$e',
  };
}
