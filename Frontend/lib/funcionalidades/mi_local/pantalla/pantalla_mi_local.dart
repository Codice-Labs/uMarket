import 'package:flutter/material.dart';

import '../../../elementos_compartidos/imagenes/ancho_para_cubrir.dart';
import '../../../elementos_compartidos/imagenes/foto_red.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../finanzas_local/pantalla/pantalla_finanzas_local.dart';
import '../../inicio_marketplace/modelos/producto_marketplace.dart';
import '../../herramientas_comerciales/acceso_mi_local.dart';
import '../../negocio_pro/diseno/acceso_pro_mi_local.dart';
import '../../publicar_producto/logica/vigencia_publicacion.dart';
import '../../visualizaciones/indicador_vistas.dart';
import '../diseno/dialogo_producto.dart';
import '../diseno/dialogo_volver_a_publicar.dart';
import '../logica/controlador_mi_local.dart';
import '../../../elementos_compartidos/estados_aplicacion/mensaje_fallo.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Panel para administrar el inventario del local.
class PantallaMiLocal extends StatelessWidget {
  const PantallaMiLocal({required this.controlador, super.key});

  final ControladorMiLocal controlador;

  Future<void> _agregar(BuildContext context) async {
    final datos = await mostrarDialogoProducto(context, esPersonal: false);
    if (datos == null || !context.mounted) return;

    // Desde aqui el destino es el local, no el espacio personal: es la
    // diferencia entre un producto del catalogo y una publicacion suelta.
    await _conAviso(
      context,
      'No se pudo agregar el producto.',
      () => controlador.agregarProducto(
        nombre: datos.nombre,
        precio: datos.precio,
        cantidad: datos.cantidad,
        emoji: datos.emoji,
        descripcion: datos.descripcion,
        galeria: datos.galeria,
        variantes: datos.variantes,
        categoriaId: datos.categoriaId,
        alLocal: true,
        venceEn: datos.vencimiento?.hasta,
      ),
    );
  }

  Future<void> _editar(
    BuildContext context,
    ProductoMarketplace producto,
  ) async {
    final datos = await mostrarDialogoProducto(context, producto: producto);
    if (datos == null || !context.mounted) return;

    await _conAviso(
      context,
      'No se pudo guardar el cambio.',
      () => controlador.editarProducto(
        productoId: producto.id,
        nombre: datos.nombre,
        precio: datos.precio,
        cantidad: datos.cantidad,
        emoji: datos.emoji,
        categoriaId: datos.categoriaId,
        descripcion: datos.descripcion,
        galeria: datos.galeria,
        variantes: datos.variantes,
        vencimiento: datos.vencimiento,
      ),
    );
  }

  /// Mostrar o relanzar una vencida o vendida no alcanza: hay que elegir
  /// otra fecha (y unidades, si se vendio). Lo demas sigue como antes.
  Future<void> _mostrarORelanzar(
    BuildContext context,
    int indice, {
    required bool relanzar,
  }) async {
    final producto = controlador.productos[indice];
    if (producto.necesitaVolverAPublicar) {
      if (await volverAPublicar(context, producto)) {
        await controlador.alCambiarPublicacion();
      }
      return;
    }
    if (relanzar) {
      await controlador.relanzarProducto(indice);
    } else {
      await controlador.cambiarVisibilidad(indice);
    }
  }

  /// Agregar y editar no tenian manejo de error: si el servidor rechazaba
  /// algo (un sabor con una palabra no permitida, sin ir mas lejos), se
  /// tocaba "Guardar" y no pasaba nada visible.
  Future<void> _conAviso(
    BuildContext context,
    String porDefecto,
    Future<Object?> Function() accion,
  ) async {
    try {
      await accion();
    } catch (fallo) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensajeDeFallo(fallo, porDefecto: porDefecto))),
      );
    }
  }

  Future<void> _confirmarBorrado(BuildContext context, int indice) async {
    final producto = controlador.productos[indice];
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Eliminar publicación'),
        content: Text(
          'Se eliminará "${producto.nombre}" para siempre. '
          'Si solo quieres dejar de mostrarla, usa "Ocultar".',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFAE7960),
            ),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmado == true) await controlador.eliminarProducto(indice);
  }

  /// Confirma en que punto del campus esta el local ahora mismo.
  ///
  /// Vive aqui y no en el encabezado del inicio porque el dato es del local,
  /// no de quien mira: es lo que se le enseña al comprador para encontrarte,
  /// y lo que el recordatorio horario pide confirmar.
  Future<void> _elegirUbicacion(BuildContext context) async {
    final elegida = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (hoja) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(hoja).height * .82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                child: Text(
                  '¿Dónde estás ahora?',
                  style: Theme.of(
                    hoja,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: ControladorMiLocal.ubicacionesCampus.length,
                  itemBuilder: (_, indice) {
                    final punto = ControladorMiLocal.ubicacionesCampus[indice];
                    return ListTile(
                      leading: const Icon(Icons.location_on_outlined),
                      title: Text(punto),
                      trailing: controlador.ubicacion == punto
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () => Navigator.of(hoja).pop(punto),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (elegida == null) return;

    try {
      await controlador.actualizarUbicacion(elegida);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ahora te encuentran en $elegida.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo guardar tu ubicación.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controlador,
    builder: (context, _) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 120),
      child: ContenidoCentrado(
        anchoMaximo: 760,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (controlador.local case final local?) ...[
              // Con Pro (hoy, los creadores) es "Mis finanzas PRO"; sin
              // Pro, la tarjeta de siempre.
              AccesoProMiLocal(
                localId: local.id,
                nombreLocal: local.nombre,
                sinPro: _AccesoFinanzas(
                  alTocar: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PantallaFinanzasLocal(localId: local.id),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              AccesosComercialesMiLocal(
                localId: local.id,
                nombreLocal: local.nombre,
              ),
              const SizedBox(height: 22),
            ],
            _Encabezado(controlador: controlador),
            const SizedBox(height: 18),
            _TarjetaUbicacion(
              ubicacion: controlador.ubicacion,
              alCambiar: () => _elegirUbicacion(context),
            ),
            const SizedBox(height: 26),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Mi inventario',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _agregar(context),
                  // En oscuro, el boton principal del tema: grafito sobre
                  // grafito desaparecia.
                  style: FilledButton.styleFrom(
                    backgroundColor: context.colorPrincipal,
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Producto'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (controlador.productos.isEmpty)
              const _InventarioVacio()
            else
              ...List.generate(
                controlador.productos.length,
                (indice) => _FilaProducto(
                  producto: controlador.productos[indice],
                  alSumar: () => controlador.cambiarCantidad(indice, 1),
                  alRestar: () => controlador.cambiarCantidad(indice, -1),
                  alEditar: () =>
                      _editar(context, controlador.productos[indice]),
                  alAlternarVisibilidad: () =>
                      _mostrarORelanzar(context, indice, relanzar: false),
                  alRelanzar: () =>
                      _mostrarORelanzar(context, indice, relanzar: true),
                  alEliminar: () => _confirmarBorrado(context, indice),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _AccesoFinanzas extends StatelessWidget {
  const _AccesoFinanzas({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Material(
    color: context.segunTema(
      ConfiguracionTema.grafito,
      ConfiguracionTema.superficieOscura,
    ),
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(17, 16, 13, 16),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: Color(0xFFE6E1D5).withValues(alpha: .12),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(
                Icons.insights_rounded,
                color: Color(0xFFBBBCA7),
              ),
            ),
            const SizedBox(width: 13),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mis finanzas',
                    style: TextStyle(
                      color: Color(0xFFE6E1D5),
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Ventas, rendimiento y visitas',
                    style: TextStyle(color: Color(0xBFE6E1D5), fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xB3E6E1D5)),
          ],
        ),
      ),
    ),
  );
}

/// Punto del campus donde está el local ahora mismo.
///
/// Se muestra en grande y sin confirmada aparece en ámbar: el recordatorio
/// horario pide justo esto, así que tiene que ser lo primero que se vea al
/// entrar desde el aviso.
class _TarjetaUbicacion extends StatelessWidget {
  const _TarjetaUbicacion({required this.ubicacion, required this.alCambiar});

  final String? ubicacion;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final puesta = ubicacion != null && ubicacion!.isNotEmpty;
    final acento = puesta ? tema.colorScheme.primary : const Color(0xFFAE7960);

    return Material(
      color: acento.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alCambiar,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Icon(
                puesta
                    ? Icons.location_on_rounded
                    : Icons.location_off_outlined,
                color: acento,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      puesta ? 'Te encuentran en' : 'Sin ubicación',
                      style: TextStyle(
                        color: tema.textTheme.bodyMedium?.color,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      puesta
                          ? ubicacion!
                          : 'Confirma dónde estás para que te encuentren',
                      style: TextStyle(
                        color: tema.colorScheme.onSurface,
                        fontSize: puesta ? 17 : 14,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: acento),
            ],
          ),
        ),
      ),
    );
  }
}

class _Encabezado extends StatelessWidget {
  const _Encabezado({required this.controlador});

  final ControladorMiLocal controlador;

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 20),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: oscuro
                ? Color(0xFFE6E1D5).withValues(alpha: .12)
                : Color(0xFF474646).withValues(alpha: .1),
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: oscuro
                  ? ConfiguracionTema.superficieOscuraAlta
                  : const Color(0xFFE6E1D5),
              borderRadius: BorderRadius.circular(18),
            ),
            child: switch (controlador.local?.logoUrl) {
              final String url => SizedBox(
                width: 64,
                height: 64,
                child: FotoRed(
                  url: url,
                  anchoVisible: anchoVisibleCubriendo(64, 64),
                  marcador: const SizedBox.shrink(),
                  alFallar: Text(
                    controlador.logo,
                    style: const TextStyle(fontSize: 30),
                  ),
                  fundido: false,
                  calidadFiltro: FilterQuality.medium,
                ),
              ),
              _ => Text(controlador.logo, style: const TextStyle(fontSize: 30)),
            },
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mi local',
                  style: TextStyle(
                    color: oscuro
                        ? Color(0xFFE6E1D5).withValues(alpha: .62)
                        : const Color(0xFF848381),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .4,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  controlador.nombre ?? 'Tu local',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                if ((controlador.descripcion ?? '').isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    controlador.descripcion!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF848381),
                      fontSize: 13,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                IndicadorVistas(
                  total: controlador.local?.vistas ?? 0,
                  compacto: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaProducto extends StatelessWidget {
  const _FilaProducto({
    required this.producto,
    required this.alSumar,
    required this.alRestar,
    required this.alEditar,
    required this.alAlternarVisibilidad,
    required this.alRelanzar,
    required this.alEliminar,
  });

  final ProductoMarketplace producto;
  final VoidCallback alSumar;
  final VoidCallback alRestar;
  final VoidCallback alEditar;
  final VoidCallback alAlternarVisibilidad;
  final VoidCallback alRelanzar;
  final VoidCallback alEliminar;

  Widget _menu(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Más opciones',
    icon: const Icon(Icons.close_rounded, size: 22),
    color: context.segunTema(
      ConfiguracionTema.crema,
      ConfiguracionTema.superficieOscura,
    ),
    elevation: 18,
    shadowColor: Color(0xFF474646).withValues(alpha: .24),
    surfaceTintColor: Colors.transparent,
    menuPadding: const EdgeInsets.all(8),
    offset: const Offset(-12, 8),
    constraints: const BoxConstraints.tightFor(width: 252),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(28),
      side: BorderSide(
        color: Theme.of(context).brightness == Brightness.dark
            ? Color(0xFFE6E1D5).withValues(alpha: .1)
            : Color(0xFF474646).withValues(alpha: .07),
      ),
    ),
    popUpAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 300),
      reverseDuration: Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    ),
    onSelected: (opcion) => switch (opcion) {
      'editar' => alEditar(),
      'visibilidad' => alAlternarVisibilidad(),
      'relanzar' => alRelanzar(),
      _ => alEliminar(),
    },
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'editar',
        height: 60,
        padding: EdgeInsets.zero,
        child: _AccionMenuInventario(
          icono: Icons.edit_rounded,
          titulo: 'Editar',
          descripcion: 'Cambia sus detalles',
        ),
      ),
      PopupMenuItem(
        value: 'visibilidad',
        height: 60,
        padding: EdgeInsets.zero,
        child: _AccionMenuInventario(
          icono: producto.disponible
              ? Icons.visibility_off_rounded
              : Icons.visibility_rounded,
          titulo: producto.disponible ? 'Ocultar' : 'Mostrar',
          descripcion: producto.disponible
              ? 'Deja de mostrarla'
              : 'Vuelve a publicarla',
        ),
      ),
      const PopupMenuItem(
        value: 'relanzar',
        height: 60,
        padding: EdgeInsets.zero,
        child: _AccionMenuInventario(
          icono: Icons.north_east_rounded,
          titulo: 'Relanzar',
          descripcion: 'Súbela al inicio',
        ),
      ),
      const PopupMenuDivider(height: 9),
      const PopupMenuItem(
        value: 'eliminar',
        height: 60,
        padding: EdgeInsets.zero,
        child: _AccionMenuInventario(
          icono: Icons.delete_outline_rounded,
          titulo: 'Eliminar',
          descripcion: 'No se puede deshacer',
          destructiva: true,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 240),
      opacity: producto.disponible ? 1 : .5,
      child: LayoutBuilder(
        builder: (context, restricciones) {
          final compacto = restricciones.maxWidth < 560;
          final ladoImagen = compacto ? 116.0 : 154.0;
          return Container(
            height: compacto ? 176 : 182,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: oscuro
                      ? Color(0xFFE6E1D5).withValues(alpha: .1)
                      : Color(0xFF474646).withValues(alpha: .09),
                ),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: _Miniatura(producto: producto, lado: ladoImagen),
                ),
                SizedBox(width: compacto ? 14 : 22),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                producto.nombre,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: oscuro
                                      ? Color(0xFFE6E1D5)
                                      : Color(0xFF474646),
                                  fontSize: compacto ? 17 : 20,
                                  height: 1.08,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            _menu(context),
                          ],
                        ),
                        if (producto.descripcion.isNotEmpty)
                          Text(
                            producto.descripcion,
                            maxLines: compacto ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF848381),
                              fontSize: 13,
                            ),
                          ),
                        if (estadoParaDueno(producto, DateTime.now())
                            case final estado?)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              estado,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: oscuro
                                    ? const Color(0xFFE6E1D5)
                                    : const Color(0xFF474646),
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                letterSpacing: .8,
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: IndicadorVistas(
                            total: producto.vistas,
                            compacto: true,
                          ),
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Bs ${producto.precio.toStringAsFixed(2)}',
                                style: TextStyle(
                                  color: oscuro
                                      ? Color(0xFFE6E1D5)
                                      : Color(0xFF474646),
                                  fontSize: compacto ? 18 : 21,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            _BotonCantidad(
                              icono: Icons.remove_rounded,
                              alPresionar: alRestar,
                            ),
                            SizedBox(
                              width: 38,
                              child: Text(
                                '${producto.stock}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            _BotonCantidad(
                              icono: Icons.add_rounded,
                              alPresionar: alSumar,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BotonCantidad extends StatelessWidget {
  const _BotonCantidad({required this.icono, required this.alPresionar});

  final IconData icono;
  final VoidCallback alPresionar;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 44,
    height: 44,
    child: OutlinedButton(
      onPressed: alPresionar,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.zero,
        foregroundColor: Theme.of(context).brightness == Brightness.dark
            ? Color(0xFFE6E1D5)
            : Color(0xFF474646),
        side: BorderSide(
          color: Theme.of(context).brightness == Brightness.dark
              ? Color(0xFFE6E1D5).withValues(alpha: .35)
              : Color(0xFF474646).withValues(alpha: .28),
        ),
        shape: const RoundedRectangleBorder(),
      ),
      child: Icon(icono, size: 22),
    ),
  );
}

class _AccionMenuInventario extends StatefulWidget {
  const _AccionMenuInventario({
    required this.icono,
    required this.titulo,
    required this.descripcion,
    this.destructiva = false,
  });

  final IconData icono;
  final String titulo;
  final String descripcion;
  final bool destructiva;

  @override
  State<_AccionMenuInventario> createState() => _AccionMenuInventarioState();
}

class _AccionMenuInventarioState extends State<_AccionMenuInventario> {
  bool _encima = false;

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final acento = widget.destructiva
        ? const Color(0xFFAE7960)
        : const Color(0xFF474646);

    return MouseRegion(
      onEnter: (_) => setState(() => _encima = true),
      onExit: (_) => setState(() => _encima = false),
      child: AnimatedScale(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        scale: _encima ? 1.015 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 190),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          transform: Matrix4.translationValues(_encima ? 3 : 0, 0, 0),
          decoration: BoxDecoration(
            color: _encima
                ? acento.withValues(alpha: oscuro ? .2 : .11)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 190),
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: acento.withValues(alpha: _encima ? .2 : .12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(widget.icono, size: 20, color: acento),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.titulo,
                      style: TextStyle(
                        color: widget.destructiva
                            ? acento
                            : oscuro
                            ? Color(0xFFE6E1D5)
                            : const Color(0xFF474646),
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      widget.descripcion,
                      style: TextStyle(
                        color: oscuro
                            ? Color(0xFFE6E1D5).withValues(alpha: .6)
                            : const Color(0xFF848381),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 160),
                opacity: _encima ? 1 : 0,
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: acento,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.producto, required this.lado});

  final ProductoMarketplace producto;
  final double lado;

  @override
  Widget build(BuildContext context) => Container(
    width: lado,
    height: lado,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Theme.of(context).brightness == Brightness.dark
          ? ConfiguracionTema.superficieOscuraAlta
          : const Color(0xFFE6E1D5),
    ),
    child: switch (producto.imagenUrl) {
      final String url => SizedBox(
        width: lado,
        height: lado,
        child: FotoRed(
          url: url,
          anchoVisible: anchoVisibleCubriendo(lado, lado),
          marcador: const SizedBox.shrink(),
          alFallar: Center(
            child: Text(producto.emoji, style: TextStyle(fontSize: lado * .34)),
          ),
          fundido: false,
          calidadFiltro: FilterQuality.medium,
        ),
      ),
      _ => Center(
        child: Text(producto.emoji, style: TextStyle(fontSize: lado * .34)),
      ),
    },
  );
}

class _InventarioVacio extends StatelessWidget {
  const _InventarioVacio();

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 54),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(26),
    ),
    child: const Column(
      children: [
        Icon(Icons.inventory_2_outlined, size: 44, color: Color(0xFF969A82)),
        SizedBox(height: 12),
        Text('Todavía no agregaste productos.'),
      ],
    ),
  );
}
