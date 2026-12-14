import 'dart:async';

import 'package:flutter/material.dart';

import '../datos/fuente_partners.dart';
import '../logica/controlador_jornada.dart';
import '../logica/controlador_jornada_servidor.dart';
import '../modelos/modelos_partners.dart';
import 'hoja_entregar_productos.dart';
import 'pantalla_jornada.dart';
import 'piezas_partners.dart';

/// Si el local ya le entregó productos al Partner (la jornada existe). La
/// simulación siempre tiene una de ejemplo.
bool jornadaEmpezada(ControladorJornada j) => switch (j) {
  ControladorJornadaServidor(:final existe) => existe,
  _ => true,
};

/// La jornada de hoy de un acuerdo, arriba de la pantalla: con quién, desde
/// cuándo y cuánto va. Un local tiene una por Partner.
///
/// Sin productos entregados todavía lo dice: al Partner, "Esperando que el
/// local te entregue los productos"; al dueño, que toque para entregarlos.
class TarjetaJornadaDeHoy extends StatefulWidget {
  const TarjetaJornadaDeHoy({
    required this.registro,
    required this.acuerdo,
    required this.esPropietario,
    super.key,
  });

  final FuentePartners registro;
  final Acuerdo acuerdo;
  final bool esPropietario;

  @override
  State<TarjetaJornadaDeHoy> createState() => _TarjetaJornadaDeHoyState();
}

class _TarjetaJornadaDeHoyState extends State<TarjetaJornadaDeHoy> {
  FuentePartners get _r => widget.registro;
  Acuerdo get _a => widget.acuerdo;

  @override
  void initState() {
    super.initState();
    _pedirLectura();
  }

  @override
  void didUpdateWidget(TarjetaJornadaDeHoy anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.acuerdo.jornadaHoyId != _a.jornadaHoyId) _pedirLectura();
  }

  /// Con servidor, el total vendido sale de leer la jornada: se pide una vez
  /// que ya existe (leer avisa a quien escucha, por eso no se hace al armar).
  void _pedirLectura() {
    final j = _r.jornada(_a);
    if (j is ControladorJornadaServidor && j.existe && j.datos == null) {
      scheduleMicrotask(() {
        if (mounted) unawaited(j.cargar());
      });
    }
  }

  void _abrir(BuildContext context, ControladorJornada j) {
    final r = _r;
    final a = _a;
    if (widget.esPropietario && !jornadaEmpezada(j)) {
      unawaited(mostrarHojaEntregar(context, registro: r, acuerdo: a));
      return;
    }
    final hoy = r.hoy;
    Navigator.of(context).push(
      PantallaJornada.ruta(
        jornada: j,
        partnerNombre: widget.esPropietario
            ? a.partnerNombre
            : (r.miPerfil?.nombre ?? a.partnerNombre),
        local: a.local.nombre,
        inicio: DateTime(hoy.year, hoy.month, hoy.day, a.horario.desde),
        esPropietario: widget.esPropietario,
        registro: r,
        acuerdo: a,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final j = _r.jornada(a);
    return ListenableBuilder(
      listenable: j,
      builder: (context, _) {
        final empezada = jornadaEmpezada(j);
        final detalle = empezada
            ? a.horario.texto
            : widget.esPropietario
            ? 'Sin productos entregados. Toca para entregar.'
            : 'Esperando que el local te entregue los productos';
        return TarjetaJornadaHoy(
          titulo: widget.esPropietario
              ? '${a.partnerNombre} vende hoy'
              : 'Hoy en ${a.local.nombre}',
          detalle: detalle,
          totalBs: j.total(),
          foto: widget.esPropietario ? fotoDeAcuerdo(_r, a) : null,
          fuente: _r,
          alTocar: () => _abrir(context, j),
        );
      },
    );
  }
}
