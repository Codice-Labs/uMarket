import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../elementos_compartidos/estados_aplicacion/indicador_carga.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../datos/repositorio_pro.dart';
import '../diseno/graficos_pro.dart';
import '../diseno/marca_pro.dart';
import '../logica/descargar_archivo.dart';
import '../logica/exportar_ventas.dart';
import '../modelos/modelos_pro.dart';

/// Lo que se ganó: no solo lo que se vendió, sino lo que queda después de lo
/// que costó hacerlo, cuándo se vende más y qué producto deja más.
class PestanaGananciasPro extends StatefulWidget {
  const PestanaGananciasPro({
    required this.fuente,
    required this.localId,
    required this.nombreLocal,
    required this.version,
    this.ahora,
    super.key,
  });

  final FuenteDatosPro fuente;
  final String localId;
  final String nombreLocal;

  /// Sube cuando algo cambió en otra pestaña (una venta, un costo).
  final ValueListenable<int> version;

  /// Para las pruebas: el "ahora" de los periodos.
  final DateTime Function()? ahora;

  @override
  State<PestanaGananciasPro> createState() => _PestanaGananciasProState();
}

class _PestanaGananciasProState extends State<PestanaGananciasPro>
    with AutomaticKeepAliveClientMixin {
  var _periodo = PeriodoPro.mes;
  late ({DateTime desde, DateTime hasta}) _rango;
  late Future<ResumenPro> _resumen;
  bool _exportando = false;

  DateTime get _ahora => (widget.ahora ?? DateTime.now)();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
    widget.version.addListener(_alCambiarAfuera);
  }

  @override
  void dispose() {
    widget.version.removeListener(_alCambiarAfuera);
    super.dispose();
  }

  void _alCambiarAfuera() => setState(_cargar);

  void _cargar() {
    _rango = _periodo.rango(_ahora);
    _resumen = widget.fuente.resumen(
      widget.localId,
      _rango.desde,
      _rango.hasta,
    );
  }

  Future<void> _refrescar() async {
    setState(_cargar);
    await _resumen.catchError((_) => _vacio);
  }

  static final _vacio = ResumenPro.desdeJson(const {});

  void _elegir(PeriodoPro periodo) {
    if (periodo == _periodo) return;
    setState(() {
      _periodo = periodo;
      _cargar();
    });
  }

  Future<void> _exportar() async {
    final mensajero = ScaffoldMessenger.of(context);
    setState(() => _exportando = true);
    try {
      final lineas = await widget.fuente.ventasDetalle(
        widget.localId,
        _rango.desde,
        _rango.hasta,
      );
      if (lineas.isEmpty) {
        mensajero.showSnackBar(
          const SnackBar(content: Text('No hay ventas para exportar aquí.')),
        );
        return;
      }
      final planilla = ventasACsv(lineas);
      final nombre = nombreArchivoVentas(
        widget.nombreLocal,
        _rango.desde,
        _ahora,
      );
      if (await descargarArchivoTexto(nombre, planilla)) {
        mensajero.showSnackBar(SnackBar(content: Text('Descargando $nombre')));
      } else {
        await Clipboard.setData(ClipboardData(text: planilla));
        mensajero.showSnackBar(
          const SnackBar(
            content: Text('Copiado: pégalo en una planilla de Excel o Sheets.'),
          ),
        );
      }
    } catch (_) {
      mensajero.showSnackBar(
        const SnackBar(content: Text('No se pudo exportar. Intenta de nuevo.')),
      );
    } finally {
      if (mounted) setState(() => _exportando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator.adaptive(
      onRefresh: _refrescar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 120),
        children: [
          ContenidoCentrado(
            anchoMaximo: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SelectorPeriodo(
                  elegido: _periodo,
                  alElegir: _elegir,
                  exportando: _exportando,
                  alExportar: _exportar,
                ),
                const SizedBox(height: 14),
                FutureBuilder<ResumenPro>(
                  future: _resumen,
                  builder: (context, estado) {
                    if (estado.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.only(top: 80),
                        child: Center(child: IndicadorCarga(tamanio: 90)),
                      );
                    }
                    if (estado.hasError || !estado.hasData) {
                      return ErrorPro(alReintentar: () => setState(_cargar));
                    }
                    return _Contenido(
                      resumen: estado.data!,
                      periodo: _periodo,
                      rango: _rango,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectorPeriodo extends StatelessWidget {
  const _SelectorPeriodo({
    required this.elegido,
    required this.alElegir,
    required this.exportando,
    required this.alExportar,
  });

  final PeriodoPro elegido;
  final ValueChanged<PeriodoPro> alElegir;
  final bool exportando;
  final VoidCallback alExportar;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final periodo in PeriodoPro.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: ChoiceChip(
                      label: Text(periodo.etiqueta),
                      selected: periodo == elegido,
                      showCheckmark: false,
                      // Compactas: en un teléfono de 360 entran las cinco.
                      visualDensity: VisualDensity.compact,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      onSelected: (_) => alElegir(periodo),
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: periodo == elegido
                            ? const Color(0xFF3A2500)
                            : colores.texto,
                      ),
                      selectedColor: ColoresPro.oro,
                      backgroundColor: colores.tarjeta,
                      side: BorderSide(
                        color: periodo == elegido
                            ? ColoresPro.oro
                            : colores.borde,
                      ),
                      shape: const StadiumBorder(),
                    ),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: 'Exportar a planilla',
          onPressed: exportando ? null : alExportar,
          icon: exportando
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : const Icon(Icons.file_download_outlined),
        ),
      ],
    );
  }
}

class _Contenido extends StatelessWidget {
  const _Contenido({
    required this.resumen,
    required this.periodo,
    required this.rango,
  });

  final ResumenPro resumen;
  final PeriodoPro periodo;
  final ({DateTime desde, DateTime hasta}) rango;

  void _irAInventario(BuildContext context) =>
      DefaultTabController.maybeOf(context)?.animateTo(1);

  @override
  Widget build(BuildContext context) {
    final totales = resumen.totales;
    if (resumen.vacio) {
      return VacioPro(
        icono: Icons.insights_rounded,
        titulo:
            'Sin ventas ${periodo == PeriodoPro.hoy ? 'hoy' : 'en este periodo'}',
        texto:
            'Cuando vendas por la app o anotes una venta en mano, aquí vas a '
            'ver cuánto ganaste, cuándo vendes más y qué producto te deja más.',
      );
    }
    final mejor = resumen.mejorMomento;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TarjetaGanancia(
          resumen: resumen,
          periodo: periodo,
          alAnotarCostos: () => _irAInventario(context),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: MetricaPro(
                icono: Icons.receipt_long_rounded,
                etiqueta: 'Ventas',
                valor: '${totales.ventas}',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: MetricaPro(
                icono: Icons.inventory_2_outlined,
                etiqueta: 'Unidades',
                valor: '${totales.unidades}',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: MetricaPro(
                icono: Icons.local_offer_outlined,
                etiqueta: 'Por venta',
                valor: bs(totales.ticketPromedio),
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        TituloSeccionPro(
          titulo: periodo == PeriodoPro.hoy ? 'Hoy, por hora' : 'Día a día',
          subtitulo: switch (periodo) {
            PeriodoPro.hoy => 'Toca una barra para ver su hora',
            PeriodoPro.seisMeses => 'Por semana · toca una barra',
            PeriodoPro.todo => 'Por mes · toca una barra',
            _ => 'Toca una barra para ver ese día',
          },
        ),
        const SizedBox(height: 12),
        GraficoVentasPro(tramos: tramosDelPeriodo(resumen, periodo, rango)),
        const SizedBox(height: 26),
        TituloSeccionPro(
          titulo: 'Cuándo vendes',
          subtitulo: mejor == null
              ? null
              : 'Tu mejor momento: los ${nombresDias[mejor.dia - 1]} de '
                    '${mejor.hora} a ${mejor.hora + 1} h',
        ),
        const SizedBox(height: 12),
        MapaCalorPro(celdas: resumen.celdas),
        const SizedBox(height: 26),
        const TituloSeccionPro(
          titulo: 'Lo que más te deja',
          subtitulo: 'Ordenado por ganancia, no por ventas',
        ),
        const SizedBox(height: 12),
        _Ranking(
          productos: resumen.productos,
          alAnotarCostos: () => _irAInventario(context),
        ),
        if (resumen.ingresosEnMano > 0 || resumen.ingresosPedidos > 0) ...[
          const SizedBox(height: 26),
          const TituloSeccionPro(
            titulo: 'Por dónde vendes',
            subtitulo: 'Pedidos por la app y ventas en mano',
          ),
          const SizedBox(height: 12),
          BarraCanalesPro(
            porApp: resumen.ingresosPedidos,
            enMano: resumen.ingresosEnMano,
          ),
        ],
      ],
    );
  }
}

/// Los tramos del gráfico según el periodo: horas de hoy, días, semanas o
/// meses.
List<TramoGraficoPro> tramosDelPeriodo(
  ResumenPro resumen,
  PeriodoPro periodo,
  ({DateTime desde, DateTime hasta}) rango,
) {
  const meses = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];
  String fechaCorta(DateTime fecha) => '${fecha.day}/${fecha.month}';

  switch (periodo) {
    case PeriodoPro.hoy:
      final dia = rango.hasta.weekday;
      final horas = resumen.celdas
          .where((celda) => celda.dia == dia)
          .map((celda) => celda.hora);
      final desde = horas.fold(7, (a, b) => a < b ? a : b);
      final hasta = horas.fold(21, (a, b) => a > b ? a : b);
      return [
        for (var hora = desde; hora <= hasta; hora++)
          TramoGraficoPro(
            etiqueta: hora % 3 == 0 ? '$hora' : '',
            detalle: 'de $hora a ${hora + 1} h',
            ingresos: resumen.celdas
                .where((celda) => celda.dia == dia && celda.hora == hora)
                .fold(0, (suma, celda) => suma + celda.ingresos),
          ),
      ];
    case PeriodoPro.semana || PeriodoPro.mes:
      final dias = resumen.diasCompletos(rango.desde, rango.hasta);
      return [
        for (var i = 0; i < dias.length; i++)
          TramoGraficoPro(
            etiqueta: periodo == PeriodoPro.semana
                ? '${iniciales[dias[i].fecha.weekday - 1]} ${dias[i].fecha.day}'
                : ((dias.length - 1 - i) % 5 == 0
                      ? '${dias[i].fecha.day}'
                      : ''),
            detalle:
                '${nombresDias[dias[i].fecha.weekday - 1]} '
                '${fechaCorta(dias[i].fecha)}',
            ingresos: dias[i].ingresos,
            ganancia: dias[i].ganancia,
          ),
      ];
    case PeriodoPro.seisMeses:
      final dias = resumen.diasCompletos(rango.desde, rango.hasta);
      final semanas = <DateTime, ({double ingresos, double ganancia})>{};
      for (final dia in dias) {
        final lunes = DateTime(
          dia.fecha.year,
          dia.fecha.month,
          dia.fecha.day - (dia.fecha.weekday - 1),
        );
        final previo = semanas[lunes] ?? (ingresos: 0.0, ganancia: 0.0);
        semanas[lunes] = (
          ingresos: previo.ingresos + dia.ingresos,
          ganancia: previo.ganancia + dia.ganancia,
        );
      }
      final claves = semanas.keys.toList()..sort();
      return [
        for (var i = 0; i < claves.length; i++)
          TramoGraficoPro(
            etiqueta: (claves.length - 1 - i) % 4 == 0
                ? fechaCorta(claves[i])
                : '',
            detalle: 'semana del ${fechaCorta(claves[i])}',
            ingresos: semanas[claves[i]]!.ingresos,
            ganancia: semanas[claves[i]]!.ganancia,
          ),
      ];
    case PeriodoPro.todo:
      if (resumen.dias.isEmpty) return const [];
      final primero = resumen.dias
          .map((dia) => dia.fecha)
          .reduce((a, b) => a.isBefore(b) ? a : b);
      final porMes = <(int, int), ({double ingresos, double ganancia})>{};
      for (final dia in resumen.dias) {
        final clave = (dia.fecha.year, dia.fecha.month);
        final previo = porMes[clave] ?? (ingresos: 0.0, ganancia: 0.0);
        porMes[clave] = (
          ingresos: previo.ingresos + dia.ingresos,
          ganancia: previo.ganancia + dia.ganancia,
        );
      }
      final tramos = <TramoGraficoPro>[];
      var cursor = DateTime(primero.year, primero.month);
      final fin = DateTime(rango.hasta.year, rango.hasta.month);
      while (!cursor.isAfter(fin)) {
        final datos = porMes[(cursor.year, cursor.month)];
        tramos.add(
          TramoGraficoPro(
            etiqueta: meses[cursor.month - 1],
            detalle: '${meses[cursor.month - 1]} ${cursor.year}',
            ingresos: datos?.ingresos ?? 0,
            ganancia: datos?.ganancia ?? 0,
          ),
        );
        cursor = DateTime(cursor.year, cursor.month + 1);
      }
      return tramos;
  }
}

class _TarjetaGanancia extends StatelessWidget {
  const _TarjetaGanancia({
    required this.resumen,
    required this.periodo,
    required this.alAnotarCostos,
  });

  final ResumenPro resumen;
  final PeriodoPro periodo;
  final VoidCallback alAnotarCostos;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final totales = resumen.totales;
    final anterior = resumen.anterior;
    final margen = totales.margen;
    final cambio = periodo.comparaConAnterior && anterior.ganancia.abs() > 0.009
        ? (totales.ganancia - anterior.ganancia) / anterior.ganancia.abs()
        : null;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colores.heroe,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33201F1F),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -60,
            top: -70,
            child: Container(
              width: 210,
              height: 210,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    ColoresPro.oro.withValues(alpha: .28),
                    ColoresPro.oro.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GANANCIA · ${periodo.etiqueta.toUpperCase()}',
                  style: const TextStyle(
                    color: Color(0xBFE6E1D5),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    bs(totales.ganancia),
                    style: const TextStyle(
                      color: ColoresPro.crema,
                      fontSize: 40,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1.6,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (margen != null)
                      _Pastilla(
                        texto: 'Margen ${porcentaje(margen)}',
                        color: ColoresPro.oro,
                        tinta: const Color(0xFF3A2500),
                      ),
                    if (cambio != null)
                      _Pastilla(
                        texto:
                            '${cambio >= 0 ? '▲' : '▼'} '
                            '${porcentaje(cambio.abs())} vs el periodo anterior',
                        color: (cambio >= 0 ? ColoresPro.sube : ColoresPro.baja)
                            .withValues(alpha: .22),
                        tinta: cambio >= 0
                            ? const Color(0xFF8EE3B0)
                            : const Color(0xFFF2B4A2),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(height: 1, color: const Color(0x1FE6E1D5)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _DatoHeroe(
                        titulo: 'Vendiste',
                        valor: bs(totales.ingresos),
                      ),
                    ),
                    Expanded(
                      child: _DatoHeroe(
                        titulo: 'Te costó',
                        valor: bs(totales.costo),
                      ),
                    ),
                  ],
                ),
                if (totales.ingresosSinCosto > 0) ...[
                  const SizedBox(height: 14),
                  Material(
                    color: const Color(0x14E6E1D5),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: alAnotarCostos,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: ColoresPro.oro,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                '${bs(totales.ingresosSinCosto)} vendidos de '
                                'productos sin costo no cuentan en la ganancia.',
                                style: const TextStyle(
                                  color: Color(0xD9E6E1D5),
                                  fontSize: 12,
                                  height: 1.3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'Anotar',
                              style: TextStyle(
                                color: ColoresPro.oro,
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                if (totales.costosEstimados) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Algunas ventas son de antes de anotar el costo: usan el '
                    'costo de hoy.',
                    style: TextStyle(
                      color: Color(0x99E6E1D5),
                      fontSize: 11,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pastilla extends StatelessWidget {
  const _Pastilla({
    required this.texto,
    required this.color,
    required this.tinta,
  });

  final String texto;
  final Color color;
  final Color tinta;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      texto,
      style: TextStyle(
        color: tinta,
        fontSize: 11.5,
        fontWeight: FontWeight.w900,
      ),
    ),
  );
}

class _DatoHeroe extends StatelessWidget {
  const _DatoHeroe({required this.titulo, required this.valor});

  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        titulo,
        style: const TextStyle(color: Color(0xA6E6E1D5), fontSize: 11.5),
      ),
      const SizedBox(height: 2),
      Text(
        valor,
        style: const TextStyle(
          color: ColoresPro.crema,
          fontSize: 16,
          fontWeight: FontWeight.w900,
        ),
      ),
    ],
  );
}

class _Ranking extends StatefulWidget {
  const _Ranking({required this.productos, required this.alAnotarCostos});

  final List<ProductoGananciaPro> productos;
  final VoidCallback alAnotarCostos;

  @override
  State<_Ranking> createState() => _RankingState();
}

class _RankingState extends State<_Ranking> {
  static const _visibles = 5;
  bool _todos = false;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final productos = widget.productos;
    final mejor = productos.fold<double>(
      0,
      (m, producto) => (producto.ganancia ?? 0) > m ? producto.ganancia! : m,
    );
    final mostrados = _todos ? productos : productos.take(_visibles).toList();

    return TarjetaPro(
      relleno: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          for (var i = 0; i < mostrados.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colores.borde),
            _FilaRanking(
              puesto: i + 1,
              producto: mostrados[i],
              fraccion: mejor <= 0 || mostrados[i].ganancia == null
                  ? 0
                  : (mostrados[i].ganancia! / mejor).clamp(0, 1),
              alAnotarCosto: widget.alAnotarCostos,
            ),
          ],
          if (productos.length > _visibles)
            TextButton(
              onPressed: () => setState(() => _todos = !_todos),
              child: Text(_todos ? 'Ver menos' : 'Ver los ${productos.length}'),
            ),
        ],
      ),
    );
  }
}

class _FilaRanking extends StatelessWidget {
  const _FilaRanking({
    required this.puesto,
    required this.producto,
    required this.fraccion,
    required this.alAnotarCosto,
  });

  final int puesto;
  final ProductoGananciaPro producto;
  final double fraccion;
  final VoidCallback alAnotarCosto;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final margen = producto.margen;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colores.tarjetaAlta,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(producto.emoji, style: const TextStyle(fontSize: 22)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  producto.nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colores.texto,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${producto.unidades} vendidos · ${bs(producto.ingresos)}',
                  style: TextStyle(color: colores.textoSuave, fontSize: 11.5),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: fraccion,
                    minHeight: 4,
                    color: puesto == 1 ? ColoresPro.oro : ColoresPro.oroOscuro,
                    backgroundColor: colores.tarjetaAlta,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (producto.ganancia != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  bs(producto.ganancia!),
                  style: TextStyle(
                    color: colores.texto,
                    fontWeight: FontWeight.w900,
                    fontSize: 14.5,
                  ),
                ),
                if (margen != null)
                  Text(
                    'margen ${porcentaje(margen)}',
                    style: const TextStyle(
                      color: ColoresPro.oroOscuro,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            )
          else
            ActionChip(
              label: const Text('Sin costo'),
              onPressed: alAnotarCosto,
              visualDensity: VisualDensity.compact,
              labelStyle: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: ColoresPro.baja,
              ),
              side: BorderSide(color: ColoresPro.baja.withValues(alpha: .4)),
              backgroundColor: Colors.transparent,
            ),
        ],
      ),
    );
  }
}
