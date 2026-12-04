import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import 'acciones_partners.dart';

/// Abre la hoja para valorar una jornada cerrada. Devuelve true si se
/// valoró.
Future<bool?> mostrarHojaValorar(
  BuildContext context, {
  required FuentePartners registro,
  required String jornadaId,
  required String partnerNombre,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: PanelValorarJornada(
        registro: registro,
        jornadaId: jornadaId,
        partnerNombre: partnerNombre,
        alValorar: () => Navigator.of(context).pop(true),
        enPanel: false,
      ),
    ),
  ),
);

/// El dueño del local valora la jornada: puntualidad, trato y ventas, de 1 a
/// 5 estrellas cada una. Hay que poner las tres. El Partner no ve nunca esta
/// valoración.
///
/// Solo se ofrece al dueño, con la jornada cerrada, sin valorar y dentro de
/// los 14 días siguientes (el servidor es quien lo comprueba).
class PanelValorarJornada extends StatefulWidget {
  const PanelValorarJornada({
    required this.registro,
    required this.jornadaId,
    required this.partnerNombre,
    this.alValorar,
    this.enPanel = true,
    super.key,
  });

  final FuentePartners registro;
  final String jornadaId;
  final String partnerNombre;

  /// Se llama cuando la valoración quedó registrada.
  final VoidCallback? alValorar;

  /// Dentro de un [PanelComercial]; en una hoja va sin fondo propio.
  final bool enPanel;

  @override
  State<PanelValorarJornada> createState() => _PanelValorarJornadaState();
}

class _PanelValorarJornadaState extends State<PanelValorarJornada> {
  var _puntualidad = 0;
  var _trato = 0;
  var _ventas = 0;
  var _enviando = false;

  bool get _completa => _puntualidad > 0 && _trato > 0 && _ventas > 0;

  String get _quien {
    final n = widget.partnerNombre.trim();
    return n.isEmpty ? 'Tu Partner' : n.split(RegExp(r'\s+')).first;
  }

  Future<void> _enviar() async {
    if (!_completa || _enviando) return;
    setState(() => _enviando = true);
    final ok = await accionPartners(
      context,
      () => widget.registro.valorar(
        widget.jornadaId,
        puntualidad: _puntualidad,
        trato: _trato,
        ventas: _ventas,
      ),
      exito: 'Valoración enviada.',
    );
    if (!mounted) return;
    if (ok) {
      RetroalimentacionHaptica.exito();
      widget.alValorar?.call();
      return;
    }
    setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.star_rounded,
              color: ConfiguracionTema.amarilloDorado,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Valora la jornada de $_quien',
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          '$_quien no ve tu valoración.',
          style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
        ),
        const SizedBox(height: 10),
        _FilaEstrellas(
          titulo: 'Puntualidad',
          valor: _puntualidad,
          habilitada: !_enviando,
          alElegir: (v) => setState(() => _puntualidad = v),
        ),
        _FilaEstrellas(
          titulo: 'Trato',
          valor: _trato,
          habilitada: !_enviando,
          alElegir: (v) => setState(() => _trato = v),
        ),
        _FilaEstrellas(
          titulo: 'Ventas',
          valor: _ventas,
          habilitada: !_enviando,
          alElegir: (v) => setState(() => _ventas = v),
        ),
        const SizedBox(height: 8),
        BotonPrincipalAncho(
          texto: _enviando ? 'Enviando…' : 'Enviar valoración',
          icono: Icons.send_rounded,
          alTocar: _completa && !_enviando ? _enviar : null,
        ),
        if (!_completa)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Pon las tres notas para enviar.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.colorTextoSuave, fontSize: 12.5),
            ),
          ),
      ],
    );
    return widget.enPanel ? PanelComercial(child: contenido) : contenido;
  }
}

class _FilaEstrellas extends StatelessWidget {
  const _FilaEstrellas({
    required this.titulo,
    required this.valor,
    required this.habilitada,
    required this.alElegir,
  });

  final String titulo;
  final int valor;
  final bool habilitada;
  final ValueChanged<int> alElegir;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          titulo,
          style: TextStyle(
            color: context.colorTexto,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      Row(
        children: [
          for (var n = 1; n <= 5; n++)
            Semantics(
              button: true,
              selected: n == valor,
              label: '$titulo: $n ${n == 1 ? 'estrella' : 'estrellas'}',
              excludeSemantics: true,
              child: IconButton(
                tooltip: '$titulo: $n',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: EdgeInsets.zero,
                onPressed: habilitada
                    ? () {
                        RetroalimentacionHaptica.seleccion();
                        alElegir(n);
                      }
                    : null,
                icon: Icon(
                  n <= valor ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 32,
                  color: n <= valor
                      ? ConfiguracionTema.amarilloDorado
                      : context.colorTextoSuave,
                ),
              ),
            ),
        ],
      ),
    ],
  );
}

/// Las jornadas ya cerradas de este local que todavía se pueden valorar
/// (hasta 14 días). No dibuja nada si no hay ninguna o no se pudieron leer.
class JornadasPorValorar extends StatefulWidget {
  const JornadasPorValorar({
    required this.registro,
    required this.localId,
    super.key,
  });

  final FuentePartners registro;
  final String localId;

  @override
  State<JornadasPorValorar> createState() => _JornadasPorValorarState();
}

class _JornadasPorValorarState extends State<JornadasPorValorar> {
  List<ResumenJornada> _lista = const [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final todas = await widget.registro.misJornadas(
        localId: widget.localId,
        dias: 14,
      );
      if (!mounted) return;
      setState(() {
        _lista = [
          for (final j in todas)
            if (j.valorable ?? false) j,
        ];
      });
    } catch (_) {
      // Es un extra de la pantalla: sin él, no se muestra nada.
    }
  }

  Future<void> _valorar(ResumenJornada j) async {
    final hecho = await mostrarHojaValorar(
      context,
      registro: widget.registro,
      jornadaId: j.jornadaId,
      partnerNombre: j.partnerNombre,
    );
    if (hecho == true && mounted) await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    if (_lista.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SubtituloComercial('Jornadas por valorar'),
        for (final j in _lista)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: PanelComercial(
              padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          j.partnerNombre,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.colorTexto,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          '${nombreDia(j.fecha, ahora: widget.registro.hoy)}'
                          ' · vendió ${formatoBs(j.ventasBs)}',
                          style: TextStyle(
                            color: context.colorTextoSuave,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _valorar(j),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 48),
                      foregroundColor: context.colorTexto,
                    ),
                    child: const Text(
                      'Valorar',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
