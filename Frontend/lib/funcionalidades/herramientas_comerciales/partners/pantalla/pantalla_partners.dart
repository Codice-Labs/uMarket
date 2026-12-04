import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/hueco_barra_navegacion.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/registro_partners.dart';
import '../modelos/modelos_partners.dart';
import '../partners_compartido.dart';
import 'chat_partners.dart';
import 'pantalla_inscripcion_partner.dart';
import 'pantalla_jornada.dart';
import 'piezas_partners.dart';

/// La pestaña Partners de la barra: la experiencia del estudiante.
///
/// Sin inscripción, qué es y "Inscribirme". Inscrito, su jornada de hoy,
/// lo que le ofrecieron, sus colaboraciones y su disponibilidad. Nunca ve
/// puntajes: ni los suyos ni los de otros. Contratar es cosa de Mi local.
class PantallaPartners extends StatefulWidget {
  const PantallaPartners({this.registro, this.comoPestana = true, super.key});

  final RegistroPartners? registro;

  /// En la barra de abajo: sin AppBar y con hueco para la barra flotante.
  final bool comoPestana;

  @override
  State<PantallaPartners> createState() => _PantallaPartnersState();
}

class _PantallaPartnersState extends State<PantallaPartners>
    with AutomaticKeepAliveClientMixin {
  late final _r = widget.registro ?? PartnersCompartido.registro;

  @override
  bool get wantKeepAlive => widget.comoPestana;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cuerpo = ListenableBuilder(
      listenable: _r,
      builder: (context, _) => CustomScrollView(
        slivers: [
          if (widget.comoPestana) const SliverToBoxAdapter(child: _Cabecera()),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              18,
              widget.comoPestana ? 18 : 6,
              18,
              huecoBarraNavegacion(context),
            ),
            sliver: SliverToBoxAdapter(
              child: ContenidoCentrado(
                anchoMaximo: 680,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  layoutBuilder: (actual, previos) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previos, ?actual],
                  ),
                  child: _r.estoyInscrito
                      ? _Inscrito(key: const ValueKey('si'), registro: _r)
                      : _Presentacion(key: const ValueKey('no'), registro: _r),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (widget.comoPestana) {
      // Material y no ColoredBox: los paneles tienen InkWell.
      return Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: cuerpo,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Umarket Partners')),
      body: cuerpo,
    );
  }
}

class _Cabecera extends StatelessWidget {
  const _Cabecera();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: ConfiguracionTema.azulNoche,
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
      child: ContenidoCentrado(
        anchoMaximo: 680,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Umarket Partners',
              style: TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w900,
                letterSpacing: -.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Trabaja por jornadas en los locales del campus.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: .78),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ============================================================ Sin inscribir

class _Presentacion extends StatelessWidget {
  const _Presentacion({required this.registro, super.key});

  final RegistroPartners registro;

  static const _puntos = [
    (
      Icons.event_available_rounded,
      'Tú pones los días y las horas',
      'Los locales solo te proponen jornadas dentro de lo que declaras.',
    ),
    (
      Icons.forum_rounded,
      'Te escriben por el chat',
      'Hablan los detalles y te mandan una invitación. Nada cuenta hasta '
          'que la aceptas.',
    ),
    (
      Icons.payments_rounded,
      'Cobras lo que acuerdan',
      'Un pago por día, el que figura en la invitación.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, (icono, titulo, texto)) in _puntos.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AparicionEscalonada(
            orden: i,
            child: PanelComercial(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: context.colorPrincipal.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icono, color: context.colorTexto, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
                          style: TextStyle(
                            color: context.colorTexto,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          texto,
                          style: TextStyle(
                            color: context.colorTextoSuave,
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      const SizedBox(height: 12),
      BotonPrincipalAncho(
        texto: 'Inscribirme',
        icono: Icons.handshake_rounded,
        alTocar: () {
          RetroalimentacionHaptica.accion();
          Navigator.of(context).push(PantallaInscripcionPartner.ruta(registro));
        },
      ),
      const SizedBox(height: 10),
      const Center(
        child: AvisoDatosEjemplo(texto: 'Por ahora, locales de ejemplo'),
      ),
    ],
  );
}

// ============================================================ Inscrito

class _Inscrito extends StatelessWidget {
  const _Inscrito({required this.registro, super.key});

  final RegistroPartners registro;

  void _abrirChat(BuildContext context, Acuerdo a) => abrirChatPartners(
    context,
    registro: registro,
    local: a.local,
    partnerId: RegistroPartners.yoId,
    comoLocal: false,
  );

  Future<void> _opciones(BuildContext context, Acuerdo a) async {
    final accion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.forum_outlined),
              title: Text('Escribir a ${a.local.nombre}'),
              onTap: () => Navigator.of(context).pop('chat'),
            ),
            ListTile(
              leading: Icon(Icons.close_rounded, color: colorAlerta(context)),
              title: Text(
                'Cancelar colaboración',
                style: TextStyle(color: colorAlerta(context)),
              ),
              subtitle: const Text('Esas horas vuelven a quedar libres.'),
              onTap: () => Navigator.of(context).pop('cancelar'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    if (accion == 'chat') _abrirChat(context, a);
    if (accion == 'cancelar') {
      registro.cancelar(a.id);
      mostrarAviso(context, 'Colaboración cancelada.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = registro;
    final yo = r.miPerfil!;
    final mios = r.delPartner(RegistroPartners.yoId);
    final invitaciones = [
      for (final a in mios)
        if (a.estado == EstadoAcuerdo.invitada) a,
    ];
    final vigentes = [
      for (final a in mios)
        if (r.estadoVisible(a) == EstadoAcuerdo.aceptada) a,
    ];
    final hoy = r.jornadaDeHoy(partnerId: RegistroPartners.yoId);
    var orden = 0;
    Widget entra(Widget w) => AparicionEscalonada(orden: orden++, child: w);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hoy != null)
          entra(
            ListenableBuilder(
              listenable: r.jornada(hoy),
              builder: (context, _) => TarjetaJornadaHoy(
                titulo: 'Hoy en ${hoy.local.nombre}',
                detalle: hoy.horario.texto,
                totalBs: r.jornada(hoy).total(),
                alTocar: () => Navigator.of(context).push(
                  PantallaJornada.ruta(
                    jornada: r.jornada(hoy),
                    partnerNombre: yo.nombre,
                    local: hoy.local.nombre,
                    inicio: DateTime(
                      r.hoy.year,
                      r.hoy.month,
                      r.hoy.day,
                      hoy.horario.desde,
                    ),
                    esPropietario: false,
                  ),
                ),
              ),
            ),
          ),
        if (invitaciones.isNotEmpty) ...[
          SubtituloComercial(
            invitaciones.length == 1
                ? 'Una invitación'
                : '${invitaciones.length} invitaciones',
            arriba: hoy == null ? 0 : 22,
          ),
          for (final a in invitaciones)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: entra(
                TarjetaAcuerdo(
                  titulo: a.local.nombre,
                  acuerdo: a,
                  estado: a.estado,
                  alTocar: () => _abrirChat(context, a),
                ),
              ),
            ),
        ],
        SubtituloComercial(
          'Mis colaboraciones',
          arriba: hoy == null && invitaciones.isEmpty ? 0 : 22,
        ),
        if (vigentes.isEmpty)
          const VacioComercial(
            icono: Icons.handshake_outlined,
            texto: 'Cuando aceptes una invitación, aparece aquí.',
          )
        else
          for (final a in vigentes)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: entra(
                TarjetaAcuerdo(
                  titulo: a.local.nombre,
                  acuerdo: a,
                  estado: r.estadoVisible(a),
                  alTocar: () => _opciones(context, a),
                ),
              ),
            ),
        SubtituloComercial(
          'Libre esta semana',
          accion: 'Editar',
          alTocarAccion: () => Navigator.of(
            context,
          ).push(PantallaInscripcionPartner.ruta(r, soloDisponibilidad: true)),
        ),
        entra(
          PanelComercial(
            child: LibreProximaSemana(
              dias: r.proximaSemana(RegistroPartners.yoId),
            ),
          ),
        ),
        const SubtituloComercial('Lo que ven los locales'),
        entra(_MiPerfil(perfil: yo)),
      ],
    );
  }
}

/// Su currículum como lo ve un local, sin puntajes.
class _MiPerfil extends StatelessWidget {
  const _MiPerfil({required this.perfil});

  final PerfilPartner perfil;

  @override
  Widget build(BuildContext context) => PanelComercial(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            FotoCarnet(foto: perfil.foto, ancho: 60),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    perfil.nombre,
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    perfil.carrera,
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Espera ${formatoBs(perfil.pagoDiarioBs)} por día',
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          perfil.presentacion,
          style: TextStyle(color: context.colorTexto, fontSize: 13.5),
        ),
        const SizedBox(height: 10),
        ChipsHabilidades(
          elegidas: perfil.habilidades,
          otras: perfil.otrasHabilidades,
        ),
      ],
    ),
  );
}
