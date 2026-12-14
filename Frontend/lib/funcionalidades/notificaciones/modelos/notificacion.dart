import 'package:flutter/material.dart';

/// Notificacion in-app tal como vive en la tabla `notifications`.
class Notificacion {
  const Notificacion({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.cuerpo,
    required this.creadaEn,
    this.pedidoId,
    this.localId,
    this.productoId,
    this.acuerdoId,
    this.campanaId,
    this.leidaEn,
    this.abrirSimulada,
  });

  factory Notificacion.desdeMapa(Map<String, dynamic> fila) => Notificacion(
    id: fila['id'] as String,
    tipo: (fila['type'] as String?) ?? '',
    titulo: (fila['title'] as String?) ?? '',
    cuerpo: (fila['body'] as String?) ?? '',
    creadaEn: DateTime.parse(fila['created_at'] as String),
    pedidoId: fila['order_id'] as String?,
    localId: fila['store_id'] as String?,
    productoId: fila['product_id'] as String?,
    acuerdoId: fila['acuerdo_id'] as String?,
    campanaId: fila['campana_id'] as String?,
    leidaEn: fila['read_at'] == null
        ? null
        : DateTime.parse(fila['read_at'] as String),
  );

  final String id;
  final String tipo;
  final String titulo;
  final String cuerpo;
  final DateTime creadaEn;

  /// Los tres destinos posibles. Solo uno viene informado, segun el aviso:
  /// tocarlo tiene que llevar a lo que anuncia y no a la nada.
  final String? pedidoId;
  final String? localId;
  final String? productoId;

  /// El acuerdo de Partners del que habla el aviso (`acuerdo_id`). Los avisos
  /// `partners_*` abren su chat o la pestaña de Partners; sin él (el aviso de
  /// un mensaje antes de que hubiera acuerdo) se busca en la bandeja.
  final String? acuerdoId;

  /// La campaña de Publicidad de la que habla el aviso (`campana_id`). Los
  /// avisos `anuncio_*` abren su detalle.
  final String? campanaId;

  final DateTime? leidaEn;

  /// Solo en los avisos de vista previa (Publicidad y Partners), que viven
  /// en memoria y no en la tabla: abre su pantalla directamente.
  final void Function(BuildContext context)? abrirSimulada;

  bool get esSimulada => id.startsWith('sim:');

  Notificacion comoLeida(DateTime cuando) => Notificacion(
    id: id,
    tipo: tipo,
    titulo: titulo,
    cuerpo: cuerpo,
    creadaEn: creadaEn,
    pedidoId: pedidoId,
    localId: localId,
    productoId: productoId,
    acuerdoId: acuerdoId,
    campanaId: campanaId,
    leidaEn: cuando,
    abrirSimulada: abrirSimulada,
  );

  /// Los avisos de Partners (invitación, respuesta, jornada, mensaje).
  bool get esDePartners => tipo.startsWith('partners_');

  /// Los avisos de Publicidad (por empezar, empezó, resultados).
  bool get esDePublicidad => tipo.startsWith('anuncio_');

  /// Si hay algo que abrir al tocarla.
  bool get llevaAAlgunSitio =>
      pedidoId != null ||
      localId != null ||
      productoId != null ||
      acuerdoId != null ||
      esDePartners ||
      campanaId != null ||
      abrirSimulada != null ||
      tipo == 'egresado_por_verificar';

  bool get leida => leidaEn != null;

  IconData get icono => switch (tipo) {
    'pedido_recibido' => Icons.shopping_bag_outlined,
    'pedido_aceptado' => Icons.check_circle_outline_rounded,
    'pedido_rechazado' => Icons.cancel_outlined,
    'pedido_cancelado' => Icons.remove_shopping_cart_outlined,
    'pedido_vencido' || 'publicacion_vencida' => Icons.schedule_rounded,
    'pedido_entregado' => Icons.done_all_rounded,
    'mensaje_pedido' => Icons.forum_rounded,
    'entrega_por_confirmar' => Icons.pending_actions_rounded,
    'nuevo_local' => Icons.storefront_rounded,
    'ubicacion_pendiente' => Icons.location_on_outlined,
    'egresado_por_verificar' ||
    'egresado_resuelto' => Icons.workspace_premium_outlined,
    'stock_bajo' => Icons.inventory_2_outlined,
    'insumo_bajo' => Icons.kitchen_outlined,
    'partners_invitacion' => Icons.handshake_outlined,
    'partners_mensaje' => Icons.chat_bubble_outline_rounded,
    'partners_respuesta' => Icons.how_to_reg_outlined,
    'partners_jornada' => Icons.schedule_rounded,
    'anuncio_proximo' => Icons.campaign_outlined,
    'anuncio_inicio' => Icons.play_circle_outline_rounded,
    'anuncio_resultados' => Icons.insights_rounded,
    _ => Icons.notifications_none_rounded,
  };
}
