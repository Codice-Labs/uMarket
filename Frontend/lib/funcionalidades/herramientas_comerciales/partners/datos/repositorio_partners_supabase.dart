import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../elementos_compartidos/tiempo_real/lectura_en_vivo.dart';
import '../logica/fecha_la_paz.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import 'json_partners.dart';
import 'repositorio_partners.dart';

/// Partners contra Supabase: cada método es una función (`rpc`) de las
/// migraciones de Partners. Nada escribe las tablas directamente: las reglas
/// (disponibilidad, choques, quién puede qué, el filtro de contenido) las
/// hace cumplir el servidor.
///
/// Recibe el cliente para poder probarlo con una red de mentira; sin él usa
/// el de la sesión.
class RepositorioPartnersSupabase implements RepositorioPartners {
  RepositorioPartnersSupabase({SupabaseClient? cliente})
    : _clienteDado = cliente;

  final SupabaseClient? _clienteDado;

  SupabaseClient get _cliente => _clienteDado ?? Supabase.instance.client;

  @override
  String? get miId => _cliente.auth.currentUser?.id;

  Future<Object?> _rpc(String nombre, [Map<String, Object?>? params]) async =>
      await _cliente.rpc(nombre, params: params);

  // ---------------------------------------------------------------- Partner

  @override
  Future<EstadoPartner> miEstado() async => JsonPartners.estadoPartnerDesdeJson(
    JsonPartners.mapa(await _rpc('partners_mi_estado')),
  );

  @override
  Future<EstadoPartner> inscribirme({
    required String fotoPath,
    required String presentacion,
    required String experiencia,
    required Set<Habilidad> habilidades,
    required String otras,
    required double pagoDiarioBs,
    required DisponibilidadSemanal disponibilidad,
  }) async => JsonPartners.estadoPartnerDesdeJson(
    JsonPartners.mapa(
      await _rpc('partners_inscribirme', {
        'p_foto_path': fotoPath,
        'p_presentacion': presentacion,
        'p_experiencia': experiencia,
        'p_habilidades': [for (final h in habilidades) h.name]..sort(),
        'p_otras': otras,
        'p_pago': pagoDiarioBs,
        'p_disponibilidad': JsonPartners.disponibilidadAJson(disponibilidad),
      }),
    ),
  );

  @override
  Future<List<Acuerdo>> guardarDisponibilidad(
    DisponibilidadSemanal disponibilidad,
  ) async => JsonPartners.acuerdosDesdeJson(
    await _rpc('partners_guardar_disponibilidad', {
      'p_disp': JsonPartners.disponibilidadAJson(disponibilidad),
    }),
  );

  @override
  Future<EstadoPartner> darmeDeBaja() async =>
      JsonPartners.estadoPartnerDesdeJson(
        JsonPartners.mapa(await _rpc('partners_darme_de_baja')),
      );

  @override
  Future<EstadoPartner> reactivar() async =>
      JsonPartners.estadoPartnerDesdeJson(
        JsonPartners.mapa(await _rpc('partners_reactivar')),
      );

  // ---------------------------------------------------------------- Local

  @override
  Future<List<Acuerdo>> delLocal(String localId) async =>
      JsonPartners.acuerdosDesdeJson(
        await _rpc('partners_del_local', {'p_local': localId}),
      );

  @override
  Future<List<PerfilPartner>> directorio(String localId) async => [
    for (final j in JsonPartners.lista(
      await _rpc('partners_directorio', {'p_local': localId}),
    ))
      JsonPartners.perfilDesdeJson(j),
  ];

  @override
  Future<PerfilPartner> perfil(String localId, String partnerId) async =>
      JsonPartners.perfilDesdeJson(
        JsonPartners.mapa(
          await _rpc('partners_perfil', {
            'p_local': localId,
            'p_partner': partnerId,
          }),
        ),
      );

  @override
  Future<List<ProductoEntregable>> productosParaEntregar(String localId) async {
    final filas = await _cliente
        .from('products')
        .select('id, name, emoji, price, stock')
        .eq('store_id', localId)
        .gt('stock', 0)
        .order('name');
    return [
      for (final f in JsonPartners.lista(filas))
        ProductoEntregable(
          id: '${f['id']}',
          nombre: (f['name'] as String?) ?? '',
          emoji: (f['emoji'] as String?) ?? '',
          precioBs: JsonPartners.numero(f['price']),
          stock: JsonPartners.entero(f['stock']),
        ),
    ];
  }

  // ---------------------------------------------------------------- Acuerdos

  @override
  Future<Acuerdo> acuerdo(String acuerdoId) async =>
      JsonPartners.acuerdoDesdeJson(
        JsonPartners.mapa(
          await _rpc('partners_acuerdo', {'p_acuerdo': acuerdoId}),
        ),
      );

  @override
  Future<String> invitar({
    required String localId,
    required String partnerId,
    required DateTime inicio,
    required DateTime? fin,
    required Set<int> dias,
    required Intervalo horario,
    required double pagoDiarioBs,
  }) async =>
      '${await _rpc('partners_invitar', {
        'p_local': localId,
        'p_partner': partnerId,
        // Fechas como texto 'YYYY-MM-DD': una columna `date` no pasa por UTC.
        'p_inicio': FechaLaPaz.paraServidor(inicio),
        'p_fin': fin == null ? null : FechaLaPaz.paraServidor(fin),
        'p_dias': JsonPartners.diasAJson(dias),
        'p_desde': horario.desde,
        'p_hasta': horario.hasta,
        'p_pago': pagoDiarioBs,
      })}';

  Future<Acuerdo> _acuerdoDe(String funcion, String acuerdoId) async =>
      JsonPartners.acuerdoDesdeJson(
        JsonPartners.mapa(await _rpc(funcion, {'p_acuerdo': acuerdoId})),
      );

  @override
  Future<Acuerdo> responder(String acuerdoId, {required bool acepta}) async =>
      JsonPartners.acuerdoDesdeJson(
        JsonPartners.mapa(
          await _rpc('partners_responder', {
            'p_acuerdo': acuerdoId,
            'p_acepta': acepta,
          }),
        ),
      );

  @override
  Future<Acuerdo> cancelar(String acuerdoId) =>
      _acuerdoDe('partners_cancelar', acuerdoId);

  @override
  Future<Acuerdo> terminar(String acuerdoId) =>
      _acuerdoDe('partners_terminar', acuerdoId);

  @override
  Future<Acuerdo> retirarInvitacion(String acuerdoId) =>
      _acuerdoDe('partners_retirar_invitacion', acuerdoId);

  @override
  Future<Set<String>> localesConPartner(List<String> localIds) async =>
      JsonPartners.localesDesdeJson(
        await _rpc('locales_con_partner', {'p_locales': localIds}),
      );

  // ---------------------------------------------------------------- Chat

  @override
  Future<String> contactar(String localId, String partnerId) async =>
      '${await _rpc('partners_contactar', {'p_local': localId, 'p_partner': partnerId})}';

  Future<Object?> _filasChat(String conversacionId) =>
      _rpc('partners_leer_chat', {'p_conv': conversacionId});

  @override
  Future<List<MensajePartners>> leerChat(String conversacionId) async =>
      JsonPartners.mensajesDesdeJson(await _filasChat(conversacionId));

  @override
  Future<MensajePartners> enviarMensaje(
    String conversacionId,
    String texto,
  ) async => JsonPartners.mensajeDesdeJson(
    JsonPartners.mapa(
      await _rpc('partners_enviar_mensaje', {
        'p_conv': conversacionId,
        'p_cuerpo': texto,
      }),
    ),
  );

  @override
  Future<void> marcarLeidos(String conversacionId) async {
    await _rpc('partners_marcar_leidos', {'p_conv': conversacionId});
  }

  @override
  Future<List<ConversacionPartners>> misConversaciones() async =>
      JsonPartners.conversacionesDesdeJson(
        await _rpc('partners_mis_conversaciones'),
      );

  @override
  Future<Map<String, int>> mensajesSinLeer() async =>
      JsonPartners.sinLeerDesdeJson(await _rpc('partners_mensajes_sin_leer'));

  /// Igual que el chat de los pedidos: Realtime como camino normal y un
  /// sondeo de respaldo (cada 4 s con el canal caído, cada 15 con el canal
  /// entregando). Ver `lecturaEnVivo`.
  @override
  Stream<List<MensajePartners>> escucharChat(String conversacionId) =>
      lecturaEnVivo(
        leerFilas: () => _filasChat(conversacionId),
        convertir: JsonPartners.mensajesDesdeJson,
        tiempoReal: () => _cliente
            .from('partner_mensajes')
            .stream(primaryKey: ['id'])
            .eq('conversacion_id', conversacionId),
        respaldo: const Duration(seconds: 4),
        respaldoConCanalVivo: const Duration(seconds: 15),
      );

  /// La bandeja: la tabla de conversaciones avisa (cada mensaje nuevo mueve
  /// `ultimo_mensaje_en`); el sondeo cubre lo que no avisa, como marcar
  /// leídos.
  @override
  Stream<List<ConversacionPartners>> escucharConversaciones() => lecturaEnVivo(
    leerFilas: () => _rpc('partners_mis_conversaciones'),
    convertir: JsonPartners.conversacionesDesdeJson,
    tiempoReal: () =>
        _cliente.from('partner_conversaciones').stream(primaryKey: ['id']),
    respaldo: const Duration(seconds: 10),
    respaldoConCanalVivo: const Duration(seconds: 30),
  );

  // ---------------------------------------------------------------- Jornada

  @override
  Future<String> entregarProductos(
    String acuerdoId,
    List<ItemEntrega> items,
  ) async =>
      '${await _rpc('partners_entregar_productos', {'p_acuerdo': acuerdoId, 'p_items': JsonPartners.itemsAJson(items)})}';

  @override
  Future<JornadaPartners> jornada(String jornadaId) async =>
      JsonPartners.jornadaDesdeJson(
        JsonPartners.mapa(
          await _rpc('partners_jornada', {'p_jornada': jornadaId}),
        ),
      );

  @override
  Future<String> registrarVenta({
    required String jornadaId,
    required String jornadaProductoId,
    required int cantidad,
    required MetodoPago metodo,
    required String clave,
  }) async =>
      '${await _rpc('partners_registrar_venta', {'p_jornada': jornadaId, 'p_jornada_producto': jornadaProductoId, 'p_cantidad': cantidad, 'p_metodo': metodo.name, 'p_clave': clave})}';

  @override
  Future<JornadaPartners> cerrarJornada(
    String jornadaId,
    double efectivoContadoBs,
  ) async => JsonPartners.jornadaDesdeJson(
    JsonPartners.mapa(
      await _rpc('partners_cerrar_jornada', {
        'p_jornada': jornadaId,
        'p_efectivo_contado': efectivoContadoBs,
      }),
    ),
  );

  @override
  Future<void> valorarJornada(
    String jornadaId, {
    required int puntualidad,
    required int trato,
    required int ventas,
  }) async {
    await _rpc('partners_valorar_jornada', {
      'p_jornada': jornadaId,
      'p_puntualidad': puntualidad,
      'p_trato': trato,
      'p_ventas': ventas,
    });
  }

  @override
  Future<List<ResumenJornada>> misJornadas({
    String? localId,
    int dias = 30,
  }) async => JsonPartners.resumenesJornadaDesdeJson(
    await _rpc('partners_mis_jornadas', {'p_local': localId, 'p_dias': dias}),
  );
}
