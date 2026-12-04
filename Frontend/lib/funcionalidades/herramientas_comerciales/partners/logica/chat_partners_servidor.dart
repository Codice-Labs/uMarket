import 'dart:async';

import '../../../pedidos/modelos/mensaje_pedido.dart';
import '../../../pedidos/pantalla/pantalla_chat_pedido.dart' show FuenteChat;
import '../datos/repositorio_partners.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/problema_partners.dart';
import 'errores_partners.dart';

/// El chat de un local con un Partner contra el servidor, servido a la
/// pantalla de chat de siempre (la de los pedidos).
///
/// La conversación se resuelve al empezar a usarla: si ya se conoce su id (el
/// del acuerdo o el de la bandeja) se usa; si no, solo el dueño del local
/// puede abrirla (`partners_contactar`). El Partner no abre conversaciones: entra
/// por el acuerdo o por la bandeja.
///
/// Los mensajes llegan en vivo (Realtime con sondeo de respaldo, ver
/// `lecturaEnVivo`), y "mío" lo decide el servidor.
class FuenteChatPartnersServidor implements FuenteChat {
  FuenteChatPartnersServidor({
    required this.repositorio,
    required this.localId,
    required this.partnerId,
    required this.puedeContactar,
    required this.miId,
    this.conversacionId,
    this.alLeer,
  });

  final RepositorioPartners repositorio;
  final String localId;
  final String partnerId;

  /// Si quien llama es el dueño del local (el único que abre conversaciones).
  final bool puedeContactar;

  /// El id de esta cuenta: respaldo si un mensaje no trae `mio`.
  final String miId;

  /// Se llama después de marcar como leído, para refrescar los contadores.
  final void Function()? alLeer;

  /// La conversación, si ya se sabe (la del acuerdo o la de la bandeja).
  String? conversacionId;
  Future<String>? _resolviendo;
  final _invitaciones = <String, String>{};

  /// Si ese mensaje es una invitación, de qué acuerdo.
  String? acuerdoDe(String mensajeId) => _invitaciones[mensajeId];

  Future<String> _resolver() {
    final ya = conversacionId;
    if (ya != null) return Future.value(ya);
    return _resolviendo ??= _abrir().whenComplete(() => _resolviendo = null);
  }

  Future<String> _abrir() async {
    if (!puedeContactar) {
      throw const FalloPartners(ErrorPartners(ProblemaAcuerdo.sinPermiso));
    }
    return conversacionId = await repositorio.contactar(localId, partnerId);
  }

  List<MensajePedido> _comoMensajes(List<MensajePartners> lista) => [
    for (final m in lista)
      () {
        if (m.acuerdoId case final id?) _invitaciones[m.id] = id;
        return MensajePedido(
          id: m.id,
          autorId: m.autorId,
          autorNombre: m.autorNombre,
          mio: m.mio ?? (m.autorId == miId),
          cuerpo: m.cuerpo,
          creadoEn: m.creadoEn,
          leidoEn: m.leidoEn,
        );
      }(),
  ];

  @override
  Stream<List<MensajePedido>> escuchar() async* {
    final conversacion = await _resolver();
    yield* repositorio.escucharChat(conversacion).map(_comoMensajes);
  }

  /// Los errores salen tal cual (`PostgrestException`): la pantalla de chat
  /// ya sabe leer CONTENIDO_NO_PERMITIDO y MENSAJE_MUY_LARGO del mensaje.
  @override
  Future<void> enviar(String texto) async {
    final conversacion = await _resolver();
    await repositorio.enviarMensaje(conversacion, texto);
  }

  @override
  Future<void> marcarLeidos() async {
    // Sin conversación todavía (un dueño que aún no escribió) no hay nada
    // que marcar, y no se abre una solo por mirar.
    final conversacion = conversacionId;
    if (conversacion == null) return;
    await repositorio.marcarLeidos(conversacion);
    alLeer?.call();
  }
}
