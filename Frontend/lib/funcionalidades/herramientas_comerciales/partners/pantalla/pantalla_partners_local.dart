import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/registro_partners.dart';
import '../modelos/modelos_partners.dart';
import '../partners_compartido.dart';
import 'chat_partners.dart';
import 'pantalla_jornada.dart';
import 'piezas_partners.dart';

/// Partners desde Mi local: el único lugar donde se busca y se contrata.
///
/// Solo llega quien tiene un local (Mi local ya lo exige). Con backend, el
/// servidor tiene que comprobar también que es su dueño.
class PantallaPartnersLocal extends StatefulWidget {
  const PantallaPartnersLocal({required this.local, this.registro, super.key});

  final LocalContratante local;
  final RegistroPartners? registro;

  static Route<void> ruta(LocalContratante local) => MaterialPageRoute<void>(
    builder: (_) => PantallaPartnersLocal(local: local),
  );

  @override
  State<PantallaPartnersLocal> createState() => _PantallaPartnersLocalState();
}

class _PantallaPartnersLocalState extends State<PantallaPartnersLocal> {
  late final _r = widget.registro ?? PartnersCompartido.registro;

  @override
  void initState() {
    super.initState();
    _r.prepararLocal(widget.local);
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
        _r.terminar(a.id);
        mostrarAviso(context, 'Colaboración terminada.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Umarket Partners')),
    body: ListenableBuilder(
      listenable: _r,
      builder: (context, _) {
        final acuerdos = _r.delLocal(widget.local.id);
        final vigentes = [
          for (final a in acuerdos)
            if (_r.estadoVisible(a) == EstadoAcuerdo.aceptada) a,
        ];
        final esperando = [
          for (final a in acuerdos)
            if (a.estado == EstadoAcuerdo.invitada) a,
        ];
        final hoy = _r.jornadaDeHoy(localId: widget.local.id);
        final directorio = [..._r.directorio]
          ..sort(
            (a, b) => _r
                .horasLibresSemana(b.id)
                .compareTo(_r.horasLibresSemana(a.id)),
          );
        var orden = 0;
        Widget entra(Widget w) => AparicionEscalonada(orden: orden++, child: w);
        return ListView(
          padding: EdgeInsets.fromLTRB(
            18,
            6,
            18,
            28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            ContenidoCentrado(
              anchoMaximo: 680,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: AvisoDatosEjemplo(
                      texto: 'Perfiles de ejemplo, con fotos de demostración',
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (hoy != null)
                    entra(
                      ListenableBuilder(
                        listenable: _r.jornada(hoy),
                        builder: (context, _) => TarjetaJornadaHoy(
                          titulo: '${hoy.partnerNombre} vende hoy',
                          detalle: hoy.horario.texto,
                          totalBs: _r.jornada(hoy).total(),
                          foto: _r.perfil(hoy.partnerId)?.foto,
                          alTocar: () => Navigator.of(context).push(
                            PantallaJornada.ruta(
                              jornada: _r.jornada(hoy),
                              partnerNombre: hoy.partnerNombre,
                              local: widget.local.nombre,
                              inicio: DateTime(
                                _r.hoy.year,
                                _r.hoy.month,
                                _r.hoy.day,
                                hoy.horario.desde,
                              ),
                              esPropietario: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  SubtituloComercial(
                    'Mis Partners',
                    arriba: hoy == null ? 4 : 22,
                  ),
                  if (vigentes.isEmpty)
                    const VacioComercial(
                      icono: Icons.handshake_outlined,
                      texto:
                          'Cuando alguien acepte tu invitación, aparece aquí.',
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
                            foto: _r.perfil(a.partnerId)?.foto,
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
                            estado: a.estado,
                            foto: _r.perfil(a.partnerId)?.foto,
                            alTocar: () => abrirChatPartners(
                              context,
                              registro: _r,
                              local: widget.local,
                              partnerId: a.partnerId,
                              comoLocal: true,
                            ),
                          ),
                        ),
                      ),
                  ],
                  const SubtituloComercial('Buscar Partners'),
                  for (final p in directorio)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: entra(
                        _FilaDirectorio(
                          perfil: p,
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
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _FilaDirectorio extends StatelessWidget {
  const _FilaDirectorio({
    required this.perfil,
    required this.libres,
    required this.alTocar,
  });

  final PerfilPartner perfil;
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
          FotoCarnet(foto: p.foto, ancho: 56),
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

  final RegistroPartners registro;
  final LocalContratante local;
  final String partnerId;

  static Route<void> ruta({
    required RegistroPartners registro,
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
    required this.libres,
    required this.alContactar,
  });

  final PerfilPartner perfil;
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
            FotoCarnet(foto: p.foto, ancho: 104),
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
