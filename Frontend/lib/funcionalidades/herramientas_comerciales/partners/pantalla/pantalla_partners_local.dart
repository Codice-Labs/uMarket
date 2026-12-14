import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../diseno/fallo_partners.dart';
import '../modelos/modelos_partners.dart';
import '../partners_compartido.dart';
import 'acciones_partners.dart';
import 'chat_partners.dart';
import 'conversaciones_partners.dart';
import 'panel_valorar_jornada.dart';
import 'piezas_partners.dart';
import 'tarjeta_jornada_de_hoy.dart';

/// Partners desde Mi local: el único lugar donde se busca y se contrata.
///
/// Solo llega quien tiene un local (Mi local ya lo exige). Con backend, el
/// servidor tiene que comprobar también que es su dueño.
class PantallaPartnersLocal extends StatefulWidget {
  const PantallaPartnersLocal({required this.local, this.registro, super.key});

  final LocalContratante local;
  final FuentePartners? registro;

  static Route<void> ruta(LocalContratante local) => MaterialPageRoute<void>(
    builder: (_) => PantallaPartnersLocal(local: local),
  );

  @override
  State<PantallaPartnersLocal> createState() => _PantallaPartnersLocalState();
}

class _PantallaPartnersLocalState extends State<PantallaPartnersLocal> {
  late final _r = widget.registro ?? PartnersCompartido.registro;

  /// Hasta pedir los datos por primera vez se ve la carga, no una lista
  /// vacía (que sería falso).
  var _pidio = false;

  @override
  void initState() {
    super.initState();
    // Después de armar la pantalla: pedir avisa a quien escucha el registro.
    scheduleMicrotask(() {
      if (!mounted) return;
      setState(() => _pidio = true);
      unawaited(_r.cargarLocal(widget.local));
      unawaited(_r.cargarBandeja());
    });
  }

  Future<void> _refrescar() async {
    await _r.recargar();
    if (mounted && _r.falloCarga != null) {
      mostrarAviso(context, textoDeFalloPartners(_r.falloCarga));
    }
  }

  /// Una invitación sin respuesta: escribirle al Partner o retirarla.
  Future<void> _opcionesInvitacion(BuildContext context, Acuerdo a) async {
    final nombre = _r.perfil(a.partnerId)?.primerNombre ?? 'tu Partner';
    final accion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.forum_outlined),
              title: Text('Escribir a $nombre'),
              onTap: () => Navigator.of(context).pop('chat'),
            ),
            ListTile(
              leading: Icon(Icons.close_rounded, color: colorAlerta(context)),
              title: Text(
                'Retirar invitación',
                style: TextStyle(color: colorAlerta(context)),
              ),
              subtitle: Text('$nombre ya no podrá aceptarla.'),
              onTap: () => Navigator.of(context).pop('retirar'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (accion) {
      case 'chat':
        unawaited(
          abrirChatPartners(
            context,
            registro: _r,
            local: widget.local,
            partnerId: a.partnerId,
            comoLocal: true,
            conversacionId: a.conversacionId,
          ),
        );
      case 'retirar':
        await accionPartners(
          context,
          () => _r.retirarInvitacion(a.id),
          exito: 'Invitación retirada.',
        );
    }
  }

  Future<void> _opciones(BuildContext context, Acuerdo a) async {
    final nombre = _r.perfil(a.partnerId)?.primerNombre ?? 'tu Partner';
    final accion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.forum_outlined),
              title: Text('Escribir a $nombre'),
              onTap: () => Navigator.of(context).pop('chat'),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: const Text('Ver perfil'),
              onTap: () => Navigator.of(context).pop('perfil'),
            ),
            ListTile(
              leading: Icon(Icons.close_rounded, color: colorAlerta(context)),
              title: Text(
                'Terminar colaboración',
                style: TextStyle(color: colorAlerta(context)),
              ),
              subtitle: Text('$nombre vuelve a tener esas horas libres.'),
              onTap: () => Navigator.of(context).pop('terminar'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (accion) {
      case 'chat':
        abrirChatPartners(
          context,
          registro: _r,
          local: widget.local,
          partnerId: a.partnerId,
          comoLocal: true,
          conversacionId: a.conversacionId,
        );
      case 'perfil':
        Navigator.of(context).push(
          PantallaPerfilPartner.ruta(
            registro: _r,
            local: widget.local,
            partnerId: a.partnerId,
          ),
        );
      case 'terminar':
        await accionPartners(
          context,
          () => _r.terminar(a.id),
          exito: 'Colaboración terminada.',
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Umarket Partners'),
      actions: [BotonMensajesPartners(registro: _r, local: widget.local)],
    ),
    body: ListenableBuilder(
      listenable: _r,
      builder: (context, _) {
        final acuerdos = _r.delLocal(widget.local.id);
        // Lo que se ve, no lo que dice la fila: una invitación vencida figura
        // cancelada y ya no espera nada.
        final vigentes = [
          for (final a in acuerdos)
            if (_r.estadoVisible(a) == EstadoAcuerdo.aceptada) a,
        ];
        final esperando = [
          for (final a in acuerdos)
            if (_r.estadoVisible(a) == EstadoAcuerdo.invitada) a,
        ];
        final hoy = _r.jornadasDeHoy(localId: widget.local.id);
        final directorio = [..._r.directorio]
          ..sort(
            (a, b) => _r
                .horasLibresSemana(b.id)
                .compareTo(_r.horasLibresSemana(a.id)),
          );
        final sinDatos = acuerdos.isEmpty && directorio.isEmpty;
        var orden = 0;
        Widget entra(Widget w) => AparicionEscalonada(orden: orden++, child: w);
        final Widget cuerpo;
        if (sinDatos && (!_pidio || _r.cargando)) {
          cuerpo = const EsqueletoComercial(bloques: [92, 92, 92, 92]);
        } else if (sinDatos && _r.falloCarga != null) {
          cuerpo = FalloPartnersPanel(
            error: _r.falloCarga,
            alReintentar: () => unawaited(_r.recargar()),
          );
        } else {
          cuerpo = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_r.esSimulado) ...[
                const Center(
                  child: AvisoDatosEjemplo(
                    texto: 'Perfiles de ejemplo, con fotos de demostración',
                  ),
                ),
                const SizedBox(height: 10),
              ],
              for (final a in hoy)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: entra(
                    TarjetaJornadaDeHoy(
                      key: ValueKey('hoy-${a.id}'),
                      registro: _r,
                      acuerdo: a,
                      esPropietario: true,
                    ),
                  ),
                ),
              SubtituloComercial('Mis Partners', arriba: hoy.isEmpty ? 4 : 12),
              if (vigentes.isEmpty)
                const VacioComercial(
                  icono: Icons.handshake_outlined,
                  texto: 'Cuando alguien acepte tu invitación, aparece aquí.',
                )
              else
                for (final a in vigentes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: entra(
                      TarjetaAcuerdo(
                        titulo: a.partnerNombre,
                        acuerdo: a,
                        estado: _r.estadoVisible(a),
                        foto: fotoDeAcuerdo(_r, a),
                        fuente: _r,
                        alTocar: () => _opciones(context, a),
                      ),
                    ),
                  ),
              if (esperando.isNotEmpty) ...[
                const SubtituloComercial('Esperando respuesta'),
                for (final a in esperando)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: entra(
                      TarjetaAcuerdo(
                        titulo: a.partnerNombre,
                        acuerdo: a,
                        estado: _r.estadoVisible(a),
                        foto: fotoDeAcuerdo(_r, a),
                        fuente: _r,
                        alTocar: () => _opcionesInvitacion(context, a),
                      ),
                    ),
                  ),
              ],
              if (!_r.esSimulado)
                JornadasPorValorar(
                  key: const ValueKey('por-valorar'),
                  registro: _r,
                  localId: widget.local.id,
                ),
              const SubtituloComercial('Buscar Partners'),
              if (directorio.isEmpty)
                const VacioComercial(
                  icono: Icons.school_outlined,
                  texto: 'Todavía no hay estudiantes inscritos.',
                ),
              for (final p in directorio)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: entra(
                    _FilaDirectorio(
                      perfil: p,
                      fuente: _r,
                      libres: _r.proximaSemana(p.id),
                      alTocar: () => Navigator.of(context).push(
                        PantallaPerfilPartner.ruta(
                          registro: _r,
                          local: widget.local,
                          partnerId: p.id,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }
        return RefreshIndicator(
          onRefresh: _refrescar,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              18,
              6,
              18,
              28 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [ContenidoCentrado(anchoMaximo: 680, child: cuerpo)],
          ),
        );
      },
    ),
  );
}

class _FilaDirectorio extends StatelessWidget {
  const _FilaDirectorio({
    required this.perfil,
    required this.fuente,
    required this.libres,
    required this.alTocar,
  });

  final PerfilPartner perfil;
  final FuentePartners fuente;
  final List<(DateTime, List<Intervalo>)> libres;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = perfil;
    final horas = libres.fold(
      0,
      (s, d) => s + d.$2.fold(0, (t, i) => t + i.horas),
    );
    final dias = {
      for (final (fecha, tramos) in libres)
        if (tramos.isNotEmpty) fecha.weekday,
    };
    return PanelTocable(
      alTocar: alTocar,
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FotoCarnet(foto: p.foto, ancho: 56, fuente: fuente),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        p.nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colorTexto,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (p.valoraciones case final v?)
                      Estrellas(valor: v.promedio),
                  ],
                ),
                Text(
                  '${p.jornadas} jornadas hechas. '
                  '${formatoBs(p.pagoDiarioBs)} por día.',
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 8),
                DiasDisponibles(dias: dias),
                const SizedBox(height: 4),
                Text(
                  horas == 0
                      ? 'Sin horas libres esta semana'
                      : '$horas h libres esta semana',
                  style: TextStyle(
                    color: horas == 0
                        ? context.colorTextoSuave
                        : context.colorTexto,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// El perfil completo, como lo ve un local. Valoraciones agregadas, sin
/// comentarios. El botón es "Contactar": se habla primero.
class PantallaPerfilPartner extends StatelessWidget {
  const PantallaPerfilPartner({
    required this.registro,
    required this.local,
    required this.partnerId,
    super.key,
  });

  final FuentePartners registro;
  final LocalContratante local;
  final String partnerId;

  static Route<void> ruta({
    required FuentePartners registro,
    required LocalContratante local,
    required String partnerId,
  }) => MaterialPageRoute<void>(
    builder: (_) => PantallaPerfilPartner(
      registro: registro,
      local: local,
      partnerId: partnerId,
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: registro,
    builder: (context, _) {
      final p = registro.perfil(partnerId);
      return Scaffold(
        appBar: AppBar(),
        body: p == null
            ? const VacioComercial(
                icono: Icons.person_off_outlined,
                texto: 'Esta persona ya no está en Partners.',
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  18,
                  0,
                  18,
                  28 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  ContenidoCentrado(
                    anchoMaximo: 620,
                    child: _Perfil(
                      perfil: p,
                      fuente: registro,
                      libres: registro.proximaSemana(p.id),
                      alContactar: () => abrirChatPartners(
                        context,
                        registro: registro,
                        local: local,
                        partnerId: p.id,
                        comoLocal: true,
                      ),
                    ),
                  ),
                ],
              ),
      );
    },
  );
}

class _Perfil extends StatelessWidget {
  const _Perfil({
    required this.perfil,
    required this.fuente,
    required this.libres,
    required this.alContactar,
  });

  final PerfilPartner perfil;
  final FuentePartners fuente;
  final List<(DateTime, List<Intervalo>)> libres;
  final VoidCallback alContactar;

  @override
  Widget build(BuildContext context) {
    final p = perfil;
    final v = p.valoraciones;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            FotoCarnet(foto: p.foto, ancho: 104, fuente: fuente),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.nombre,
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      height: 1.15,
                    ),
                  ),
                  Text(
                    p.carrera,
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Espera ${formatoBs(p.pagoDiarioBs)} por día',
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        BotonPrincipalAncho(
          texto: 'Contactar',
          icono: Icons.forum_rounded,
          alTocar: alContactar,
        ),
        if (v != null) ...[
          SubtituloComercial('Valoraciones de los locales'),
          PanelComercial(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      formatoDecimal(v.promedio),
                      style: TextStyle(
                        color: context.colorTexto,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.star_rounded,
                      color: ConfiguracionTema.amarilloDorado,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'De ${v.cantidad} jornadas valoradas, '
                        '${p.jornadas} hechas.',
                        style: TextStyle(
                          color: context.colorTextoSuave,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _Nota('Puntualidad', v.puntualidad),
                _Nota('Trato', v.trato),
                _Nota('Ventas', v.ventas),
              ],
            ),
          ),
        ],
        const SubtituloComercial('Presentación'),
        Text(
          p.presentacion,
          style: TextStyle(
            color: context.colorTexto,
            fontSize: 14,
            height: 1.4,
          ),
        ),
        if (p.experiencia.isNotEmpty) ...[
          const SubtituloComercial('Experiencia comercial'),
          Text(
            p.experiencia,
            style: TextStyle(
              color: context.colorTexto,
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ],
        const SubtituloComercial('Habilidades'),
        ChipsHabilidades(elegidas: p.habilidades, otras: p.otrasHabilidades),
        const SubtituloComercial('Libre esta semana'),
        PanelComercial(child: LibreProximaSemana(dias: libres)),
      ],
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota(this.titulo, this.valor);

  final String titulo;
  final double valor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            titulo,
            style: TextStyle(color: context.colorTextoSuave, fontSize: 13.5),
          ),
        ),
        Estrellas(valor: valor),
      ],
    ),
  );
}
