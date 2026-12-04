import 'datos/registro_partners.dart';
import 'pantalla/chat_partners.dart';

/// El registro que comparten la pestaña, Mi local y las insignias, ya
/// conectado para que un aviso abra su conversación.
abstract final class PartnersCompartido {
  static RegistroPartners get registro {
    final r = RegistroPartners.instancia;
    r.abrirChat ??= (context, a) => abrirChatPartners(
      context,
      registro: r,
      local: a.local,
      partnerId: a.partnerId,
      comoLocal: a.partnerId != RegistroPartners.yoId,
    );
    return r;
  }
}
