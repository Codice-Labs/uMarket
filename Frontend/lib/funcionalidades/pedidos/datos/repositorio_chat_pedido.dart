import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../elementos_compartidos/tiempo_real/lectura_en_vivo.dart';
import '../modelos/mensaje_pedido.dart';
import '../modelos/resumen_chat.dart';

/// Mensajes de un pedido.
///
/// Nada escribe la tabla directamente: enviar pasa por `enviar_mensaje()`,
/// que aplica el mismo filtro de contenido que el resto de la aplicación. Un
/// insert directo se lo saltaría, y un chat privado es justo el mejor sitio
/// para acosar a alguien sin que nadie mire.
class RepositorioChatPedido {
  const RepositorioChatPedido();

  SupabaseClient get _cliente => Supabase.instance.client;

  Future<List<MensajePedido>> leer(String pedidoId) async =>
      _comoMensajes(await _filasChat(pedidoId));

  Future<Object?> _filasChat(String pedidoId) =>
      _cliente.rpc('leer_chat', params: {'p_order_id': pedidoId});

  static List<MensajePedido> _comoMensajes(Object? filas) => (filas as List)
      .cast<Map<String, dynamic>>()
      .map(MensajePedido.desdeMapa)
      .toList();

  /// Todas las conversaciones abiertas, la más reciente primero.
  Future<List<ResumenChat>> listarChats() async {
    final filas = await _cliente.rpc('listar_chats');
    return (filas as List)
        .cast<Map<String, dynamic>>()
        .map(ResumenChat.desdeMapa)
        .toList();
  }

  Future<void> enviar(String pedidoId, String texto) => _cliente.rpc(
    'enviar_mensaje',
    params: {'p_order_id': pedidoId, 'p_cuerpo': texto},
  );

  Future<void> marcarLeidos(String pedidoId) =>
      _cliente.rpc('marcar_mensajes_leidos', params: {'p_order_id': pedidoId});

  /// Cuántos mensajes sin leer hay por pedido, para pintar el distintivo sin
  /// traerse los hilos enteros.
  Future<Map<String, int>> sinLeerPorPedido() async {
    final filas = await _cliente.rpc('mensajes_sin_leer');
    return {
      for (final fila in (filas as List).cast<Map<String, dynamic>>())
        fila['order_id'] as String: (fila['sin_leer'] as num).toInt(),
    };
  }

  /// Emite el hilo entero cada vez que cambia.
  ///
  /// Igual que la pantalla de espera del pedido: Realtime como camino normal y
  /// un sondeo de respaldo. En un chat la espera se nota más que en ningún
  /// otro sitio, así que si el websocket no conecta —red del campus, proxy,
  /// pestaña suspendida— la conversación tiene que avanzar igual en vez de
  /// parecer que la otra persona dejó de contestar: cada 4 segundos con el
  /// canal caído, como siempre, y cada 15 con el canal entregando. Ver
  /// `lecturaEnVivo`.
  Stream<List<MensajePedido>> escuchar(String pedidoId) => lecturaEnVivo(
    leerFilas: () => _filasChat(pedidoId),
    convertir: _comoMensajes,
    tiempoReal: () => _cliente
        .from('mensajes_pedido')
        .stream(primaryKey: ['id'])
        .eq('order_id', pedidoId),
    respaldo: const Duration(seconds: 4),
    respaldoConCanalVivo: const Duration(seconds: 15),
    // El chat cerrado no es un fallo de red: el pedido se entregó mientras
    // la pantalla estaba abierta y ya no hay hilo que leer.
    esErrorFinal: (error) => error.toString().contains('CHAT_CERRADO'),
  );
}
