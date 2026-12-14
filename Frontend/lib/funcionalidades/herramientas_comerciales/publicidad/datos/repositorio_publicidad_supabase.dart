import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../partners/logica/fecha_la_paz.dart';
import '../logica/clasificador_anuncios.dart';
import '../logica/errores_publicidad.dart';
import '../logica/reloj_publicidad.dart';
import '../modelos/catalogo_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import 'json_publicidad.dart';
import 'medios_publicidad.dart';
import 'repositorio_publicidad.dart';

/// Lo que devuelve `publicidad_programar`.
@immutable
class ResultadoProgramar {
  const ResultadoProgramar({
    required this.campana,
    required this.saldo,
    required this.repetida,
  });

  final Campana campana;

  /// El saldo que quedó, según el servidor.
  final int saldo;

  /// Verdadero si esa misma clave ya había programado la campaña: no se
  /// cobró de nuevo.
  final bool repetida;
}

/// Publicidad contra Supabase: cada método es una función (`rpc`) de las
/// migraciones `20261203130500_publicidad.sql` y siguientes. Nada escribe las
/// tablas directamente: el horario, los lugares, el costo y el filtro de
/// contenido los hace cumplir el servidor.
///
/// Las lecturas que pide la interfaz son síncronas: salen de la copia que
/// dejan [cargarCatalogo] (una vez por sesión) y [cargarEstado] (cada vez que
/// se refresca). Antes de la primera carga devuelven listas vacías.
///
/// Los errores salen tal cual (Postgrest, Storage, red): los traduce quien
/// llama con [traducirErrorPublicidad].
class RepositorioPublicidadSupabase implements RepositorioPublicidad {
  RepositorioPublicidadSupabase({
    SupabaseClient? cliente,
    MediosPublicidad? medios,
    RelojPublicidad? reloj,
    this.idDeUsuario,
  }) : _clienteDado = cliente,
       _medios = medios ?? MediosPublicidad(cliente: cliente),
       _reloj = reloj ?? RelojPublicidad();

  /// El id de la cuenta; sin él se lee de la sesión.
  final String? Function()? idDeUsuario;

  final SupabaseClient? _clienteDado;
  final MediosPublicidad _medios;
  final RelojPublicidad _reloj;

  CatalogoPublicidad? _catalogo;
  EstadoServidorPublicidad? _estado;
  String? _localId;

  SupabaseClient get _cliente => _clienteDado ?? Supabase.instance.client;

  MediosPublicidad get medios => _medios;
  RelojPublicidad get reloj => _reloj;

  /// Lo último que se leyó de `publicidad_catalogo`.
  CatalogoPublicidad? get catalogo => _catalogo;

  /// Lo último que se leyó de `publicidad_estado`.
  EstadoServidorPublicidad? get estadoActual => _estado;

  /// El local sobre el que trabajan [cargar] y las lecturas.
  String? get localId => _localId;

  /// Cambia el local. Si es otro, olvida su estado (el catálogo no depende
  /// del local y se conserva).
  void usarLocal(String localId) {
    if (_localId != localId) _estado = null;
    _localId = localId;
  }

  /// Olvida todo (al cambiar de cuenta).
  void limpiar() {
    _catalogo = null;
    _estado = null;
    _localId = null;
    _reloj.limpiar();
  }

  /// El local de esta cuenta, para quien llega sin saber cuál es (Mis
  /// finanzas). Si tiene dos (uno formal y uno personal) gana el formal.
  /// Null si no tiene ninguno activo.
  Future<String?> localDelDueno() async {
    final uid = idDeUsuario?.call() ?? _cliente.auth.currentUser?.id;
    if (uid == null) return null;
    final filas = await _cliente
        .from('stores')
        .select('id')
        .eq('owner_id', uid)
        .eq('is_active', true)
        .order('is_personal', ascending: true)
        .limit(1);
    final lista = JsonPublicidad.lista(filas);
    return lista.isEmpty ? null : '${lista.first['id']}';
  }

  /// Apunta horas que este local acaba de contratar, para que no se vuelvan
  /// a ofrecer antes del próximo refresco del estado.
  void agregarHorasDelLocal(
    Iterable<int> horas, {
    DiaCampana dia = DiaCampana.hoy,
  }) => _estado = _estado?.conHoras(delLocal: horas, dia: dia);

  /// Apunta horas que el servidor dijo llenas (HORA_LLENA), para no
  /// volver a proponerlas antes de que llegue el próximo estado.
  void agregarHorasLlenas(
    Iterable<int> horas, {
    DiaCampana dia = DiaCampana.hoy,
  }) => _estado = _estado?.conHoras(llenas: horas, dia: dia);

  Future<Object?> _rpc(String nombre, [Map<String, Object?>? params]) async =>
      await _cliente.rpc(nombre, params: params);

  @override
  bool get esSimulado => false;

  /// La hora de pared de Bolivia, corregida con el reloj del servidor.
  @override
  DateTime ahora() => _reloj.ahora();

  // ---------------------------------------------------------------- Carga

  /// `publicidad_catalogo()`: horario, categorías, curvas, tarifas, paquetes
  /// y formatos. No depende del local.
  Future<CatalogoPublicidad> cargarCatalogo() async {
    final catalogo = JsonPublicidad.catalogoDesdeJson(
      JsonPublicidad.mapa(await _rpc('publicidad_catalogo')),
    );
    return _catalogo = catalogo;
  }

  /// `publicidad_estado(p_local)`. La primera vez de un local el servidor
  /// acredita los créditos de bienvenida (una sola vez).
  Future<EstadoServidorPublicidad> cargarEstado(String localId) async {
    final estado = JsonPublicidad.estadoDesdeJson(
      JsonPublicidad.mapa(
        await _rpc('publicidad_estado', {'p_local': localId}),
      ),
      urlPublica: _medios.urlPublica,
    );
    _reloj.sincronizar(estado.ahora);
    _localId = localId;
    return _estado = estado;
  }

  @override
  Future<EstadoPublicidad> cargar() async {
    final local = _localId;
    if (local == null) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.localAjeno),
      );
    }
    return (await cargarEstado(local)).aEstadoPublicidad();
  }

  // ---------------------------------------------------------------- Acciones

  /// `publicidad_programar`: lleva SIEMPRE las 14 claves (el servidor no
  /// tiene valores por defecto: si falta una, la función no se encuentra).
  /// [clave] es el uuid del intento: repetirla no cobra dos veces.
  ///
  /// [dia] es el día de La Paz para el que se programa. Solo se manda
  /// `p_dia` (un 'YYYY-MM-DD', nunca por UTC) cuando es mañana: para hoy la
  /// llamada es la de siempre, con las 14 claves.
  Future<ResultadoProgramar> programar({
    required String localId,
    required String nombre,
    required String medioPath,
    String medioTipo = 'foto',
    required String medioNombre,
    required String anunciado,
    required Clasificacion clasificacion,
    required DestinoAnuncio destino,
    required List<int> horas,
    required int costoEsperado,
    required String clave,
    DiaCampana dia = DiaCampana.hoy,
  }) async {
    final json = JsonPublicidad.mapa(
      await _rpc('publicidad_programar', {
        'p_local': localId,
        'p_nombre': nombre,
        'p_medio_path': medioPath,
        'p_medio_tipo': medioTipo,
        'p_medio_nombre': medioNombre,
        'p_anunciado': anunciado,
        'p_categoria': clasificacion.categoriaId,
        'p_subcategoria': clasificacion.subcategoria,
        'p_destino': destino.tipo.name,
        'p_product_id': destino.tipo == TipoDestino.producto
            ? destino.producto?.id
            : null,
        'p_enlace': destino.tipo == TipoDestino.enlace
            ? destino.enlace?.trim()
            : null,
        'p_horas': [...horas]..sort(),
        'p_costo_esperado': costoEsperado,
        'p_clave': clave,
        if (dia == DiaCampana.manana)
          'p_dia': FechaLaPaz.paraServidor(manana()),
      }),
    );
    final campana = JsonPublicidad.campanaDesdeJson(
      JsonPublicidad.mapa(json['campana']),
      urlPublica: _medios.urlPublica,
    );
    if (campana == null) {
      throw const FormatException('La campaña llegó sin horas');
    }
    return ResultadoProgramar(
      campana: campana,
      saldo: JsonPublicidad.entero(json['saldo']),
      repetida: json['repetida'] == true,
    );
  }

  /// `publicidad_pedir_creditos`: el regalo diario de MacIAs (créditos
  /// virtuales de Publicidad, sin cobro). [clave] es el uuid del intento:
  /// repetirla no regala dos veces.
  Future<ResultadoRegalo> pedirCreditos({
    required String localId,
    required String clave,
  }) async {
    final json = JsonPublicidad.mapa(
      await _rpc('publicidad_pedir_creditos', {
        'p_local': localId,
        'p_clave': clave,
      }),
    );
    return ResultadoRegalo(
      regalo: JsonPublicidad.entero(json['regalo']),
      saldo: JsonPublicidad.entero(json['saldo']),
      repetida: json['repetida'] == true,
      proximoEn: JsonPublicidad.fechaOpcional(json['proximo_en']),
    );
  }

  /// `publicidad_pausar`: pausa o reanuda y devuelve la campaña actualizada.
  Future<Campana> pausar(String campanaId, bool pausada) async {
    final campana = JsonPublicidad.campanaDesdeJson(
      JsonPublicidad.mapa(
        await _rpc('publicidad_pausar', {
          'p_campana': campanaId,
          'p_pausada': pausada,
        }),
      ),
      urlPublica: _medios.urlPublica,
    );
    if (campana == null) {
      throw const FormatException('La campaña llegó sin horas');
    }
    return campana;
  }

  // ---------------------------------------------------------------- Catálogo

  @override
  List<PaqueteCreditos> paquetes() => _catalogo?.paquetes ?? const [];

  @override
  List<CategoriaAnuncio> categorias() => _catalogo?.categorias ?? const [];

  @override
  List<ProductoInventario> inventario() => _estado?.inventario ?? const [];

  /// Créditos de contratar [horas] en un día (formato directo). 0 si todavía
  /// no se cargó el catálogo o no hay tarifa: el servidor tiene la última
  /// palabra y rechaza con COSTO_CAMBIO si el costo esperado no coincide.
  int costoDe(int horas) => _catalogo?.costo(horas) ?? 0;

  @override
  List<String> sugerencias(String texto) => ClasificadorAnuncios.sugerencias(
    texto,
    inventario: [for (final p in inventario()) p.nombre],
  );

  @override
  Clasificacion clasificar(String texto) =>
      ClasificadorAnuncios.clasificar(texto, categorias());

  // ---------------------------------------------------------------- Horas

  /// Las horas de hoy que se pueden contratar: desde la apertura o la hora
  /// siguiente a la actual (la mayor), antes del cierre, sin las llenas ni
  /// las que este local ya tiene. No hay horario por producto: [producto] no
  /// cambia nada.
  @override
  List<int> horasLibresHoy({ProductoInventario? producto}) =>
      horasLibresEn(DiaCampana.hoy, producto: producto);

  /// Las horas libres de hoy (desde la apertura o la hora siguiente a la
  /// actual) o de mañana (desde la apertura: todas valen), sin las llenas ni
  /// las que este local ya tiene ese día.
  @override
  List<int> horasLibresEn(DiaCampana dia, {ProductoInventario? producto}) {
    final catalogo = _catalogo;
    if (catalogo == null) return const [];
    final hoy = dia == DiaCampana.hoy;
    final desde = hoy
        ? math.max(catalogo.config.horaApertura, ahora().hour + 1)
        : catalogo.config.horaApertura;
    final hasta = catalogo.config.horaCierre;
    final ocupadas = hoy
        ? {...?_estado?.horasLlenas, ...?_estado?.horasDelLocal}
        : {...?_estado?.horasLlenasManana, ...?_estado?.horasDelLocalManana};
    return [
      for (var h = desde; h < hasta; h++)
        if (!ocupadas.contains(h)) h,
    ];
  }

  /// Si el servidor sabe programar para mañana: su estado trae el día de
  /// mañana. Sin la migración no lo trae y no se ofrece mañana.
  bool get mananaDisponible => _estado?.manana != null;

  /// El día de mañana en La Paz: el que dice el servidor, o hoy más uno con
  /// la hora de pared corregida. Nunca pasa por UTC.
  @override
  DateTime manana() {
    final t = ahora();
    final calculado = DateTime(t.year, t.month, t.day + 1);
    final delServidor = _estado?.manana;
    return delServidor != null && delServidor.isAfter(calculado)
        ? delServidor
        : calculado;
  }

  /// Smart Timing: el servidor VALIDA, no elige. Aquí se normaliza el
  /// puntaje de la curva entre las horas libres y se toman las mejores,
  /// ordenadas por hora. Ante un empate gana la hora más temprana.
  @override
  List<FranjaHoraria> mejoresHoras({
    required Clasificacion clasificacion,
    required List<int> libres,
    required int cantidad,
  }) {
    if (libres.isEmpty || cantidad <= 0) return const [];
    final curva = {
      for (final p in _catalogo?.curvaDe(clasificacion) ?? const <PuntoCurva>[])
        p.hora: p,
    };
    double puntaje(int h) => curva[h]?.puntaje ?? 0;
    final maximo = libres.map(puntaje).reduce(math.max);
    final mejores = [...libres]
      ..sort((a, b) {
        final c = puntaje(b).compareTo(puntaje(a));
        return c != 0 ? c : a.compareTo(b);
      });
    return [
      for (final h in mejores.take(cantidad))
        FranjaHoraria(
          hora: h,
          puntaje: maximo == 0 ? 0 : puntaje(h) / maximo,
          motivo: curva[h]?.motivo ?? 'muchas personas mirando',
        ),
    ]..sort((a, b) => a.hora.compareTo(b.hora));
  }
}
