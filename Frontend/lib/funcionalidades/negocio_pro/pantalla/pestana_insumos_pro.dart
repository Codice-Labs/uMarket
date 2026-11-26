import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../elementos_compartidos/estados_aplicacion/mensaje_fallo.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../datos/repositorio_pro.dart';
import '../diseno/dialogos_pro.dart';
import '../diseno/marca_pro.dart';
import '../modelos/modelos_pro.dart';

/// Lo que se usa para hacer los productos: cuánto hay, cuánto cuesta y en
/// qué recetas va.
class PestanaInsumosPro extends StatefulWidget {
  const PestanaInsumosPro({
    required this.fuente,
    required this.localId,
    required this.version,
    required this.alCambiar,
    super.key,
  });

  final FuenteDatosPro fuente;
  final String localId;
  final ValueListenable<int> version;
  final VoidCallback alCambiar;

  @override
  State<PestanaInsumosPro> createState() => _PestanaInsumosProState();
}

class _PestanaInsumosProState extends State<PestanaInsumosPro>
    with AutomaticKeepAliveClientMixin {
  late Future<List<InsumoPro>> _insumos;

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

  void _cargar() => _insumos = widget.fuente.insumos(widget.localId);

  Future<void> _refrescar() async {
    setState(_cargar);
    try {
      await _insumos;
    } catch (_) {}
  }

  Future<void> _nuevo({InsumoPro? insumo}) async {
    final id = await mostrarDialogoInsumoPro(
      context,
      widget.fuente,
      widget.localId,
      insumo: insumo,
    );
    if (id != null) widget.alCambiar();
  }

  Future<void> _comprar(InsumoPro insumo) async {
    if (await mostrarDialogoCompraPro(context, widget.fuente, insumo)) {
      widget.alCambiar();
    }
  }

  Future<void> _borrar(InsumoPro insumo) async {
    try {
      if (await confirmarBorrarInsumoPro(context, widget.fuente, insumo)) {
        widget.alCambiar();
      }
    } catch (fallo) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            mensajeDeFallo(fallo, porDefecto: 'No se pudo borrar.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator.adaptive(
      onRefresh: _refrescar,
      child: FutureBuilder<List<InsumoPro>>(
        future: _insumos,
        builder: (context, estado) {
          if (estado.connectionState != ConnectionState.done) {
            return const Center(child: CargandoPro());
          }
          if (estado.hasError || !estado.hasData) {
            return ErrorPro(alReintentar: () => setState(_cargar));
          }
          final insumos = estado.data!;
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
                    if (insumos.isEmpty)
                      VacioPro(
                        icono: Icons.kitchen_rounded,
                        titulo: 'Anota tus insumos',
                        texto:
                            'Queso, harina, huevos… Con lo que te cuestan, U '
                            'market calcula cuánto te sale cada producto y te '
                            'avisa antes de que se acaben.',
                        accion: FilledButton.icon(
                          onPressed: _nuevo,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Agregar insumo'),
                        ),
                      )
                    else ...[
                      _Resumen(insumos: insumos, alAgregar: _nuevo),
                      const SizedBox(height: 14),
                      for (final insumo in insumos) ...[
                        _TarjetaInsumo(
                          insumo: insumo,
                          alComprar: () => _comprar(insumo),
                          alEditar: () => _nuevo(insumo: insumo),
                          alBorrar: () => _borrar(insumo),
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

class _Resumen extends StatelessWidget {
  const _Resumen({required this.insumos, required this.alAgregar});

  final List<InsumoPro> insumos;
  final VoidCallback alAgregar;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final valor = insumos.fold<double>(
      0,
      (suma, insumo) => suma + insumo.valor,
    );
    final bajos = insumos.where((insumo) => insumo.bajo).length;
    return TarjetaPro(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tienes ${bs(valor)} en insumos',
                  style: TextStyle(
                    color: colores.texto,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${insumos.length} ${insumos.length == 1 ? 'insumo' : 'insumos'}'
                  '${bajos == 0 ? '' : ' · $bajos por acabarse'}',
                  style: TextStyle(
                    color: bajos == 0
                        ? colores.textoSuave
                        : ColoresPro.of(context).baja,
                    fontSize: 12.5,
                    fontWeight: bajos == 0 ? null : FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          FilledButton.icon(
            onPressed: alAgregar,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Insumo'),
          ),
        ],
      ),
    );
  }
}

class _TarjetaInsumo extends StatelessWidget {
  const _TarjetaInsumo({
    required this.insumo,
    required this.alComprar,
    required this.alEditar,
    required this.alBorrar,
  });

  final InsumoPro insumo;
  final VoidCallback alComprar;
  final VoidCallback alEditar;
  final VoidCallback alBorrar;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return TarjetaPro(
      relleno: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  insumo.nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colores.texto,
                    fontWeight: FontWeight.w900,
                    fontSize: 15.5,
                  ),
                ),
              ),
              if (insumo.bajo)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: ColoresPro.of(context).baja.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Se acaba',
                    style: TextStyle(
                      color: ColoresPro.of(context).baja,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Tienes ${insumo.cantidadConUnidad}',
                  style: TextStyle(
                    color: insumo.bajo
                        ? ColoresPro.of(context).baja
                        : colores.texto,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextSpan(
                  text:
                      ' · ${bs(insumo.costoPorUnidad)} cada ${insumo.unidad}'
                      '${insumo.minimo == null ? '' : ' · aviso en ${formatearCantidad(insumo.minimo!)}'}',
                ),
              ],
            ),
            style: TextStyle(color: colores.textoSuave, fontSize: 12.5),
          ),
          if (insumo.usadoEn.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              'Va en: ${insumo.usadoEn.join(', ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: colores.textoSuave, fontSize: 12),
            ),
          ],
          Row(
            children: [
              TextButton.icon(
                onPressed: alComprar,
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                label: const Text('Compré'),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Editar',
                onPressed: alEditar,
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
              IconButton(
                tooltip: 'Borrar',
                onPressed: alBorrar,
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
