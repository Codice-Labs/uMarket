import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../logica/controlador_jornada.dart';
import '../modelos/modelos_partners.dart';

/// La jornada de hoy.
///
/// El local ve todo: lo entregado, lo vendido, cuánto entró por QR y
/// cuánto en efectivo. El Partner ve solo sus productos y registra ventas;
/// no hay botones para cambiar stock ni precios. Eso es lo que muestra la
/// interfaz, no un permiso real: con backend lo tiene que hacer cumplir el
/// servidor.
class PantallaJornada extends StatelessWidget {
  const PantallaJornada({
    required this.jornada,
    required this.partnerNombre,
    required this.local,
    required this.inicio,
    required this.esPropietario,
    super.key,
  });

  final ControladorJornada jornada;
  final String partnerNombre;
  final String local;
  final DateTime inicio;
  final bool esPropietario;

  static Route<void> ruta({
    required ControladorJornada jornada,
    required String partnerNombre,
    required String local,
    required DateTime inicio,
    required bool esPropietario,
  }) => MaterialPageRoute<void>(
    builder: (_) => PantallaJornada(
      jornada: jornada,
      partnerNombre: partnerNombre,
      local: local,
      inicio: inicio,
      esPropietario: esPropietario,
    ),
  );

  Future<void> _vender(BuildContext context, ProductoAsignado p) async {
    final vendida = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _HojaVender(jornada: jornada, producto: p),
    );
    if (vendida == true && context.mounted) {
      mostrarAviso(context, 'Venta registrada.');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: jornada,
    builder: (context, _) {
      final j = jornada;
      final recientes = j.ventas.reversed.take(5).toList();
      return Scaffold(
        appBar: AppBar(title: const Text('Jornada de hoy')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            18,
            6,
            18,
            28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            ContenidoCentrado(
              anchoMaximo: 620,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AparicionEscalonada(
                    orden: 0,
                    child: _Totales(
                      jornada: j,
                      titulo: esPropietario
                          ? '$partnerNombre en $local'
                          : 'Vendiendo para $local',
                      detalle: 'Desde las ${horaTexto(inicio.hour)}',
                    ),
                  ),
                  if (j.cerrada) ...[
                    const SizedBox(height: 10),
                    _ResumenCierre(cierre: j.cierre!, jornada: j),
                  ],
                  SubtituloComercial(
                    esPropietario ? 'Lo que entregaste' : 'Tus productos',
                  ),
                  for (final (i, p) in j.productos.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AparicionEscalonada(
                        orden: i + 1,
                        child: _FilaProducto(
                          producto: p,
                          vendidas: j.vendidas(p.id),
                          alVender:
                              esPropietario || j.cerrada || j.quedan(p) == 0
                              ? null
                              : () => _vender(context, p),
                        ),
                      ),
                    ),
                  if (!esPropietario && !j.cerrada)
                    Text(
                      'Toca un producto para registrar una venta.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colorTextoSuave,
                        fontSize: 12.5,
                      ),
                    ),
                  SubtituloComercial('Últimas ventas'),
                  if (recientes.isEmpty)
                    const VacioComercial(
                      icono: Icons.receipt_long_outlined,
                      texto: 'Todavía no hay ventas.',
                    )
                  else
                    PanelComercial(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Column(
                        children: [
                          for (final v in recientes)
                            _FilaVenta(
                              venta: v,
                              producto: j.productos.firstWhere(
                                (p) => p.id == v.productoId,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (!j.cerrada) ...[
                    const SizedBox(height: 24),
                    BotonPrincipalAncho(
                      texto: 'Cerrar jornada',
                      icono: Icons.lock_clock_outlined,
                      alTocar: () => Navigator.of(
                        context,
                      ).push(PantallaCierreJornada.ruta(j)),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Se cuenta el efectivo y vuelve lo que sobró.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.colorTextoSuave,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Totales extends StatelessWidget {
  const _Totales({
    required this.jornada,
    required this.titulo,
    required this.detalle,
  });

  final ControladorJornada jornada;
  final String titulo;
  final String detalle;

  @override
  Widget build(BuildContext context) {
    const blanco = TextStyle(color: Colors.white);
    final suave = TextStyle(
      color: Colors.white.withValues(alpha: .72),
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
    );
    Widget metodo(MetodoPago m) => Expanded(
      child: Row(
        children: [
          Icon(m.icono, size: 18, color: Colors.white.withValues(alpha: .72)),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ContadorAnimado(
                valor: jornada.total(m).round(),
                formato: (v) => 'Bs ${formatoMiles(v)}',
                estilo: blanco.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(m == MetodoPago.qr ? 'por QR' : 'en efectivo', style: suave),
            ],
          ),
        ],
      ),
    );
    return PanelComercial(
      color: ConfiguracionTema.grafito,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: blanco.copyWith(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          Text(detalle, style: suave),
          const SizedBox(height: 14),
          ContadorAnimado(
            valor: jornada.total().round(),
            formato: (v) => 'Bs ${formatoMiles(v)}',
            estilo: blanco.copyWith(fontSize: 34, fontWeight: FontWeight.w900),
          ),
          Text('${jornada.ventas.length} ventas registradas', style: suave),
          const SizedBox(height: 14),
          Row(children: [metodo(MetodoPago.qr), metodo(MetodoPago.efectivo)]),
        ],
      ),
    );
  }
}

class _FilaProducto extends StatelessWidget {
  const _FilaProducto({
    required this.producto,
    required this.vendidas,
    required this.alVender,
  });

  final ProductoAsignado producto;
  final int vendidas;

  /// null: no se puede vender desde aquí.
  final VoidCallback? alVender;

  @override
  Widget build(BuildContext context) {
    final p = producto;
    final quedan = p.entregadas - vendidas;
    final contenido = Row(
      children: [
        Text(p.emoji, style: const TextStyle(fontSize: 28)),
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
                  Text(
                    formatoBs(p.precioBs),
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              BarraAvance(
                valor: p.entregadas == 0 ? 0 : vendidas / p.entregadas,
                color: context.colorPrincipal,
              ),
              const SizedBox(height: 6),
              Text(
                quedan == 0
                    ? 'Vendiste todo: ${p.entregadas} de ${p.entregadas}'
                    : 'Vendidas $vendidas de ${p.entregadas}, quedan $quedan',
                style: TextStyle(
                  color: context.colorTextoSuave,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
        if (alVender != null) ...[
          const SizedBox(width: 10),
          Icon(Icons.add_circle_rounded, color: context.colorPrincipal),
        ],
      ],
    );
    return alVender == null
        ? PanelComercial(child: contenido)
        : PanelTocable(alTocar: alVender!, child: contenido);
  }
}

class _FilaVenta extends StatelessWidget {
  const _FilaVenta({required this.venta, required this.producto});

  final VentaJornada venta;
  final ProductoAsignado producto;

  @override
  Widget build(BuildContext context) {
    final h = venta.hora;
    final hora =
        '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(venta.metodo.icono, size: 18, color: context.colorTextoSuave),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${venta.cantidad} ${producto.nombre}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.colorTexto, fontSize: 14),
            ),
          ),
          Text(
            hora,
            style: TextStyle(color: context.colorTextoSuave, fontSize: 12.5),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 56,
            child: Text(
              formatoBs(venta.totalBs),
              textAlign: TextAlign.end,
              style: TextStyle(
                color: context.colorTexto,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResumenCierre extends StatelessWidget {
  const _ResumenCierre({required this.cierre, required this.jornada});

  final CierreJornada cierre;
  final ControladorJornada jornada;

  @override
  Widget build(BuildContext context) {
    final devueltas = cierre.devueltas.values.fold(0, (a, b) => a + b);
    return PanelComercial(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_rounded, size: 18, color: context.colorTexto),
              const SizedBox(width: 8),
              Text(
                'Jornada cerrada',
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _LineaDiferencia(diferenciaBs: cierre.diferenciaBs),
          const SizedBox(height: 4),
          Text(
            devueltas == 0
                ? 'No sobró nada para devolver.'
                : 'Vuelven $devueltas unidades al local.',
            style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// "La caja cuadra" / "Faltan Bs 10" / "Sobran Bs 5".
class _LineaDiferencia extends StatelessWidget {
  const _LineaDiferencia({required this.diferenciaBs});

  final double diferenciaBs;

  @override
  Widget build(BuildContext context) {
    final d = diferenciaBs;
    final (texto, color, icono) = d.abs() < .005
        ? ('La caja cuadra', colorExito(context), Icons.check_circle_rounded)
        : d < 0
        ? (
            'Faltan ${formatoBs(-d)} en efectivo',
            colorAlerta(context),
            Icons.error_outline_rounded,
          )
        : (
            'Sobran ${formatoBs(d)} en efectivo',
            colorAtencion(context),
            Icons.info_outline_rounded,
          );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Row(
        key: ValueKey(texto),
        children: [
          Icon(icono, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              texto,
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Vender

class _HojaVender extends StatefulWidget {
  const _HojaVender({required this.jornada, required this.producto});

  final ControladorJornada jornada;
  final ProductoAsignado producto;

  @override
  State<_HojaVender> createState() => _HojaVenderState();
}

class _HojaVenderState extends State<_HojaVender> {
  var _cantidad = 1;
  var _metodo = MetodoPago.qr;

  @override
  Widget build(BuildContext context) {
    final p = widget.producto;
    final quedan = widget.jornada.quedan(p);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${p.emoji}  ${p.nombre}',
              style: TextStyle(
                color: context.colorTexto,
                fontSize: 19,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              '${formatoBs(p.precioBs)} cada una, quedan $quedan',
              style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Una menos',
                  onPressed: _cantidad > 1
                      ? () {
                          RetroalimentacionHaptica.seleccion();
                          setState(() => _cantidad--);
                        }
                      : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    '$_cantidad',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 36,
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Una más',
                  onPressed: _cantidad < quedan
                      ? () {
                          RetroalimentacionHaptica.seleccion();
                          setState(() => _cantidad++);
                        }
                      : null,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SelectorSegmentado<MetodoPago>(
              opciones: {for (final m in MetodoPago.values) m: m.texto},
              valor: _metodo,
              alCambiar: (m) => setState(() => _metodo = m),
            ),
            const SizedBox(height: 18),
            BotonPrincipalAncho(
              texto: 'Registrar ${formatoBs(p.precioBs * _cantidad)}',
              alTocar: () {
                final ok = widget.jornada.registrarVenta(p, _cantidad, _metodo);
                if (ok) RetroalimentacionHaptica.exito();
                Navigator.of(context).pop(ok);
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Cierre

/// Cierre de jornada: se cuenta el efectivo y se compara con lo registrado.
/// Lo de QR no se cuenta: ya llegó por otro lado.
class PantallaCierreJornada extends StatefulWidget {
  const PantallaCierreJornada({required this.jornada, super.key});

  final ControladorJornada jornada;

  static Route<void> ruta(ControladorJornada jornada) =>
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PantallaCierreJornada(jornada: jornada),
      );

  @override
  State<PantallaCierreJornada> createState() => _PantallaCierreJornadaState();
}

class _PantallaCierreJornadaState extends State<PantallaCierreJornada> {
  final _contado = TextEditingController();

  @override
  void dispose() {
    _contado.dispose();
    super.dispose();
  }

  double? get _efectivo =>
      double.tryParse(_contado.text.trim().replaceAll(',', '.'));

  void _cerrar() {
    final contado = _efectivo;
    if (contado == null) return;
    RetroalimentacionHaptica.exito();
    widget.jornada.cerrar(contado);
    Navigator.of(context).pop();
    mostrarAviso(context, 'Jornada cerrada.');
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.jornada;
    final cuadre = j.cuadre(efectivoContadoBs: _efectivo);
    final estilo = TextStyle(color: context.colorTexto, fontSize: 14.5);
    final fuerte = estilo.copyWith(fontWeight: FontWeight.w900);
    return Scaffold(
      appBar: AppBar(title: const Text('Cerrar jornada')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          6,
          18,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ContenidoCentrado(
            anchoMaximo: 620,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PanelComercial(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CifraComercial(
                        valor: formatoBs(cuadre.efectivoEsperadoBs),
                        etiqueta: 'deberían estar en efectivo',
                        grande: true,
                      ),
                      const SizedBox(height: 16),
                      Text('¿Cuánto efectivo hay?', style: fuerte),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _contado,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        decoration: const InputDecoration(
                          prefixText: 'Bs ',
                          hintText: '0',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                      if (_efectivo != null)
                        _LineaDiferencia(diferenciaBs: cuadre.diferenciaBs),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                PanelComercial(
                  child: Row(
                    children: [
                      Icon(MetodoPago.qr.icono, color: context.colorTextoSuave),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${formatoBs(cuadre.qrBs)} llegaron por QR. '
                          'Eso no se cuenta.',
                          style: estilo,
                        ),
                      ),
                    ],
                  ),
                ),
                const SubtituloComercial('Vuelve al local'),
                PanelComercial(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Column(
                    children: [
                      for (final p in j.productos)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Row(
                            children: [
                              Text(
                                p.emoji,
                                style: const TextStyle(fontSize: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: Text(p.nombre, style: estilo)),
                              Text('${cuadre.devueltas[p.id]}', style: fuerte),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                BotonPrincipalAncho(
                  texto: 'Cerrar jornada',
                  alTocar: _efectivo == null ? null : _cerrar,
                ),
                const SizedBox(height: 8),
                Text(
                  'Después de cerrar ya no se pueden registrar ventas.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 12.5,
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
