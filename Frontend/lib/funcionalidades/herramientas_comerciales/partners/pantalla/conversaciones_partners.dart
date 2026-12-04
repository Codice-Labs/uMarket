import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import 'chat_partners.dart';
import 'piezas_partners.dart';

/// Mantiene la bandeja al día mientras una pantalla la muestra: la pide al
/// abrir y se suscribe a los cambios. Lo que llega se lee de
/// `registro.conversaciones`.
mixin _BandejaAlDia<T extends StatefulWidget> on State<T> {
  FuentePartners get registroBandeja;
  StreamSubscription<List<ConversacionPartners>>? _suscripcion;

  @override
  void initState() {
    super.initState();
    unawaited(registroBandeja.cargarBandeja());
    _suscripcion = registroBandeja.escucharBandeja().listen(
      (_) {},
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    unawaited(_suscripcion?.cancel());
    super.dispose();
  }
}

/// "Mensajes" en la pestaña del estudiante: sus conversaciones con los
/// locales, con los no leídos marcados.
class SeccionMensajesPartners extends StatefulWidget {
  const SeccionMensajesPartners({required this.registro, super.key});

  final FuentePartners registro;

  @override
  State<SeccionMensajesPartners> createState() =>
      _SeccionMensajesPartnersState();
}

class _SeccionMensajesPartnersState extends State<SeccionMensajesPartners>
    with _BandejaAlDia<SeccionMensajesPartners> {
  @override
  FuentePartners get registroBandeja => widget.registro;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.registro,
    builder: (context, _) {
      final r = widget.registro;
      final mias = [
        for (final c in r.conversaciones)
          if (c.partnerId == r.miId) c,
      ];
      final sinLeer = mias.fold(0, (s, c) => s + c.sinLeer);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SubtituloComercial(
            sinLeer == 0 ? 'Mensajes' : 'Mensajes ($sinLeer sin leer)',
          ),
          if (mias.isEmpty)
            const VacioComercial(
              icono: Icons.forum_outlined,
              texto:
                  'Cuando un local te escriba, la conversación aparece aquí.',
            )
          else
            for (final c in mias)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FilaConversacion(
                  registro: r,
                  conversacion: c,
                  comoLocal: false,
                ),
              ),
        ],
      );
    },
  );
}

/// Las conversaciones de un local con sus Partners (se llega desde el ícono
/// de la barra de Mi local).
class PantallaConversacionesPartners extends StatefulWidget {
  const PantallaConversacionesPartners({
    required this.registro,
    required this.local,
    super.key,
  });

  final FuentePartners registro;
  final LocalContratante local;

  static Route<void> ruta(FuentePartners registro, LocalContratante local) =>
      MaterialPageRoute<void>(
        builder: (_) =>
            PantallaConversacionesPartners(registro: registro, local: local),
      );

  @override
  State<PantallaConversacionesPartners> createState() =>
      _PantallaConversacionesPartnersState();
}

class _PantallaConversacionesPartnersState
    extends State<PantallaConversacionesPartners>
    with _BandejaAlDia<PantallaConversacionesPartners> {
  @override
  FuentePartners get registroBandeja => widget.registro;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mensajes de Partners')),
    body: ListenableBuilder(
      listenable: widget.registro,
      builder: (context, _) {
        final r = widget.registro;
        final lista = [
          for (final c in r.conversaciones)
            if (c.local.id == widget.local.id) c,
        ];
        return RefreshIndicator(
          onRefresh: r.cargarBandeja,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              18,
              6,
              18,
              28 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              ContenidoCentrado(
                anchoMaximo: 680,
                child: lista.isEmpty
                    ? const VacioComercial(
                        icono: Icons.forum_outlined,
                        texto:
                            'Todavía no hay conversaciones. Escríbele a un '
                            'Partner desde su perfil.',
                      )
                    : Column(
                        children: [
                          for (final c in lista)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: FilaConversacion(
                                registro: r,
                                conversacion: c,
                                comoLocal: true,
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// El ícono de mensajes de la barra del local, con cuántos hay sin leer.
class BotonMensajesPartners extends StatelessWidget {
  const BotonMensajesPartners({
    required this.registro,
    required this.local,
    super.key,
  });

  final FuentePartners registro;
  final LocalContratante local;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: registro,
    builder: (context, _) {
      final sinLeer = registro.conversaciones
          .where((c) => c.local.id == local.id)
          .fold(0, (s, c) => s + c.sinLeer);
      return IconButton(
        tooltip: sinLeer == 0
            ? 'Mensajes de Partners'
            : 'Mensajes de Partners, $sinLeer sin leer',
        onPressed: () => Navigator.of(
          context,
        ).push(PantallaConversacionesPartners.ruta(registro, local)),
        icon: Badge(
          isLabelVisible: sinLeer > 0,
          label: Text('$sinLeer'),
          child: const Icon(Icons.forum_outlined),
        ),
      );
    },
  );
}

/// Una conversación de la bandeja: con quién, lo último que se dijo y los
/// mensajes sin leer.
class FilaConversacion extends StatelessWidget {
  const FilaConversacion({
    required this.registro,
    required this.conversacion,
    required this.comoLocal,
    super.key,
  });

  final FuentePartners registro;
  final ConversacionPartners conversacion;

  /// Si quien mira es el dueño del local (ve al Partner) o el estudiante (ve
  /// al local).
  final bool comoLocal;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    final titulo = comoLocal ? c.partnerNombre : c.local.nombre;
    final ruta = c.partnerFotoPath;
    final foto = ruta != null && ruta.isNotEmpty
        ? FotoPartner.remota(ruta)
        : registro.perfil(c.partnerId)?.foto;
    final cuando = c.ultimoMensajeEn;
    final sinLeer = c.sinLeer;
    return Semantics(
      button: true,
      label: sinLeer == 0
          ? 'Conversación con $titulo'
          : 'Conversación con $titulo, $sinLeer sin leer',
      excludeSemantics: true,
      child: PanelTocable(
        alTocar: () => abrirChatPartners(
          context,
          registro: registro,
          local: c.local,
          partnerId: c.partnerId,
          comoLocal: comoLocal,
          conversacionId: c.id,
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            if (comoLocal && foto != null)
              FotoCarnet(foto: foto, ancho: 44, fuente: registro)
            else
              AvatarIniciales(
                nombre: titulo.isEmpty ? '?' : titulo,
                color: ConfiguracionTema.salvia,
                tamano: 44,
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    c.ultimoCuerpo ?? 'Sin mensajes todavía',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: sinLeer > 0
                          ? context.colorTexto
                          : context.colorTextoSuave,
                      fontSize: 13,
                      fontWeight: sinLeer > 0
                          ? FontWeight.w800
                          : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (cuando != null)
                  Text(
                    haceCuanto(cuando, ahora: registro.hoy),
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 11.5,
                    ),
                  ),
                if (sinLeer > 0) ...[
                  const SizedBox(height: 4),
                  _ContadorNoLeidos(cantidad: sinLeer),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ContadorNoLeidos extends StatelessWidget {
  const _ContadorNoLeidos({required this.cantidad});

  final int cantidad;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: context.colorPrincipal,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Text(
      cantidad > 99 ? '99+' : '$cantidad',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: context.colorSobrePrincipal,
        fontSize: 12,
        fontWeight: FontWeight.w900,
      ),
    ),
  );
}
