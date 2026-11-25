import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../elementos_compartidos/estados_aplicacion/indicador_carga.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../datos/repositorio_pro.dart';
import '../diseno/dialogos_pro.dart';
import '../diseno/hojas_pro.dart';
import '../diseno/marca_pro.dart';
import '../modelos/modelos_pro.dart';

/// Cuánto preparar para mañana, qué está por agotarse, y el costo y margen de
/// cada producto, con su receta.
class PestanaInventarioPro extends StatefulWidget {
  const PestanaInventarioPro({
    required this.fuente,
    required this.localId,
    required this.version,
    required this.alCambiar,
    super.key,
  });

  final FuenteDatosPro fuente;
  final String localId;
  final ValueListenable<int> version;

  /// Avisa a las otras pestañas: un costo o una tanda cambian la ganancia.
  final VoidCallback alCambiar;

  @override
  State<PestanaInventarioPro> createState() => _PestanaInventarioProState();
}

class _PestanaInventarioProState extends State<PestanaInventarioPro>
    with AutomaticKeepAliveClientMixin {
  late Future<(List<ProductoPro>, SugerenciasPro)> _datos;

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
    _datos = (
      widget.fuente.productos(widget.localId),
      widget.fuente.sugerencias(widget.localId),
    ).wait;
  }

  Future<void> _refrescar() async {
    setState(_cargar);
    try {
      await _datos;
    } catch (_) {}
  }

  void _cambio() => widget.alCambiar();

  Future<void> _editarCosto(ProductoPro producto) async {
    if (await mostrarDialogoCostoPro(context, widget.fuente, producto)) {
      _cambio();
    }
  }

  Future<void> _editarReceta(ProductoPro producto) async {
    if (await mostrarEditorRecetaPro(
      context,
      widget.fuente,
      widget.localId,
      producto,
    )) {
      _cambio();
    }
  }

  Future<void> _preparar(ProductoPro producto, {int tandas = 1}) async {
    final resultado = await mostrarHojaTandaPro(
      context,
      widget.fuente,
      producto,
      tandas: tandas,
    );
    if (resultado == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '+${resultado.unidades} ${producto.nombre.toLowerCase()} · '
          'ahora tienes ${resultado.stock}',
        ),
      ),
    );
    _cambio();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator.adaptive(
      onRefresh: _refrescar,
      child: FutureBuilder<(List<ProductoPro>, SugerenciasPro)>(
        future: _datos,
        builder: (context, estado) {
          if (estado.connectionState != ConnectionState.done) {
            return const Center(child: IndicadorCarga(tamanio: 90));
          }
          if (estado.hasError || !estado.hasData) {
            return ErrorPro(alReintentar: () => setState(_cargar));
          }
          final (productos, sugerencias) = estado.data!;
          final porId = {
            for (final producto in productos) producto.id: producto,
          };
          final bajos = productos.where((producto) => producto.stockBajo);
          final sinCosto = productos
              .where((producto) => producto.costo == null)
              .length;

          return ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            children: [
              ContenidoCentrado(
                anchoMaximo: 760,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (productos.isEmpty)
                      const VacioPro(
                        icono: Icons.inventory_2_outlined,
                        titulo: 'Todavía no tienes productos',
                        texto:
                            'Agrégalos en Mi local y vuelve: aquí les anotas '
                            'el costo, el aviso de stock y la receta.',
                      )
                    else ...[
                      _TarjetaManana(
                        sugerencias: sugerencias,
                        porId: porId,
                        alPreparar: _preparar,
                      ),
                      if (sugerencias.insumosBajos.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _AvisoInsumos(insumos: sugerencias.insumosBajos),
                      ],
                      const SizedBox(height: 26),
                      TituloSeccionPro(
                        titulo: 'Tus productos',
                        subtitulo: sinCosto == 0
                            ? 'Costo, margen, aviso de stock y receta'
                            : sinCosto == 1
                            ? '1 sin costo: anótalo para ver tu ganancia'
                            : '$sinCosto sin costo: anótalos para ver tu '
                                  'ganancia',
                      ),
                      if (bajos.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final producto in bajos)
                              Chip(
                                avatar: const Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color: ColoresPro.baja,
                                ),
                                label: Text(
                                  producto.stock == 0
                                      ? '${producto.nombre}: agotado'
                                      : '${producto.nombre}: quedan '
                                            '${producto.stock}',
                                ),
                                labelStyle: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                                visualDensity: VisualDensity.compact,
                                side: BorderSide(
                                  color: ColoresPro.baja.withValues(alpha: .35),
                                ),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      for (final producto in productos) ...[
                        _TarjetaProducto(
                          producto: producto,
                          alEditarCosto: () => _editarCosto(producto),
                          alEditarReceta: () => _editarReceta(producto),
                          alPreparar: producto.tieneReceta
                              ? () => _preparar(producto)
                              : null,
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TarjetaManana extends StatelessWidget {
  const _TarjetaManana({
    required this.sugerencias,
    required this.porId,
    required this.alPreparar,
  });

  final SugerenciasPro sugerencias;
  final Map<String, ProductoPro> porId;
  final Future<void> Function(ProductoPro producto, {int tandas}) alPreparar;

  /// Solo se ofrece preparar lo que tiene receta y hace falta.
  VoidCallback? _accionPreparar(SugerenciaPro sugerencia) {
    final producto = porId[sugerencia.id];
    if (producto == null || !producto.tieneReceta || sugerencia.preparar <= 0) {
      return null;
    }
    return () => alPreparar(producto, tandas: sugerencia.tandasSugeridas ?? 1);
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final dia = sugerencias.nombreDia;
    final filas = sugerencias.productos;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colores.heroe,
        ),
        borderRadius: BorderRadius.circular(26),
      ),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.wb_twilight_rounded, color: ColoresPro.oro),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Para mañana, $dia',
                  style: const TextStyle(
                    color: ColoresPro.crema,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            filas.isEmpty
                ? 'Cuando tengas unas semanas de ventas, aquí te digo cuánto '
                      'preparar según lo que vendiste otros $dia.'
                : 'Según lo que vendiste los últimos cuatro $dia, con un poco '
                      'de colchón.',
            style: const TextStyle(
              color: Color(0xB3E6E1D5),
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          for (final sugerencia in filas)
            _FilaManana(
              sugerencia: sugerencia,
              alPreparar: _accionPreparar(sugerencia),
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _FilaManana extends StatelessWidget {
  const _FilaManana({required this.sugerencia, required this.alPreparar});

  final SugerenciaPro sugerencia;
  final VoidCallback? alPreparar;

  @override
  Widget build(BuildContext context) {
    final tandas = sugerencia.tandasSugeridas;
    final detalle = sugerencia.promedio > 0
        ? 'Suelen salir ${formatearCantidad(sugerencia.promedio)} · '
              'tienes ${sugerencia.stock}'
        : 'Tienes ${sugerencia.stock}: está en su mínimo';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Text(sugerencia.emoji, style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sugerencia.nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ColoresPro.crema,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  detalle,
                  style: const TextStyle(
                    color: Color(0x99E6E1D5),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (sugerencia.preparar > 0)
            Material(
              color: ColoresPro.oro,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: alPreparar,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  child: Text(
                    alPreparar != null && tandas != null
                        ? 'Prepara ${sugerencia.preparar} · '
                              '${tandas == 1 ? '1 tanda' : '$tandas tandas'}'
                        : 'Prepara ${sugerencia.preparar}',
                    style: const TextStyle(
                      color: Color(0xFF3A2500),
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            )
          else
            const Text(
              'Te alcanza',
              style: TextStyle(
                color: Color(0xFF8EE3B0),
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
        ],
      ),
    );
  }
}

class _AvisoInsumos extends StatelessWidget {
  const _AvisoInsumos({required this.insumos});

  final List<InsumoPro> insumos;

  @override
  Widget build(BuildContext context) => TarjetaPro(
    alTocar: () => DefaultTabController.maybeOf(context)?.animateTo(2),
    relleno: const EdgeInsets.fromLTRB(16, 14, 12, 14),
    child: Row(
      children: [
        const Icon(Icons.kitchen_rounded, color: ColoresPro.baja),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Se están acabando: '
            '${insumos.map((insumo) => '${insumo.nombre.toLowerCase()} (${insumo.cantidadConUnidad})').join(', ')}.',
            style: TextStyle(
              color: ColoresPro.of(context).texto,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ),
        const Icon(Icons.chevron_right_rounded),
      ],
    ),
  );
}

class _TarjetaProducto extends StatelessWidget {
  const _TarjetaProducto({
    required this.producto,
    required this.alEditarCosto,
    required this.alEditarReceta,
    required this.alPreparar,
  });

  final ProductoPro producto;
  final VoidCallback alEditarCosto;
  final VoidCallback alEditarReceta;
  final VoidCallback? alPreparar;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final margen = producto.margen;
    final ganancia = producto.ganancia;

    return TarjetaPro(
      relleno: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colores.tarjetaAlta,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Text(
                  producto.emoji,
                  style: const TextStyle(fontSize: 24),
                ),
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
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '${bs(producto.precio)} · '),
                          TextSpan(
                            text: producto.stock == 0
                                ? 'agotado'
                                : 'stock ${producto.stock}',
                            style: TextStyle(
                              color: producto.stockBajo
                                  ? ColoresPro.baja
                                  : null,
                              fontWeight: producto.stockBajo
                                  ? FontWeight.w900
                                  : null,
                            ),
                          ),
                          if (producto.minimo != null)
                            TextSpan(text: ' (aviso en ${producto.minimo})'),
                        ],
                      ),
                      style: TextStyle(color: colores.textoSuave, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (margen != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      porcentaje(margen),
                      style: TextStyle(
                        color: margen >= 0
                            ? ColoresPro.oroOscuro
                            : ColoresPro.baja,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'margen',
                      style: TextStyle(
                        color: colores.textoSuave,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            producto.costo == null
                ? 'Sin costo anotado: no sé cuánto ganas con este.'
                : 'Te cuesta ${bs(producto.costo!)} · ganas '
                      '${bs(ganancia!)} por unidad'
                      '${producto.tieneReceta ? ' (según la receta)' : ''}',
            style: TextStyle(
              color: producto.costo == null ? ColoresPro.baja : colores.texto,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (producto.tieneReceta) ...[
            const SizedBox(height: 3),
            Text(
              'Una tanda rinde ${producto.rinde} · '
              '${producto.tandasPosibles == null
                  ? ''
                  : producto.tandasPosibles == 0
                  ? 'no te alcanzan los insumos para otra'
                  : 'te alcanza para ${producto.tandasPosibles == 1 ? '1 tanda' : '${producto.tandasPosibles} tandas'}'}',
              style: TextStyle(color: colores.textoSuave, fontSize: 12),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: alEditarCosto,
                icon: const Icon(Icons.sell_outlined, size: 18),
                label: Text(
                  producto.costo == null && !producto.tieneReceta
                      ? 'Anotar costo'
                      : 'Costo y aviso',
                ),
              ),
              TextButton.icon(
                onPressed: alEditarReceta,
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: Text(producto.tieneReceta ? 'Receta' : 'Hacer receta'),
              ),
              if (alPreparar != null)
                TextButton.icon(
                  onPressed: alPreparar,
                  icon: const Icon(Icons.soup_kitchen_outlined, size: 18),
                  label: const Text('Preparé'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
