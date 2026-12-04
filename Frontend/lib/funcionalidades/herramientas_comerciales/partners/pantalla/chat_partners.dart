import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../../pedidos/modelos/mensaje_pedido.dart';
import '../../../pedidos/pantalla/pantalla_chat_pedido.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../datos/registro_partners.dart';
import '../logica/chat_partners_servidor.dart';
import '../modelos/modelos_partners.dart';
import 'acciones_partners.dart';
import 'piezas_partners.dart';

/// Los mensajes de Partners, servidos al chat de siempre. No es otro
/// sistema de mensajería: la pantalla es la misma de los pedidos.
class FuenteChatPartners implements FuenteChat {
  FuenteChatPartners({
    required this.registro,
    required this.localId,
    required this.partnerId,
    required this.yoId,
    required this.yoNombre,
  });

  final FuentePartners registro;
  final String localId;
  final String partnerId;
  final String yoId;
  final String yoNombre;

  final _invitaciones = <String, String>{};

  /// Si ese mensaje es una invitación, de qué acuerdo.
  String? acuerdoDe(String mensajeId) => _invitaciones[mensajeId];

  List<MensajePedido> _leer() => [
    for (final m in registro.mensajes(localId, partnerId))
      () {
        if (m.acuerdoId case final id?) _invitaciones[m.id] = id;
        return MensajePedido(
          id: m.id,
          autorId: m.autorId,
          autorNombre: m.autorNombre,
          mio: m.autorId == yoId,
          cuerpo: m.cuerpo,
          creadoEn: m.creadoEn,
          leidoEn: m.creadoEn,
        );
      }(),
  ];

  @override
  Stream<List<MensajePedido>> escuchar() {
    late final StreamController<List<MensajePedido>> salida;
    var ultimo = -1;
    void emitir() {
      final lista = _leer();
      if (lista.length == ultimo) return;
      ultimo = lista.length;
      salida.add(lista);
    }

    salida = StreamController(
      onListen: () {
        emitir();
        registro.addListener(emitir);
      },
      onCancel: () => registro.removeListener(emitir),
    );
    return salida.stream;
  }

  @override
  Future<void> enviar(String texto) async => registro.escribir(
    localId: localId,
    partnerId: partnerId,
    autorId: yoId,
    autorNombre: yoNombre,
    texto: texto,
  );

  @override
  Future<void> marcarLeidos() async {}
}

/// Abre la conversación entre un local y un Partner, desde cualquiera de
/// los dos lados. Solo el local puede mandar la invitación formal.
Future<void> abrirChatPartners(
  BuildContext context, {
  required FuentePartners registro,
  required LocalContratante local,
  required String partnerId,
  required bool comoLocal,

  /// La conversación, si ya se conoce (la del acuerdo o la de la bandeja).
  /// El Partner no abre conversaciones: entra por una que ya existe.
  String? conversacionId,
}) {
  final partner = registro.perfil(partnerId);
  final FuenteChat fuente =
      registro.fuenteChat(
        local: local,
        partnerId: partnerId,
        conversacionId: conversacionId,
      ) ??
      FuenteChatPartners(
        registro: registro,
        localId: local.id,
        partnerId: partnerId,
        yoId: comoLocal ? local.id : partnerId,
        yoNombre: comoLocal ? local.nombre : (partner?.nombre ?? ''),
      );
  String? acuerdoDe(String mensajeId) => switch (fuente) {
    FuenteChatPartners f => f.acuerdoDe(mensajeId),
    FuenteChatPartnersServidor f => f.acuerdoDe(mensajeId),
    _ => null,
  };
  final nombre = partner?.primerNombre ?? 'el Partner';
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PantallaChatPedido(
        pedidoId: RegistroPartners.conversacion(local.id, partnerId),
        contraparte: comoLocal ? (partner?.nombre ?? '') : local.nombre,
        subtitulo: 'Umarket Partners',
        fuente: fuente,
        vacio: comoLocal
            ? (
                'Escríbele a $nombre',
                'Cuando se pongan de acuerdo, envía la invitación con el '
                    'botón del calendario.',
              )
            : ('Habla con ${local.nombre}', 'Acuerden los detalles aquí.'),
        mensajeEspecial: (context, m) => switch (acuerdoDe(m.id)) {
          final id? => TarjetaInvitacion(
            registro: registro,
            acuerdoId: id,
            comoLocal: comoLocal,
          ),
          null => null,
        },
        accion: comoLocal && partner != null
            ? Builder(
                builder: (context) => IconButton(
                  tooltip: 'Enviar invitación',
                  icon: const Icon(Icons.event_available_rounded),
                  onPressed: () => mostrarHojaInvitacion(
                    context,
                    registro: registro,
                    local: local,
                    partner: partner,
                  ),
                ),
              )
            : null,
      ),
    ),
  );
}

/// La invitación formal dentro del chat. El Partner la acepta o la
/// rechaza aquí mismo; el local ve en qué quedó.
class TarjetaInvitacion extends StatefulWidget {
  const TarjetaInvitacion({
    required this.registro,
    required this.acuerdoId,
    required this.comoLocal,
    super.key,
  });

  final FuentePartners registro;
  final String acuerdoId;
  final bool comoLocal;

  @override
  State<TarjetaInvitacion> createState() => _TarjetaInvitacionState();
}

class _TarjetaInvitacionState extends State<TarjetaInvitacion> {
  FuentePartners get registro => widget.registro;
  String get acuerdoId => widget.acuerdoId;
  bool get comoLocal => widget.comoLocal;

  /// Mientras el servidor responde, los dos botones quedan sin tocar.
  var _respondiendo = false;

  Future<void> _responder(bool acepta) async {
    if (_respondiendo) return;
    RetroalimentacionHaptica.accion();
    setState(() => _respondiendo = true);
    await accionPartners(
      context,
      () => registro.responder(acuerdoId, acepta: acepta),
      exito: acepta ? 'Aceptada. Ya está en tus colaboraciones.' : null,
    );
    if (mounted) setState(() => _respondiendo = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: registro,
    builder: (context, _) {
      final a = registro.acuerdo(acuerdoId);
      if (a == null) return const SizedBox.shrink();
      final estado = registro.estadoVisible(a);
      final color = switch (estado) {
        EstadoAcuerdo.aceptada => colorExito(context),
        EstadoAcuerdo.invitada => colorAtencion(context),
        _ => context.colorTextoSuave,
      };
      final nombre = registro.perfil(a.partnerId)?.primerNombre ?? 'el Partner';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: PanelComercial(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.handshake_rounded,
                        color: context.colorTexto,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Invitación a colaborar',
                          style: TextStyle(
                            color: context.colorTexto,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      PastillaTexto(estado.etiqueta, color: color),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _Dato('Local', a.local.nombre),
                  _Dato('Empieza', fechaCorta(a.inicio)),
                  _Dato('Días y horas', a.resumen),
                  _Dato('Pago por día', formatoBs(a.pagoDiarioBs)),
                  _Dato(
                    'Termina',
                    a.esSemanal ? 'Se repite cada semana' : fechaCorta(a.fin!),
                  ),
                  if (estado == EstadoAcuerdo.invitada) ...[
                    const SizedBox(height: 12),
                    if (comoLocal)
                      Text(
                        'Falta que $nombre la acepte.',
                        style: TextStyle(
                          color: context.colorTextoSuave,
                          fontSize: 12.5,
                        ),
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _respondiendo
                                  ? null
                                  : () => _responder(false),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: context.colorTexto,
                                minimumSize: const Size.fromHeight(48),
                              ),
                              child: const Text('Rechazar'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: BotonPrincipalAncho(
                              texto: 'Aceptar',
                              alTocar: _respondiendo
                                  ? null
                                  : () => _responder(true),
                            ),
                          ),
                        ],
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Dato extends StatelessWidget {
  const _Dato(this.titulo, this.valor);

  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 104,
          child: Text(
            titulo,
            style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            valor,
            style: TextStyle(
              color: context.colorTexto,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );
}

// ============================================================ Hoja

enum _Modalidad {
  unDia('Un día'),
  varios('Unas semanas'),
  semanal('Cada semana');

  const _Modalidad(this.texto);
  final String texto;
}

Future<void> mostrarHojaInvitacion(
  BuildContext context, {
  required FuentePartners registro,
  required LocalContratante local,
  required PerfilPartner partner,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) =>
      HojaInvitacion(registro: registro, local: local, partner: partner),
);

/// Lo único que lleva una invitación: local, desde cuándo, qué días, qué
/// horas, cuánto por día y hasta cuándo (o cada semana).
class HojaInvitacion extends StatefulWidget {
  const HojaInvitacion({
    required this.registro,
    required this.local,
    required this.partner,
    super.key,
  });

  final FuentePartners registro;
  final LocalContratante local;
  final PerfilPartner partner;

  @override
  State<HojaInvitacion> createState() => _HojaInvitacionState();
}

class _HojaInvitacionState extends State<HojaInvitacion> {
  FuentePartners get _r => widget.registro;

  late final List<DateTime> _fechas;
  late DateTime _inicio;
  var _modalidad = _Modalidad.unDia;
  var _semanas = 2;
  late Set<int> _dias;
  late Intervalo _horario;
  late final _pago = TextEditingController(
    text: widget.partner.pagoDiarioBs.round().toString(),
  );

  @override
  void initState() {
    super.initState();
    final hoy = _r.hoy;
    // Los próximos siete días (el servidor no acepta un inicio más lejano),
    // solo los que declaró.
    _fechas = [
      for (var i = 0; i < 7; i++)
        if (widget
                .partner
                .disponibilidad[DateTime(
                  hoy.year,
                  hoy.month,
                  hoy.day + i,
                ).weekday]
                ?.isNotEmpty ??
            false)
          DateTime(hoy.year, hoy.month, hoy.day + i),
    ];
    _inicio = _fechas.firstWhere(
      (f) => _r.libresEn(widget.partner.id, f).isNotEmpty,
      orElse: () => _fechas.isEmpty ? hoy : _fechas.first,
    );
    _dias = {_inicio.weekday};
    _horario = _horarioSugerido();
  }

  @override
  void dispose() {
    _pago.dispose();
    super.dispose();
  }

  Intervalo _horarioSugerido() {
    final libre =
        _r.libresEn(widget.partner.id, _inicio).firstOrNull ??
        widget.partner.disponibilidad[_inicio.weekday]?.firstOrNull ??
        const Intervalo(8, 12);
    return Intervalo(
      libre.desde,
      libre.desde + (libre.horas < 4 ? libre.horas : 4),
    );
  }

  DateTime? get _fin => switch (_modalidad) {
    _Modalidad.unDia => _inicio,
    _Modalidad.varios => _inicio.add(Duration(days: _semanas * 7 - 1)),
    _Modalidad.semanal => null,
  };

  Set<int> get _diasEfectivos =>
      _modalidad == _Modalidad.unDia ? {_inicio.weekday} : _dias;

  double? get _pagoBs {
    final v = double.tryParse(_pago.text.trim().replaceAll(',', '.'));
    return v == null || v <= 0 ? null : v;
  }

  Acuerdo get _propuesta => Acuerdo(
    id: 'borrador',
    partnerId: widget.partner.id,
    partnerNombre: widget.partner.nombre,
    local: widget.local,
    inicio: _inicio,
    fin: _fin,
    dias: _diasEfectivos,
    horario: _horario,
    pagoDiarioBs: _pagoBs ?? 0,
    estado: EstadoAcuerdo.invitada,
  );

  /// Mientras el servidor responde, el botón queda sin tocar: no se manda
  /// dos veces la misma invitación.
  var _enviando = false;

  Future<void> _enviar() async {
    final pago = _pagoBs;
    if (pago == null || _enviando) return;
    setState(() => _enviando = true);
    final ok = await accionPartners(
      context,
      () => _r.invitar(
        local: widget.local,
        partnerId: widget.partner.id,
        inicio: _inicio,
        fin: _fin,
        dias: _diasEfectivos,
        horario: _horario,
        pagoDiarioBs: pago,
      ),
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _enviando = false);
      return;
    }
    RetroalimentacionHaptica.exito();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final problema = _fechas.isEmpty
        ? ProblemaAcuerdo.fueraDeHorario
        : _r.revisar(_propuesta);
    final declarados = {
      for (final e in widget.partner.disponibilidad.entries)
        if (e.value.isNotEmpty) e.key,
    };
    final libres = _r.libresEn(widget.partner.id, _inicio);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Invitar a ${widget.partner.primerNombre}',
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                'Para ${widget.local.nombre}. Recién cuenta cuando '
                '${widget.partner.primerNombre} la acepte.',
                style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
              ),
              const SubtituloComercial('Empieza', arriba: 16),
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _fechas.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final f = _fechas[i];
                    return ChoiceChip(
                      label: Text(nombreDia(f, ahora: _r.hoy)),
                      labelStyle: estiloChip(context),
                      selected: f == _inicio,
                      onSelected: (_) => setState(() {
                        _inicio = f;
                        _dias = {..._dias, f.weekday};
                        _horario = _horarioSugerido();
                      }),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              SelectorSegmentado<_Modalidad>(
                opciones: {for (final m in _Modalidad.values) m: m.texto},
                valor: _modalidad,
                alCambiar: (m) => setState(() => _modalidad = m),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _modalidad == _Modalidad.unDia
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SubtituloComercial('Qué días', arriba: 16),
                          SelectorDias(
                            elegidos: _dias,
                            habilitados: declarados,
                            alAlternar: (d) => setState(() {
                              _dias = _dias.contains(d)
                                  ? ({..._dias}..remove(d))
                                  : {..._dias, d};
                            }),
                          ),
                          if (_modalidad == _Modalidad.varios) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final s in const [1, 2, 4])
                                  ChoiceChip(
                                    label: Text(
                                      s == 1 ? '1 semana' : '$s semanas',
                                    ),
                                    labelStyle: estiloChip(context),
                                    selected: _semanas == s,
                                    onSelected: (_) =>
                                        setState(() => _semanas = s),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
              ),
              SubtituloComercial('Horario: ${_horario.texto}', arriba: 16),
              RangeSlider(
                values: RangeValues(
                  _horario.desde.toDouble(),
                  _horario.hasta.toDouble(),
                ),
                min: 6,
                max: 22,
                divisions: 16,
                labels: RangeLabels(
                  horaTexto(_horario.desde),
                  horaTexto(_horario.hasta),
                ),
                onChanged: (v) {
                  final desde = v.start.round();
                  final hasta = v.end.round();
                  if (hasta > desde) {
                    setState(() => _horario = Intervalo(desde, hasta));
                  }
                },
              ),
              Text(
                libres.isEmpty
                    ? '${fechaCorta(_inicio)[0].toUpperCase()}${fechaCorta(_inicio).substring(1)} no tiene horas libres.'
                    : 'Libre ${fechaCorta(_inicio)}: '
                          '${libres.map((l) => l.texto).join(', ')}.',
                style: TextStyle(
                  color: context.colorTextoSuave,
                  fontSize: 12.5,
                ),
              ),
              const SubtituloComercial('Pago por día', arriba: 16),
              TextField(
                controller: _pago,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  prefixText: 'Bs ',
                  helperText:
                      'Espera ${formatoBs(widget.partner.pagoDiarioBs)}.',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: problema == null
                    ? const SizedBox.shrink()
                    : Padding(
                        key: ValueKey(problema),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: colorAlerta(context),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                problema.texto,
                                style: TextStyle(
                                  color: colorAlerta(context),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              BotonPrincipalAncho(
                texto: _enviando ? 'Enviando…' : 'Enviar invitación',
                icono: Icons.send_rounded,
                alTocar: problema == null && _pagoBs != null && !_enviando
                    ? _enviar
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
