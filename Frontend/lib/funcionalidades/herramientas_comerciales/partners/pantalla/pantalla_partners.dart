import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/hueco_barra_navegacion.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../../../elementos_compartidos/sesion/sesion_usuario.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../diseno/fallo_partners.dart';
import '../modelos/modelos_partners.dart';
import '../partners_compartido.dart';
import 'acciones_partners.dart';
import 'chat_partners.dart';
import 'conversaciones_partners.dart';
import 'pantalla_inscripcion_partner.dart';
import 'piezas_partners.dart';
import 'tarjeta_jornada_de_hoy.dart';

/// La pestaña Partners de la barra: la experiencia del estudiante.
///
/// Sin inscripción, qué es y "Inscribirme". Inscrito, su jornada de hoy,
/// lo que le ofrecieron, sus colaboraciones y su disponibilidad. Nunca ve
/// puntajes: ni los suyos ni los de otros. Contratar es cosa de Mi local.
class PantallaPartners extends StatefulWidget {
  const PantallaPartners({this.registro, this.comoPestana = true, super.key});

  final FuentePartners? registro;

  /// En la barra de abajo: sin AppBar y con hueco para la barra flotante.
  final bool comoPestana;

  @override
  State<PantallaPartners> createState() => _PantallaPartnersState();
}

class _PantallaPartnersState extends State<PantallaPartners>
    with AutomaticKeepAliveClientMixin {
  late final _r = widget.registro ?? PartnersCompartido.registro;

  /// Hasta pedir los datos por primera vez se ve la carga, no la
  /// presentación (que sería falso para quien ya está inscrito).
  var _pidio = false;

  @override
  bool get wantKeepAlive => widget.comoPestana;

  @override
  void initState() {
    super.initState();
    // Después de armar la pantalla: pedir avisa a quien escucha el registro.
    scheduleMicrotask(() {
      if (!mounted) return;
      setState(() => _pidio = true);
      unawaited(_r.cargarEstudiante());
    });
  }

  Future<void> _refrescar() async {
    await _r.recargar();
    if (mounted && _r.falloCarga != null) {
      mostrarAviso(context, textoDeFalloPartners(_r.falloCarga));
    }
  }

  Widget _contenido() {
    final r = _r;
    if (r.estoyInscrito) {
      return _Inscrito(key: const ValueKey('si'), registro: r);
    }
    if (!_pidio || (r.cargando && r.miPerfil == null)) {
      return const EsqueletoComercial(
        key: ValueKey('carga'),
        bloques: [92, 92, 92],
      );
    }
    if (r.falloCarga != null && r.miPerfil == null) {
      return FalloPartnersPanel(
        key: const ValueKey('fallo'),
        error: r.falloCarga,
        alReintentar: () => unawaited(r.recargar()),
      );
    }
    if (r.deBaja) return _DeBaja(key: const ValueKey('baja'), registro: r);
    return _Presentacion(key: const ValueKey('no'), registro: r);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cuerpo = ListenableBuilder(
      listenable: _r,
      builder: (context, _) => RefreshIndicator(
        onRefresh: _refrescar,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (widget.comoPestana)
              const SliverToBoxAdapter(child: _Cabecera()),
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
                    child: _contenido(),
                  ),
                ),
              ),
            ),
          ],
        ),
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

  final FuentePartners registro;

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
      if (SesionUsuario.instancia.perfil?.esCuentaUpsa ?? false)
        const VacioComercial(
          icono: Icons.school_outlined,
          texto: 'Partners es para cuentas de estudiante.',
        )
      else
        BotonPrincipalAncho(
          texto: 'Inscribirme',
          icono: Icons.handshake_rounded,
          alTocar: () {
            RetroalimentacionHaptica.accion();
            Navigator.of(
              context,
            ).push(PantallaInscripcionPartner.ruta(registro));
          },
        ),
      if (registro.esSimulado) ...[
        const SizedBox(height: 10),
        const Center(
          child: AvisoDatosEjemplo(texto: 'Por ahora, locales de ejemplo'),
        ),
      ],
    ],
  );
}

/// Quien se dio de baja: su perfil sigue guardado y puede volver.
class _DeBaja extends StatefulWidget {
  const _DeBaja({required this.registro, super.key});

  final FuentePartners registro;

  @override
  State<_DeBaja> createState() => _DeBajaState();
}

class _DeBajaState extends State<_DeBaja> {
  var _volviendo = false;

  Future<void> _reactivar() async {
    if (_volviendo) return;
    setState(() => _volviendo = true);
    RetroalimentacionHaptica.accion();
    final ok = await accionPartners(
      context,
      widget.registro.reactivar,
      exito: 'Volviste a Partners.',
    );
    if (mounted && !ok) setState(() => _volviendo = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const VacioComercial(
        icono: Icons.pause_circle_outline_rounded,
        texto:
            'Te diste de baja de Partners. Los locales ya no te ven, pero tu '
            'perfil quedó guardado.',
      ),
      const SizedBox(height: 14),
      BotonPrincipalAncho(
        texto: _volviendo ? 'Volviendo…' : 'Volver a Partners',
        icono: Icons.handshake_rounded,
        alTocar: _volviendo ? null : _reactivar,
      ),
    ],
  );
}

// ============================================================ Inscrito

class _Inscrito extends StatelessWidget {
  const _Inscrito({required this.registro, super.key});

  final FuentePartners registro;

  void _abrirChat(BuildContext context, Acuerdo a) => abrirChatPartners(
    context,
    registro: registro,
    local: a.local,
    partnerId: registro.miId,
    comoLocal: false,
    conversacionId: a.conversacionId,
  );

  Future<void> _darmeDeBaja(BuildContext context) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Darte de baja de Partners?'),
        content: const Text(
          'Los locales dejarán de verte y no podrán invitarte. Tu perfil '
          'queda guardado y puedes volver cuando quieras.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              'Darme de baja',
              style: TextStyle(color: colorAlerta(context)),
            ),
          ),
        ],
      ),
    );
    if (seguro != true || !context.mounted) return;
    // Si tiene colaboraciones vigentes, el aviso dice que las termine antes.
    await accionPartners(context, registro.darmeDeBaja);
  }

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
      await accionPartners(
        context,
        () => registro.cancelar(a.id),
        exito: 'Colaboración cancelada.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = registro;
    final yo = r.miPerfil!;
    final mios = r.delPartner(r.miId);
    // Lo que se ve, no lo que dice la fila: una invitación vencida figura
    // cancelada y no se puede aceptar.
    final invitaciones = [
      for (final a in mios)
        if (r.estadoVisible(a) == EstadoAcuerdo.invitada) a,
    ];
    final vigentes = [
      for (final a in mios)
        if (r.estadoVisible(a) == EstadoAcuerdo.aceptada) a,
    ];
    final hoy = r.jornadasDeHoy(partnerId: r.miId);
    var orden = 0;
    Widget entra(Widget w) => AparicionEscalonada(orden: orden++, child: w);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in hoy)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: entra(
              TarjetaJornadaDeHoy(
                key: ValueKey('hoy-${a.id}'),
                registro: r,
                acuerdo: a,
                esPropietario: false,
              ),
            ),
          ),
        if (invitaciones.isNotEmpty) ...[
          SubtituloComercial(
            invitaciones.length == 1
                ? 'Una invitación'
                : '${invitaciones.length} invitaciones',
            arriba: hoy.isEmpty ? 0 : 12,
          ),
          for (final a in invitaciones)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: entra(
                TarjetaAcuerdo(
                  titulo: a.local.nombre,
                  acuerdo: a,
                  estado: r.estadoVisible(a),
                  alTocar: () => _abrirChat(context, a),
                ),
              ),
            ),
        ],
        SubtituloComercial(
          'Mis colaboraciones',
          arriba: hoy.isEmpty && invitaciones.isEmpty ? 0 : 22,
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
        entra(SeccionMensajesPartners(registro: r)),
        SubtituloComercial(
          'Libre esta semana',
          accion: 'Editar',
          alTocarAccion: () => Navigator.of(
            context,
          ).push(PantallaInscripcionPartner.ruta(r, soloDisponibilidad: true)),
        ),
        entra(
          PanelComercial(
            child: LibreProximaSemana(dias: r.proximaSemana(r.miId)),
          ),
        ),
        SubtituloComercial(
          'Lo que ven los locales',
          accion: 'Editar',
          alTocarAccion: () => Navigator.of(
            context,
          ).push(PantallaInscripcionPartner.ruta(r, editar: true)),
        ),
        entra(_MiPerfil(perfil: yo, fuente: r)),
        const SizedBox(height: 18),
        Center(
          child: TextButton(
            onPressed: () => _darmeDeBaja(context),
            style: TextButton.styleFrom(
              minimumSize: const Size(160, 48),
              foregroundColor: context.colorTextoSuave,
            ),
            child: const Text('Darme de baja de Partners'),
          ),
        ),
      ],
    );
  }
}

/// Su currículum como lo ve un local, sin puntajes.
class _MiPerfil extends StatelessWidget {
  const _MiPerfil({required this.perfil, required this.fuente});

  final PerfilPartner perfil;
  final FuentePartners fuente;

  @override
  Widget build(BuildContext context) => PanelComercial(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            FotoCarnet(foto: perfil.foto, ancho: 60, fuente: fuente),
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
