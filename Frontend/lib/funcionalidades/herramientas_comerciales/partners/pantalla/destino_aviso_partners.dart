import 'package:flutter/material.dart';

import '../../../notificaciones/modelos/notificacion.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../logica/errores_partners.dart';
import '../modelos/modelos_partners.dart';
import '../partners_compartido.dart';
import 'chat_partners.dart';
import 'pantalla_partners.dart';
import 'pantalla_partners_local.dart';

/// A dónde lleva tocar un aviso de Partners dentro de la app.
sealed class DestinoAvisoPartners {
  const DestinoAvisoPartners();
}

/// El chat entre un local y un Partner.
final class ChatDeAviso extends DestinoAvisoPartners {
  const ChatDeAviso({
    required this.local,
    required this.partnerId,
    required this.comoLocal,
    this.conversacionId,
  });

  final LocalContratante local;
  final String partnerId;

  /// Quien toca el aviso es el dueño del local (y no el Partner).
  final bool comoLocal;
  final String? conversacionId;
}

/// Partners del estudiante.
final class PestanaEstudianteDeAviso extends DestinoAvisoPartners {
  const PestanaEstudianteDeAviso();
}

/// Partners de Mi local.
final class PestanaLocalDeAviso extends DestinoAvisoPartners {
  const PestanaLocalDeAviso(this.local);

  final LocalContratante local;
}

/// El acuerdo del aviso ya no existe o no es de esta cuenta.
final class AvisoSinDestinoPartners extends DestinoAvisoPartners {
  const AvisoSinDestinoPartners();
}

/// Decide a dónde lleva un aviso `partners_*`.
///
/// Con acuerdo (`acuerdo_id`): el mensaje abre el chat de ese acuerdo (por su
/// `conversacion_id`); lo demás (invitación, respuesta, jornada) abre la
/// pestaña de Partners que corresponde al papel de esta cuenta en el acuerdo:
/// Partner (estudiante) o dueño del local. Sin acuerdo, que es lo que trae un
/// mensaje de antes de cualquier invitación, se abre la conversación con
/// mensajes sin leer más reciente de la bandeja, y si no hay, la pestaña del
/// estudiante.
///
/// Lanza `FalloPartners` si no se pudo consultar (sin red, sesión vencida).
Future<DestinoAvisoPartners> resolverDestinoAvisoPartners(
  FuentePartners fuente,
  Notificacion aviso,
) async {
  final id = aviso.acuerdoId;
  if (id != null) {
    final a = await fuente.cargarAcuerdo(id);
    if (a == null) return const AvisoSinDestinoPartners();
    final comoLocal = a.partnerId != fuente.miId;
    final conversacion = a.conversacionId;
    // El Partner no abre conversaciones: solo entra por una que ya existe.
    final hayChat = conversacion != null || comoLocal || fuente.esSimulado;
    if (aviso.tipo == 'partners_mensaje' && hayChat) {
      return ChatDeAviso(
        local: a.local,
        partnerId: a.partnerId,
        comoLocal: comoLocal,
        conversacionId: conversacion,
      );
    }
    return comoLocal
        ? PestanaLocalDeAviso(a.local)
        : const PestanaEstudianteDeAviso();
  }

  if (aviso.tipo == 'partners_mensaje') {
    await fuente.cargarBandeja();
    for (final c in fuente.conversaciones) {
      if (c.sinLeer > 0) {
        return ChatDeAviso(
          local: c.local,
          partnerId: c.partnerId,
          comoLocal: c.partnerId != fuente.miId,
          conversacionId: c.id,
        );
      }
    }
  }
  return const PestanaEstudianteDeAviso();
}

/// Abre lo que anuncia un aviso de Partners.
Future<void> abrirAvisoPartners(
  BuildContext context,
  Notificacion aviso, {
  FuentePartners? fuente,
}) async {
  final f = fuente ?? PartnersCompartido.registro;
  final DestinoAvisoPartners destino;
  try {
    destino = await resolverDestinoAvisoPartners(f, aviso);
  } catch (error) {
    if (context.mounted) {
      mostrarAviso(context, traducirErrorPartners(error).texto);
    }
    return;
  }
  if (!context.mounted) return;
  switch (destino) {
    case ChatDeAviso d:
      await abrirChatPartners(
        context,
        registro: f,
        local: d.local,
        partnerId: d.partnerId,
        comoLocal: d.comoLocal,
        conversacionId: d.conversacionId,
      );
    case PestanaEstudianteDeAviso():
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PantallaPartners(registro: f, comoPestana: false),
        ),
      );
    case PestanaLocalDeAviso d:
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PantallaPartnersLocal(local: d.local, registro: f),
        ),
      );
    case AvisoSinDestinoPartners():
      mostrarAviso(context, 'Esto ya no está disponible.');
  }
}
