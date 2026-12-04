import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../comun/componentes_comerciales.dart';
import '../comun/graficos_comerciales.dart';
import 'datos_finanzas_simuladas.dart';
import '../publicidad/pantalla/pantalla_detalle_campana.dart';
import '../publicidad/publicidad_compartida.dart';

/// Lista con el ancho y los márgenes de las pestañas de Mis finanzas.
Widget _lista(BuildContext context, List<Widget> hijos) => ListView(
  padding: EdgeInsets.fromLTRB(
    16,
    14,
    16,
    32 + MediaQuery.paddingOf(context).bottom,
  ),
  children: [
    ContenidoCentrado(
      anchoMaximo: 760,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: hijos,
      ),
    ),
  ],
);

/// "Bs 210 más que la semana pasada": la comparación dicha en palabras.
String compararVentas(double actual, double anterior, String periodo) {
  final diferencia = (actual - anterior).round();
  if (diferencia == 0) return 'Igual que $periodo';
  final cuanto = formatoBs(diferencia.abs().toDouble());
  return diferencia > 0
      ? '$cuanto más que $periodo'
      : '$cuanto menos que $periodo';
}

// ------------------------------------------------------------ Estadísticas

class PestanaEstadisticas extends StatefulWidget {
  const PestanaEstadisticas({
    this.repositorio = const RepositorioFinanzasEjemplo(),
    super.key,
  });

  final RepositorioFinanzasSimuladas repositorio;

  @override
  State<PestanaEstadisticas> createState() => _PestanaEstadisticasState();
}

class _PestanaEstadisticasState extends State<PestanaEstadisticas>
    with AutomaticKeepAliveClientMixin {
  var _periodo = PeriodoEstadisticas.semana;

  /// Cada periodo se pide una vez y queda en memoria.
  final _cache = <PeriodoEstadisticas, Future<EstadisticasVentas>>{};

  Future<EstadisticasVentas> _datos(PeriodoEstadisticas p) =>
      _cache[p] ??= widget.repositorio.estadisticas(p);

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _lista(context, [
      SelectorSegmentado<PeriodoEstadisticas>(
        opciones: const {
          PeriodoEstadisticas.semana: 'Esta semana',
          PeriodoEstadisticas.mes: 'Este mes',
        },
        valor: _periodo,
        alCambiar: (p) => setState(() => _periodo = p),
      ),
      if (widget.repositorio.esSimulado) ...[
        const SizedBox(height: 10),
        const Center(child: AvisoDatosEjemplo()),
      ],
      const SizedBox(height: 14),
      CargaComercial<EstadisticasVentas>(
        key: ValueKey(_periodo),
        cargar: () => _datos(_periodo),
        bloques: const [120, 200, 160],
        construir: (context, e) => _Estadisticas(e, periodo: _periodo),
      ),
    ]);
  }
}

class _Estadisticas extends StatelessWidget {
  const _Estadisticas(this.e, {required this.periodo});

  final EstadisticasVentas e;
  final PeriodoEstadisticas periodo;

  @override
  Widget build(BuildContext context) {
    final semana = periodo == PeriodoEstadisticas.semana;
    final anterior = semana ? 'la semana pasada' : 'el mes pasado';
    final subio = e.ventasBs >= e.ventasAnterioresBs;
    final tono = context.segunTema(
      ConfiguracionTema.grafito,
      ConfiguracionTema.crema,
    );
    final mejorBloque = e.porHorario.reduce(
      (a, b) => a.ventasBs >= b.ventasBs ? a : b,
    );
    final maximoBloque = mejorBloque.ventasBs;
    final maximoProducto = e.masVendidos.isEmpty
        ? 1
        : e.masVendidos.first.unidades;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AparicionEscalonada(
          orden: 0,
          child: PanelComercial(
            padding: const EdgeInsets.all(18),
            child: CifraComercial(
              grande: true,
              valor: formatoBs(e.ventasBs),
              etiqueta:
                  'Vendiste ${semana ? 'esta semana' : 'este mes'} en '
                  '${e.pedidos} pedidos',
              nota: compararVentas(e.ventasBs, e.ventasAnterioresBs, anterior),
              colorNota: subio ? colorExito(context) : colorAlerta(context),
            ),
          ),
        ),
        const SubtituloComercial('Ventas por día', arriba: 18),
        AparicionEscalonada(
          orden: 1,
          child: PanelComercial(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GraficoBarras(
                  valores: e.ventas,
                  etiquetas: e.etiquetas,
                  comparacion: e.ventasAnteriores,
                  color: tono,
                  descripcion: 'Ventas por ${semana ? 'día' : 'semana'}',
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: LeyendaComparacion(
                    actual: semana ? 'Esta semana' : 'Este mes',
                    anterior: semana ? 'Semana pasada' : 'Mes pasado',
                    color: tono,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SubtituloComercial('Ventas por horario'),
        AparicionEscalonada(
          orden: 2,
          child: PanelComercial(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final b in e.porHorario) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: b.nombre,
                                style: TextStyle(
                                  color: context.colorTexto,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              TextSpan(
                                text: '  de ${b.horas}',
                                style: TextStyle(
                                  color: context.colorTextoSuave,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Text(
                        formatoBs(b.ventasBs),
                        style: TextStyle(
                          color: context.colorTexto,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  BarraAvance(
                    valor: b.ventasBs / maximoBloque,
                    color: b == mejorBloque
                        ? tono
                        : context.colorTexto.withValues(alpha: .25),
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  'Vendes más al ${mejorBloque.nombre.toLowerCase()}.',
                  style: TextStyle(
                    color: context.colorTexto,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SubtituloComercial('Lo más vendido'),
        AparicionEscalonada(
          orden: 3,
          child: PanelComercial(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Column(
              children: [
                for (final p in e.masVendidos)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Text(p.emoji, style: const TextStyle(fontSize: 22)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.nombre,
                                style: TextStyle(
                                  color: context.colorTexto,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              BarraAvance(
                                valor: p.unidades / maximoProducto,
                                color: tono,
                                alto: 6,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${p.unidades} u.',
                          style: TextStyle(
                            color: context.colorTexto,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        SubtituloComercial(
          'Publicidad',
          accion: 'Ver anuncios',
          alTocarAccion: () => Navigator.of(context).push(
            PantallaResultadosAnuncios.ruta(PublicidadCompartida.controlador),
          ),
        ),
        AparicionEscalonada(
          orden: 4,
          child: PanelComercial(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${e.pedidosPorPublicidad} de ${e.pedidos} pedidos llegaron '
                  'por un anuncio',
                  style: TextStyle(
                    color: context.colorTexto,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                BarraAvance(
                  valor: e.pedidos == 0
                      ? 0
                      : e.pedidosPorPublicidad / e.pedidos,
                  color: ConfiguracionTema.naranjaCoral,
                ),
                const SizedBox(height: 12),
                Text(
                  'Invertiste ${formatoMiles(e.inversionCreditos)} créditos '
                  '(${formatoBs(e.inversionCreditos / 10)}) y esos pedidos '
                  'sumaron ${formatoBs(e.ventasPorPublicidadBs)} en ventas.',
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 13.5,
                    height: 1.4,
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

// ------------------------------------------------------------ Inventario

class PestanaInventario extends StatefulWidget {
  const PestanaInventario({
    this.repositorio = const RepositorioFinanzasEjemplo(),
    super.key,
  });

  final RepositorioFinanzasSimuladas repositorio;

  @override
  State<PestanaInventario> createState() => _PestanaInventarioState();
}

class _PestanaInventarioState extends State<PestanaInventario>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _lista(context, [
      if (widget.repositorio.esSimulado) ...[
        const Center(child: AvisoDatosEjemplo()),
        const SizedBox(height: 12),
      ],
      CargaComercial<InventarioDelDia>(
        cargar: widget.repositorio.inventario,
        bloques: const [130, 84, 84, 84],
        construir: (context, inv) => _Inventario(inv),
      ),
    ]);
  }
}

class _Inventario extends StatelessWidget {
  const _Inventario(this.inv);

  final InventarioDelDia inv;

  @override
  Widget build(BuildContext context) {
    // Lo que más cambia respecto de hoy va primero en el consejo.
    final cambios = [...inv.items]
      ..sort(
        (a, b) => (b.preparadas - b.recomendadoManana).abs().compareTo(
          (a.preparadas - a.recomendadoManana).abs(),
        ),
      );
    final consejos = cambios
        .where((i) => i.recomendadoManana != i.preparadas)
        .take(2)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (consejos.isNotEmpty)
          AparicionEscalonada(
            orden: 0,
            child: _ConsejoManana(dia: inv.diaManana, items: consejos),
          ),
        const SubtituloComercial('Hoy', arriba: 18),
        for (final (i, item) in inv.items.indexed) ...[
          AparicionEscalonada(
            orden: i + 1,
            child: _TarjetaItem(item: item, dia: inv.diaManana),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _ConsejoManana extends StatelessWidget {
  const _ConsejoManana({required this.dia, required this.items});

  final String dia;
  final List<ItemInventario> items;

  static const _crema = ConfiguracionTema.crema;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
    decoration: BoxDecoration(
      color: context.segunTema(
        ConfiguracionTema.grafito,
        ConfiguracionTema.superficieOscura,
      ),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.lightbulb_outline_rounded,
              color: ConfiguracionTema.amarilloDorado,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'Para mañana, $dia',
              style: const TextStyle(
                color: _crema,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        for (final item in items) ...[
          const SizedBox(height: 10),
          Text(
            _consejo(item),
            style: const TextStyle(color: _crema, fontSize: 14, height: 1.4),
          ),
        ],
      ],
    ),
  );

  String _consejo(ItemInventario i) {
    final menos = i.recomendadoManana < i.preparadas;
    return 'Prepara ${i.recomendadoManana} ${i.nombre.toLowerCase()} '
        '${menos ? 'en vez de' : 'en lugar de solo'} ${i.preparadas}: '
        'los $dia sueles vender ${i.promedioManana}.';
  }
}

/// Un producto del inventario. Cerrado muestra lo esencial; al tocarlo se
/// abre con el detalle y lo que conviene preparar mañana.
class _TarjetaItem extends StatefulWidget {
  const _TarjetaItem({required this.item, required this.dia});

  final ItemInventario item;
  final String dia;

  @override
  State<_TarjetaItem> createState() => _TarjetaItemState();
}

class _TarjetaItemState extends State<_TarjetaItem> {
  bool _abierto = false;

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    final pocas = i.existencias <= 3;
    return PanelTocable(
      alTocar: () {
        RetroalimentacionHaptica.seleccion();
        setState(() => _abierto = !_abierto);
      },
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(i.emoji, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i.nombre,
                      style: TextStyle(
                        color: context.colorTexto,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Vendiste ${i.vendidas} de ${i.preparadas}',
                      style: TextStyle(
                        color: context.colorTextoSuave,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${i.existencias}',
                    style: TextStyle(
                      color: pocas ? colorAlerta(context) : context.colorTexto,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    'en stock',
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              AnimatedRotation(
                turns: _abierto ? .5 : 0,
                duration: const Duration(milliseconds: 220),
                child: Icon(
                  Icons.expand_more_rounded,
                  color: context.colorTextoSuave,
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_abierto
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: CifraComercial(
                                valor: '${i.preparadas}',
                                etiqueta: 'Preparadas hoy',
                              ),
                            ),
                            Expanded(
                              child: CifraComercial(
                                valor: '${i.vendidas}',
                                etiqueta: 'Vendidas',
                              ),
                            ),
                            Expanded(
                              child: CifraComercial(
                                valor: '${i.sobrantes}',
                                etiqueta: 'Sobraron',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.colorTexto.withValues(alpha: .05),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              'Los ${widget.dia} sueles vender '
                              '${i.promedioManana}. Mañana conviene preparar '
                              '${i.recomendadoManana}.',
                              style: TextStyle(
                                color: context.colorTexto,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
