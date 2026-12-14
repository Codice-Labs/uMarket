import 'dart:async';
import '../../herramientas_comerciales/partners/diseno/insignia_partners.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../elementos_compartidos/imagenes/ancho_para_cubrir.dart';
import '../../../elementos_compartidos/insignias/insignia_egresado.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../configuracion_aplicacion/configuracion_rutas.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/titulo_seccion.dart';
import '../../../elementos_compartidos/imagenes/foto_producto.dart';
import '../../../elementos_compartidos/imagenes/foto_red.dart';
import '../../mi_local/diseno/dialogo_producto.dart';
import '../../mi_local/datos/repositorio_mi_local.dart';
import '../../inicio_marketplace/datos/repositorio_inicio_marketplace.dart';
import '../../carrito_compras/logica/controlador_carrito_compras.dart';
import '../../favoritos/logica/controlador_favoritos.dart';
import '../../mi_local/diseno/dialogo_ajustar_stock.dart';
import '../../mi_local/diseno/dialogo_volver_a_publicar.dart';
import '../../publicar_producto/logica/vigencia_publicacion.dart';
import '../diseno/hoja_reportar_publicacion.dart';
import '../../inicio_marketplace/modelos/local_universitario.dart';
import '../../inicio_marketplace/modelos/producto_marketplace.dart';
import '../../inicio_marketplace/modelos/variante_producto.dart';
import '../../perfil_vendedor/pantalla/pantalla_perfil_publico_vendedor.dart';
import '../../visualizaciones/indicador_vistas.dart';
import '../../visualizaciones/servicio_visualizaciones.dart';
import '../../../elementos_compartidos/estados_aplicacion/mensaje_fallo.dart';

/// Detalle del producto con su galeria de fotos.
///
/// Antes las tarjetas agregaban al carrito con un toque, sin dar oportunidad
/// de ver el producto. En un marketplace la decision se toma mirando fotos.
class PantallaDetalleProducto extends StatefulWidget {
  const PantallaDetalleProducto({
    required this.producto,
    required this.local,
    this.vendedorNavegable = true,
    this.prefijoHero,
    super.key,
  });

  final ProductoMarketplace producto;
  final LocalUniversitario local;

  /// Si la fila del vendedor lleva a algun sitio.
  ///
  /// Se apaga cuando se llega desde el propio local o desde el perfil de
  /// quien vende: en los dos casos apilaria la pantalla de la que se acaba
  /// de venir, y encadenando eso se puede ir perfil -> publicacion ->
  /// vendedor -> perfil sin fin. El enlace solo existe cuando lleva a algo
  /// que todavia no se esta viendo.
  final bool vendedorNavegable;

  /// Con que etiqueta llega volando la foto desde la tarjeta que se toco.
  /// Ver `etiquetaFotoProducto`. Sin el, se usa el id del producto.
  final String? prefijoHero;

  @override
  State<PantallaDetalleProducto> createState() =>
      _PantallaDetalleProductoState();
}

class _PantallaDetalleProductoState extends State<PantallaDetalleProducto>
    with SingleTickerProviderStateMixin {
  static const _repositorio = RepositorioMiLocal();
  final _paginas = PageController();
  final _desplazamiento = ScrollController();
  late final AnimationController _controlModoImagen;
  late final Animation<double> _animacionModoImagen;
  int _pagina = 0;
  bool _imagenExpandida = false;
  late int _vistas = widget.producto.vistas;

  /// El sabor elegido. Con una sola variante se elige sola: preguntar por
  /// algo que no tiene alternativa es un paso de mas.
  late VarianteProducto? _variante = widget.producto.variantes.length == 1
      ? widget.producto.variantes.single
      : null;

  /// Copia viva: editar desde aqui debe verse sin salir y volver a entrar.
  late ProductoMarketplace _producto = widget.producto;

  /// Solo quien vende puede gestionar lo suyo. La comprobacion de verdad la
  /// hace la RLS del servidor; esto solo decide si se enseña el menu.
  bool get _esMio =>
      widget.local.duenoId.isNotEmpty &&
      widget.local.duenoId == Supabase.instance.client.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _controlModoImagen = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
      reverseDuration: const Duration(milliseconds: 460),
    );
    _animacionModoImagen = CurvedAnimation(
      parent: _controlModoImagen,
      curve: const Cubic(0.16, 1, 0.3, 1),
      reverseCurve: const Cubic(0.7, 0, 0.84, 0),
    );
    unawaited(
      ServicioVisualizaciones.registrarProducto(_producto.id).then((total) {
        if (mounted && total > 0) setState(() => _vistas = total);
      }),
    );
  }

  @override
  void dispose() {
    _paginas.dispose();
    _desplazamiento.dispose();
    _controlModoImagen.dispose();
    super.dispose();
  }

  Future<void> _cambiarModoImagen({bool? expandir}) async {
    if (_producto.galeriaUrls.isEmpty) return;

    final debeExpandirse = expandir ?? !_imagenExpandida;
    if (debeExpandirse == _imagenExpandida && !_controlModoImagen.isAnimating) {
      return;
    }

    HapticFeedback.selectionClick();
    setState(() => _imagenExpandida = debeExpandirse);

    if (debeExpandirse && _desplazamiento.hasClients) {
      unawaited(
        _desplazamiento.animateTo(
          0,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        ),
      );
    }

    final sinAnimaciones =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    await _controlModoImagen.animateTo(
      debeExpandirse ? 1 : 0,
      duration: sinAnimaciones
          ? Duration.zero
          : debeExpandirse
          ? _controlModoImagen.duration
          : _controlModoImagen.reverseDuration,
    );
  }

  bool get _favorito => ControladorFavoritos.instancia.contiene(_producto);

  Future<void> _agregar() async {
    final carrito = ControladorCarritoCompras.instancia;

    if (_esMio) {
      _avisar('No puedes agregar al carrito un producto que publicaste.');
      return;
    }

    if (!_producto.hayExistencias) {
      _avisar('${_producto.nombre} está agotado.');
      return;
    }

    // Sin sabor elegido el vendedor recibe "una empanada" y no sabe cual
    // preparar. El servidor tambien lo rechaza; esto lo dice antes y mejor.
    if (_producto.exigeVariante && _variante == null) {
      _avisar('Elige una opción antes de agregarlo.');
      return;
    }

    if (carrito.esDeOtroLocal(_producto)) {
      final reemplazar = await showDialog<bool>(
        context: context,
        builder: (contexto) => AlertDialog(
          title: const Text('Vaciar el carrito'),
          content: Text(
            'Tu carrito tiene productos de ${carrito.local?.nombre ?? 'otro local'}. '
            'Solo puedes pedir de un local a la vez.',
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(contexto).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(contexto).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: ConfiguracionTema.azulNoche,
              ),
              child: const Text('Vaciar y agregar'),
            ),
          ],
        ),
      );
      if (reemplazar != true) return;
    }

    carrito.agregar(_producto, widget.local, variante: _variante);
  }

  void _abrirCarrito() =>
      Navigator.of(context).pushNamed(ConfiguracionRutas.carrito);

  Future<void> _editar() async {
    final datos = await mostrarDialogoProducto(
      context,
      producto: _producto,
      esPersonal: widget.local.esPersonal,
    );
    if (datos == null) return;

    try {
      await _repositorio.editarProducto(
        productoId: _producto.id,
        nombre: datos.nombre,
        precio: datos.precio,
        stock: datos.cantidad,
        emoji: datos.emoji,
        categoriaId: datos.categoriaId,
        descripcion: datos.descripcion,
        galeria: datos.galeria,
        variantes: datos.variantes,
        vencimiento: datos.vencimiento,
      );
      final actualizado = await const RepositorioInicioMarketplace()
          .obtenerPublicacion(_producto.id);
      if (!mounted) return;
      if (actualizado != null) setState(() => _producto = actualizado);
      _avisar('Publicación actualizada.');
    } catch (fallo) {
      if (mounted) {
        _avisar(
          mensajeDeFallo(fallo, porDefecto: 'No se pudo guardar el cambio.'),
        );
      }
    }
  }

  /// Corrige las unidades tras una venta hecha en persona, sin abrir el
  /// diálogo completo de edición.
  Future<void> _ajustarStock() async {
    final cambiado = await mostrarDialogoAjustarStock(context, _producto);
    if (!cambiado || !mounted) return;

    final actualizado = await const RepositorioInicioMarketplace()
        .obtenerPublicacion(_producto.id);
    if (!mounted) return;
    if (actualizado != null) setState(() => _producto = actualizado);
    _avisar('Unidades actualizadas.');
  }

  /// Una vencida o vendida vuelve eligiendo fecha (y unidades). Es lo que
  /// abre el aviso de "Tu publicacion vencio".
  Future<void> _volverAPublicar() async {
    if (!await volverAPublicar(context, _producto)) return;
    final actualizado = await const RepositorioInicioMarketplace()
        .obtenerPublicacion(_producto.id);
    if (mounted && actualizado != null) {
      setState(() => _producto = actualizado);
    }
  }

  Future<void> _marcarVendida() async {
    if (!await marcarComoVendida(context, _producto)) return;
    final actualizado = await const RepositorioInicioMarketplace()
        .obtenerPublicacion(_producto.id);
    if (!mounted) return;
    if (actualizado != null) setState(() => _producto = actualizado);
    _avisar('Ya no se ve en el catálogo.');
  }

  Future<void> _alternarVisibilidad() async {
    if (_producto.necesitaVolverAPublicar) return _volverAPublicar();
    final visible = !_producto.disponible;
    try {
      await _repositorio.cambiarVisibilidad(_producto.id, visible: visible);
      if (!mounted) return;
      setState(() => _producto = _producto.copiarCon(disponible: visible));
      _avisar(visible ? 'Vuelve a estar visible.' : 'Ya no se muestra.');
    } catch (_) {
      if (mounted) _avisar('No se pudo cambiar la visibilidad.');
    }
  }

  Future<void> _relanzar() async {
    if (_producto.necesitaVolverAPublicar) return _volverAPublicar();
    try {
      await _repositorio.relanzarProducto(_producto.id);
      if (mounted) _avisar('Vuelve al inicio del catálogo.');
    } catch (_) {
      if (mounted) _avisar('No se pudo relanzar.');
    }
  }

  Future<void> _eliminar() async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Eliminar publicación'),
        content: Text(
          'Se eliminará "${_producto.nombre}" para siempre. '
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
    if (confirmado != true) return;

    try {
      await _repositorio.eliminarProducto(_producto.id);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) _avisar('No se pudo eliminar.');
    }
  }

  /// Se puede encargar: se ve, no vencio y hay unidades. Una oculta o
  /// vencida se podia agregar al carrito y el servidor la rechazaba recien
  /// al pedir.
  bool get _sePuedePedir =>
      _producto.disponible && !_producto.vencida && _producto.hayExistencias;

  /// La linea bajo el precio: hasta cuando se ve, o por que ya no.
  ({IconData icono, String texto, Color color})? _lineaVigencia() {
    final ahora = DateTime.now();
    const apagado = Color(0xFFAE7960);
    if (_esMio && _producto.vendida) {
      return (
        icono: Icons.sell_outlined,
        texto: 'Vendida: ya no se ve en el catálogo.',
        color: apagado,
      );
    }
    if (_producto.vencidaA(ahora)) {
      return (
        icono: Icons.schedule_rounded,
        texto: _esMio
            ? 'Venció: ya no se ve en el catálogo.'
            : 'Esta publicación venció.',
        color: apagado,
      );
    }
    final vence = _producto.venceEn;
    if (_producto.disponible && vence != null) {
      return (
        icono: Icons.schedule_rounded,
        texto: 'Disponible hasta ${textoHasta(vence, ahora)}',
        color: const Color(0xFF848381),
      );
    }
    return null;
  }

  void _avisar(String mensaje) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(mensaje), behavior: SnackBarBehavior.floating),
      );
  }

  /// La ficha es blanca en los dos temas (ver los titulos de abajo): con el
  /// modo oscuro activo, adentro manda el tema claro para que la letra crema
  /// del oscuro no se cuele sobre el blanco.
  @override
  Widget build(BuildContext context) => Theme(
    data: ConfiguracionTema.temaClaro,
    child: Builder(builder: _construir),
  );

  Widget _construir(BuildContext context) {
    final fotos = _producto.galeriaUrls;

    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.white,
      bottomNavigationBar: AnimatedBuilder(
        animation: Listenable.merge([
          ControladorCarritoCompras.instancia,
          _animacionModoImagen,
        ]),
        builder: (context, _) {
          if (_esMio) return const SizedBox.shrink();
          final carrito = ControladorCarritoCompras.instancia;
          final indice = carrito.elementos.indexWhere(
            (elemento) => elemento.producto.id == _producto.id,
          );
          if (indice < 0) return const SizedBox.shrink();
          final cantidad = carrito.elementos[indice].cantidad;

          return Transform.translate(
            offset: Offset(0, 90 * _animacionModoImagen.value),
            child: Opacity(
              opacity: 1 - _animacionModoImagen.value,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 580),
                      child: Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 56,
                              child: FilledButton(
                                onPressed: _abrirCarrito,
                                style: FilledButton.styleFrom(
                                  backgroundColor: ConfiguracionTema.azulNoche,
                                  shape: const StadiumBorder(),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Text(
                                        'Ver carrito',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        'Bs ${carrito.total.toStringAsFixed(2)}',
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            width: 126,
                            height: 56,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: const Color(0xFFE1E1E1),
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x18474646),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: IconButton(
                                    tooltip: cantidad == 1
                                        ? 'Eliminar del carrito'
                                        : 'Disminuir cantidad',
                                    onPressed: () => cantidad == 1
                                        ? carrito.eliminar(indice)
                                        : carrito.disminuir(indice),
                                    icon: const Icon(
                                      Icons.remove_rounded,
                                      color: Color(0xFF474646),
                                    ),
                                  ),
                                ),
                                Text(
                                  '$cantidad',
                                  style: const TextStyle(
                                    color: Color(0xFF474646),
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Expanded(
                                  child: IconButton(
                                    tooltip: 'Aumentar cantidad',
                                    onPressed: _producto.hayExistencias
                                        ? () => carrito.aumentar(indice)
                                        : null,
                                    icon: const Icon(
                                      Icons.add_rounded,
                                      color: Color(0xFF474646),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      body: LayoutBuilder(
        builder: (context, limites) => AnimatedBuilder(
          animation: _animacionModoImagen,
          builder: (context, _) {
            final progreso = _animacionModoImagen.value;
            // La foto se ve con la proporcion con la que se guardo, no con un
            // alto suelto. Con 330 fijos el recorte dependia del ancho de la
            // pantalla: en un telefono salia casi cuadrada y en una tableta
            // muy apaisada, y ninguna de las dos coincidia con la tarjeta del
            // inicio desde la que se venia. `maxWidth` se limita a 620 porque
            // es el tope que pone el `ConstrainedBox` de mas abajo.
            final anchoContenido = limites.maxWidth.clamp(0.0, 620.0);
            final altoBase = anchoContenido / proporcionFotoProducto;
            final altoGaleria =
                altoBase + ((limites.maxHeight + 30) - altoBase) * progreso;

            return SingleChildScrollView(
              controller: _desplazamiento,
              physics: _imagenExpandida
                  ? const NeverScrollableScrollPhysics()
                  : const ClampingScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Stack(
                        children: [
                          _Galeria(
                            fotos: fotos,
                            emoji: _producto.emoji,
                            prefijoHero: widget.prefijoHero ?? _producto.id,
                            controlador: _paginas,
                            pagina: _pagina,
                            alCambiarPagina: (i) => setState(() => _pagina = i),
                            alto: altoGaleria,
                            progresoExpansion: progreso,
                            alPresionar: () =>
                                _cambiarModoImagen(expandir: true),
                          ),
                          Positioned(
                            top: MediaQuery.paddingOf(context).top + 12,
                            left: 18,
                            child: _BotonCircular(
                              icono: Icons.arrow_back_rounded,
                              etiqueta: 'Volver',
                              alPresionar: () => Navigator.maybePop(context),
                            ),
                          ),
                          if (fotos.isNotEmpty)
                            Positioned(
                              top: MediaQuery.paddingOf(context).top + 68,
                              right: 18,
                              child: Semantics(
                                button: true,
                                label: 'Ampliar imagen del producto',
                                child: _BotonCircular(
                                  icono: _imagenExpandida
                                      ? Icons.close_fullscreen_rounded
                                      : Icons.fullscreen_rounded,
                                  etiqueta: _imagenExpandida
                                      ? 'Volver a la información del producto'
                                      : 'Ver imagen completa',
                                  alPresionar: _cambiarModoImagen,
                                ),
                              ),
                            ),
                          Positioned(
                            top: MediaQuery.paddingOf(context).top + 12,
                            right: 18,
                            child: Row(
                              children: [
                                if (!_esMio) ...[
                                  _BotonCircular(
                                    icono: Icons.flag_outlined,
                                    etiqueta: 'Reportar publicación',
                                    alPresionar: () => mostrarHojaReportar(
                                      context,
                                      productoId: _producto.id,
                                      nombreProducto: _producto.nombre,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                if (_esMio) ...[
                                  _MenuGestionProducto(
                                    disponible: _producto.disponible,
                                    retirada: _producto.necesitaVolverAPublicar,
                                    puedeMarcarVendida:
                                        widget.local.esPersonal &&
                                        _producto.disponible &&
                                        !_producto.esServicio,
                                    alSeleccionar: (opcion) => switch (opcion) {
                                      'editar' => _editar(),
                                      'stock' => _ajustarStock(),
                                      'ocultar' => _alternarVisibilidad(),
                                      'relanzar' => _relanzar(),
                                      'vendida' => _marcarVendida(),
                                      _ => _eliminar(),
                                    },
                                  ),
                                  const SizedBox(width: 10),
                                ],
                                AnimatedBuilder(
                                  animation: ControladorFavoritos.instancia,
                                  builder: (_, _) => _BotonCircular(
                                    icono: _favorito
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    colorIcono: _favorito
                                        ? const Color(0xFFAE7960)
                                        : const Color(0xFF474646),
                                    etiqueta: 'Guardar en favoritos',
                                    alPresionar: () => ControladorFavoritos
                                        .instancia
                                        .alternar(_producto),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Transform.translate(
                        offset: Offset(0, -22 + (18 * progreso)),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(24, 14, 24, 110),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(32),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  InsigniaPartners(
                                    localId: widget.local.id,
                                    compacta: false,
                                  ),
                                  const Spacer(),
                                  IndicadorVistas(total: _vistas),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _producto.nombre,
                                style: const TextStyle(
                                  color: Color(0xFF474646),
                                  fontSize: 30,
                                  fontWeight: FontWeight.w900,
                                  height: 1.05,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  // Sigue al sabor elegido. Sin elegir, y si
                                  // los sabores no valen todos lo mismo, se
                                  // anuncia el mas barato con un "desde":
                                  // poner un precio exacto que luego cambia al
                                  // elegir se siente como una trampa.
                                  Text(
                                    switch (_variante) {
                                      final elegida? =>
                                        'Bs ${elegida.precioSobre(_producto.precio).toStringAsFixed(2)}',
                                      _ when _producto.preciosVarian =>
                                        'desde Bs ${_producto.precioMinimo.toStringAsFixed(2)}',
                                      _ =>
                                        'Bs ${_producto.precio.toStringAsFixed(2)}',
                                    },
                                    style: const TextStyle(
                                      color: Color(0xFF474646),
                                      fontSize: 25,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    _producto.esServicio
                                        ? 'Servicio'
                                        : _producto.stock > 0
                                        ? '${_producto.stock} disponibles'
                                        : 'Agotado',
                                    style: TextStyle(
                                      color: _producto.hayExistencias
                                          ? const Color(0xFF474646)
                                          : const Color(0xFFAE7960),
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              if (_lineaVigencia() case final linea?) ...[
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Icon(
                                      linea.icono,
                                      size: 16,
                                      color: linea.color,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        linea.texto,
                                        style: TextStyle(
                                          color: linea.color,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              if (_producto.exigeVariante) ...[
                                const SizedBox(height: 20),
                                _SelectorVariante(
                                  variantes: _producto.variantes,
                                  elegida: _variante,
                                  alElegir: (variante) =>
                                      setState(() => _variante = variante),
                                ),
                              ],
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                height: 54,
                                child: FilledButton(
                                  onPressed: _esMio
                                      ? (_producto.necesitaVolverAPublicar
                                            ? _volverAPublicar
                                            : null)
                                      : _sePuedePedir
                                      ? _agregar
                                      : null,
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        ConfiguracionTema.azulNoche,
                                    disabledBackgroundColor: const Color(
                                      0xFFBBBCA7,
                                    ),
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Text(
                                    _esMio
                                        ? (_producto.necesitaVolverAPublicar
                                              ? 'Volver a publicar'
                                              : 'Este producto es tuyo')
                                        : !_producto.disponible ||
                                              _producto.vencida
                                        ? 'Ya no está disponible'
                                        : _producto.hayExistencias
                                        ? 'Agregar al carrito'
                                        : 'Agotado',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const Divider(
                                height: 38,
                                color: Color(0xFFE9E9E9),
                              ),
                              // La ficha es blanca en los dos temas, asi que
                              // el titulo no puede aclararse con el oscuro.
                              const TituloSeccion(
                                'Acerca de este producto',
                                color: ConfiguracionTema.grafito,
                              ),
                              const SizedBox(height: 10),
                              _DescripcionProducto(
                                texto: _producto.descripcion.isEmpty
                                    ? 'El vendedor no añadió una descripción para este producto.'
                                    : _producto.descripcion,
                              ),
                              const SizedBox(height: 26),
                              const TituloSeccion(
                                'Publicado por',
                                color: ConfiguracionTema.grafito,
                              ),
                              const SizedBox(height: 8),
                              _Vendedor(
                                local: widget.local,
                                producto: _producto,
                                navegable: widget.vendedorNavegable,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Elegir el sabor, el tamano o la version antes de pedir.
///
/// Es un desplegable y no una fila de botones porque un vendedor puede tener
/// diez sabores: en botones se comen media pantalla y empujan el boton de
/// pedir fuera de la vista.
class _SelectorVariante extends StatelessWidget {
  const _SelectorVariante({
    required this.variantes,
    required this.elegida,
    required this.alElegir,
  });

  final List<VarianteProducto> variantes;
  final VarianteProducto? elegida;
  final ValueChanged<VarianteProducto> alElegir;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Elige una opción',
        style: TextStyle(
          color: Color(0xFF474646),
          fontSize: 16,
          fontWeight: FontWeight.w900,
        ),
      ),
      const SizedBox(height: 8),
      DropdownButtonFormField<VarianteProducto>(
        initialValue: elegida,
        isExpanded: true,
        hint: const Text(
          'Sin elegir',
          style: TextStyle(color: ConfiguracionTema.grisCalido),
        ),
        // Colores fijos, como el resto de la ficha: esta es una superficie
        // blanca en los dos temas, y los del tema oscuro quedarian sueltos
        // dentro de ella.
        dropdownColor: Colors.white,
        decoration: const InputDecoration(
          fillColor: ConfiguracionTema.cremaSuperficie,
          contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
        items: [
          for (final variante in variantes)
            DropdownMenuItem(
              value: variante,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      variante.nombre,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ConfiguracionTema.grafito,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  // Solo se nombra el precio del sabor que lo cambia: repetir
                  // el mismo numero en los doce no informa de nada.
                  if (variante.precio case final double suyo)
                    Text(
                      'Bs ${suyo.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: ConfiguracionTema.terracota,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                ],
              ),
            ),
        ],
        onChanged: (variante) {
          if (variante != null) alElegir(variante);
        },
      ),
    ],
  );
}

class _DescripcionProducto extends StatefulWidget {
  const _DescripcionProducto({required this.texto});

  final String texto;

  @override
  State<_DescripcionProducto> createState() => _DescripcionProductoState();
}

class _DescripcionProductoState extends State<_DescripcionProducto> {
  bool _expandida = false;

  static const _estilo = TextStyle(
    color: Color(0xFF848381),
    fontSize: 15,
    height: 1.5,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final medidor = TextPainter(
        text: TextSpan(text: widget.texto, style: _estilo),
        textDirection: Directionality.of(context),
        maxLines: 9,
      )..layout(maxWidth: constraints.maxWidth);
      final superaNueveLineas = medidor.didExceedMaxLines;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.texto,
            maxLines: _expandida ? null : 9,
            overflow: _expandida ? TextOverflow.visible : TextOverflow.ellipsis,
            style: _estilo,
          ),
          if (superaNueveLineas || _expandida)
            GestureDetector(
              onTap: () => setState(() => _expandida = !_expandida),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _expandida ? 'Ver menos' : '… más',
                  style: const TextStyle(
                    color: Color(0xFF474646),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _BotonCircular extends StatelessWidget {
  const _BotonCircular({
    required this.icono,
    required this.etiqueta,
    required this.alPresionar,
    this.colorIcono = const Color(0xFF474646),
  });

  final IconData icono;
  final String etiqueta;
  final VoidCallback alPresionar;
  final Color colorIcono;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: const CircleBorder(),
    elevation: 1,
    child: IconButton(
      tooltip: etiqueta,
      onPressed: alPresionar,
      icon: Icon(icono, color: colorIcono),
    ),
  );
}

class _MenuGestionProducto extends StatelessWidget {
  const _MenuGestionProducto({
    required this.disponible,
    required this.retirada,
    required this.puedeMarcarVendida,
    required this.alSeleccionar,
  });

  final bool disponible;

  /// Vencida o vendida: no se "muestra", se vuelve a publicar.
  final bool retirada;
  final bool puedeMarcarVendida;
  final ValueChanged<String> alSeleccionar;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: const CircleBorder(),
    elevation: 1,
    child: PopupMenuButton<String>(
      tooltip: 'Gestionar publicación',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: alSeleccionar,
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'editar',
          child: ListTile(
            leading: Icon(Icons.edit_outlined),
            title: Text('Editar'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        const PopupMenuItem(
          value: 'stock',
          child: ListTile(
            leading: Icon(Icons.tag_outlined),
            title: Text('Ajustar unidades'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        if (puedeMarcarVendida)
          const PopupMenuItem(
            value: 'vendida',
            child: ListTile(
              leading: Icon(Icons.sell_outlined),
              title: Text('Ya lo vendí'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (!retirada)
          PopupMenuItem(
            value: 'ocultar',
            child: ListTile(
              leading: Icon(
                disponible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
              title: Text(disponible ? 'Ocultar' : 'Mostrar'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        PopupMenuItem(
          value: 'relanzar',
          child: ListTile(
            leading: const Icon(Icons.arrow_upward_rounded),
            title: Text(retirada ? 'Volver a publicar' : 'Relanzar'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        const PopupMenuItem(
          value: 'eliminar',
          child: ListTile(
            leading: Icon(
              Icons.delete_outline_rounded,
              color: Color(0xFFAE7960),
            ),
            title: Text('Eliminar', style: TextStyle(color: Color(0xFFAE7960))),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    ),
  );
}

class _Galeria extends StatefulWidget {
  const _Galeria({
    required this.fotos,
    required this.emoji,
    required this.prefijoHero,
    required this.controlador,
    required this.pagina,
    required this.alCambiarPagina,
    required this.alto,
    required this.progresoExpansion,
    required this.alPresionar,
  });

  final List<String> fotos;
  final String emoji;
  final String prefijoHero;
  final PageController controlador;
  final int pagina;
  final ValueChanged<int> alCambiarPagina;
  final double alto;
  final double progresoExpansion;
  final VoidCallback alPresionar;

  @override
  State<_Galeria> createState() => _GaleriaState();
}

class _GaleriaState extends State<_Galeria> {
  late final PageController _paginasAmpliadas = PageController(
    initialPage: widget.pagina,
  );

  @override
  void didUpdateWidget(covariant _Galeria oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pagina != oldWidget.pagina &&
        _paginasAmpliadas.hasClients &&
        (_paginasAmpliadas.page?.round() ?? widget.pagina) != widget.pagina) {
      _paginasAmpliadas.jumpToPage(widget.pagina);
    }
  }

  @override
  void dispose() {
    _paginasAmpliadas.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.fotos.isEmpty) {
      return Container(
        height: widget.alto,
        color: Colors.white,
        alignment: Alignment.center,
        child: Text(widget.emoji, style: const TextStyle(fontSize: 110)),
      );
    }

    Widget imagen(String url, BoxFit ajuste) => Image.network(
      url,
      fit: ajuste,
      // Mientras baja la foto grande se ve la de la tarjeta, que ya esta en
      // memoria si se llego desde el inicio. Antes quedaba un hueco blanco
      // justo donde termina de aterrizar la foto que viene volando.
      frameBuilder: (_, hijo, cuadro, sincronica) =>
          cuadro != null || sincronica
          ? hijo
          : FotoRed(
              url: url,
              ajuste: ajuste,
              anchoVisible: anchoFotoTarjeta,
              marcador: const SizedBox.shrink(),
            ),
      errorBuilder: (_, _, _) => ColoredBox(
        color: Colors.white,
        child: Center(
          child: Text(widget.emoji, style: const TextStyle(fontSize: 90)),
        ),
      ),
    );

    final progresoVisor = ((widget.progresoExpansion - .94) / .06).clamp(
      0.0,
      1.0,
    );
    final estaAmpliada = widget.progresoExpansion >= .995;

    return Semantics(
      button: !estaAmpliada,
      label: estaAmpliada
          ? 'Imagen ampliada. Pellizca para acercar y arrastra para explorar.'
          : 'Mostrar imagen completa',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.progresoExpansion < .1 ? widget.alPresionar : null,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Container(
              height: widget.alto,
              color: Color.lerp(
                Colors.white,
                Colors.black,
                widget.progresoExpansion,
              ),
              child: PageView.builder(
                controller: widget.controlador,
                onPageChanged: widget.alCambiarPagina,
                itemCount: widget.fotos.length,
                itemBuilder: (_, i) => Hero(
                  tag: etiquetaFotoProducto(widget.prefijoHero, i),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Opacity(
                        opacity: 1 - widget.progresoExpansion,
                        child: imagen(widget.fotos[i], BoxFit.cover),
                      ),
                      Opacity(
                        opacity: widget.progresoExpansion,
                        child: imagen(widget.fotos[i], BoxFit.contain),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !estaAmpliada,
                child: Opacity(
                  opacity: progresoVisor,
                  child: PhotoViewGallery.builder(
                    itemCount: widget.fotos.length,
                    pageController: _paginasAmpliadas,
                    backgroundDecoration: const BoxDecoration(
                      color: Colors.black,
                    ),
                    scrollPhysics: const ClampingScrollPhysics(),
                    onPageChanged: (indice) {
                      if (widget.controlador.hasClients) {
                        widget.controlador.jumpToPage(indice);
                      }
                      widget.alCambiarPagina(indice);
                    },
                    loadingBuilder: (_, progreso) => Center(
                      child: SizedBox.square(
                        dimension: 30,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                          value: progreso?.expectedTotalBytes == null
                              ? null
                              : progreso!.cumulativeBytesLoaded /
                                    progreso.expectedTotalBytes!,
                        ),
                      ),
                    ),
                    builder: (_, indice) => PhotoViewGalleryPageOptions(
                      key: ValueKey(widget.fotos[indice]),
                      imageProvider: NetworkImage(widget.fotos[indice]),
                      semanticLabel:
                          'Imagen del producto, ${indice + 1} de ${widget.fotos.length}',
                      minScale: PhotoViewComputedScale.contained,
                      initialScale: PhotoViewComputedScale.contained,
                      maxScale: PhotoViewComputedScale.covered * 4,
                      basePosition: Alignment.center,
                      errorBuilder: (_, _, _) => ColoredBox(
                        color: Colors.black,
                        child: Center(
                          child: Text(
                            widget.emoji,
                            style: const TextStyle(fontSize: 90),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.fotos.length > 1)
              Padding(
                padding: EdgeInsets.only(
                  bottom:
                      12 +
                      (MediaQuery.paddingOf(context).bottom *
                          widget.progresoExpansion),
                ),
                child: IgnorePointer(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < widget.fotos.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == widget.pagina ? 20 : 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: Color.lerp(
                              i == widget.pagina
                                  ? Colors.white
                                  : Colors.white54,
                              i == widget.pagina
                                  ? Colors.white
                                  : Colors.white54,
                              widget.progresoExpansion,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Vendedor extends StatelessWidget {
  const _Vendedor({
    required this.local,
    required this.producto,
    this.navegable = true,
  });

  final LocalUniversitario local;
  final ProductoMarketplace producto;

  /// Cuando es falso se pinta igual pero sin responder al toque.
  final bool navegable;

  /// El bloque siempre representa a la persona; la marca queda como contexto.
  String get _subtitulo =>
      local.esPersonal ? 'Vende por su cuenta' : local.nombreVisible;

  @override
  Widget build(BuildContext context) {
    final colorContenido = Theme.of(context).brightness == Brightness.dark
        ? Color(0xFFE6E1D5)
        : Color(0xFF474646);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: !navegable
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PantallaPerfilPublicoVendedor(
                  local: local,
                  publicacionInicial: producto,
                ),
              ),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: .12),
                shape: BoxShape.circle,
              ),
              child: switch (local.vendedorAvatarUrl) {
                final String url => FotoRed(
                  url: url,
                  anchoVisible: anchoVisibleCubriendo(44, 44),
                  marcador: const SizedBox.shrink(),
                  alFallar: Center(
                    child: Text(
                      local.emoji,
                      style: const TextStyle(fontSize: 20),
                    ),
                  ),
                  fundido: false,
                  calidadFiltro: FilterQuality.medium,
                ),
                _ => Center(
                  child: Text(
                    local.emoji,
                    style: const TextStyle(fontSize: 20),
                  ),
                ),
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NombreConInsignia(
                    local.vendedorNombre,
                    egresado: local.vendedorEgresado,
                    usuarioId: local.duenoId,
                    estilo: TextStyle(
                      color: colorContenido,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _subtitulo,
                    style: TextStyle(color: colorContenido, fontSize: 12),
                  ),
                ],
              ),
            ),
            // Sin flecha si no lleva a ningun sitio: prometerla y no
            // responder es peor que no ponerla.
            if (navegable)
              Icon(Icons.chevron_right_rounded, color: colorContenido),
          ],
        ),
      ),
    );
  }
}
