import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../carrito_compras/logica/controlador_carrito_compras.dart';
import '../../../elementos_compartidos/animaciones/escala_al_presionar.dart';
import '../../../elementos_compartidos/imagenes/foto_red.dart';
import '../../notificaciones/diseno/boton_campana.dart';
import '../../notificaciones/logica/controlador_notificaciones.dart';
import '../../notificaciones/pantalla/pantalla_notificaciones.dart';
import '../logica/ubicacion_comprador.dart';
import '../modelos/categoria_marketplace.dart';
import 'barra_busqueda_marketplace.dart';
import 'boton_carrito_compras.dart';
import '../../../elementos_compartidos/insignias/insignia_pro.dart';

/// Cabecera compartida por Inicio y Locales.
///
/// Mantiene las acciones existentes, pero adopta la composición de una app de
/// marketplace: ubicación y accesos arriba, buscador blanco dentro de un
/// bloque de marca que se contrae al hacer scroll.
class CampusCollapsingHeader extends StatelessWidget {
  const CampusCollapsingHeader({
    required this.nombre,
    required this.categorias,
    required this.categoriaId,
    required this.alBuscar,
    required this.alSeleccionarCategoria,
    required this.alAbrirCarrito,
    required this.alAbrirPedidos,
    this.avatarUrl,
    this.alAbrirPerfil,
    this.mostrarCategorias = true,
    this.mostrarUbicacion = false,
    this.bordeCurvoInferior = false,
    super.key,
  });

  final String nombre;
  final List<CategoriaMarketplace> categorias;
  final String categoriaId;
  final ValueChanged<String> alBuscar;
  final ValueChanged<String> alSeleccionarCategoria;
  final VoidCallback alAbrirCarrito;
  final VoidCallback alAbrirPedidos;
  final String? avatarUrl;

  /// Que hace el avatar al tocarlo. Sin esto es solo la foto: quien monte
  /// el encabezado fuera de la navegacion principal no tiene a donde llevar.
  final VoidCallback? alAbrirPerfil;
  final bool mostrarCategorias;
  final bool mostrarUbicacion;
  final bool bordeCurvoInferior;

  @override
  Widget build(BuildContext context) => SliverPersistentHeader(
    pinned: true,
    delegate: CampusHeaderDelegate(
      nombre: nombre,
      categorias: categorias,
      categoriaId: categoriaId,
      alBuscar: alBuscar,
      alSeleccionarCategoria: alSeleccionarCategoria,
      alAbrirCarrito: alAbrirCarrito,
      alAbrirPedidos: alAbrirPedidos,
      avatarUrl: avatarUrl,
      alAbrirPerfil: alAbrirPerfil,
      mostrarCategorias: mostrarCategorias,
      mostrarUbicacion: mostrarUbicacion,
      bordeCurvoInferior: bordeCurvoInferior,
    ),
  );
}

/// Versión fija usada cuando una pantalla compone el encabezado por fuera del
/// scroll principal.
class CampusFixedHeader extends StatelessWidget {
  const CampusFixedHeader({
    required this.nombre,
    required this.categorias,
    required this.categoriaId,
    required this.alBuscar,
    required this.alSeleccionarCategoria,
    required this.alAbrirCarrito,
    required this.alAbrirPedidos,
    this.avatarUrl,
    this.alAbrirPerfil,
    this.mostrarCategorias = true,
    this.mostrarUbicacion = false,
    this.bordeCurvoInferior = false,
    super.key,
  });

  final String nombre;
  final List<CategoriaMarketplace> categorias;
  final String categoriaId;
  final ValueChanged<String> alBuscar;
  final ValueChanged<String> alSeleccionarCategoria;
  final VoidCallback alAbrirCarrito;
  final VoidCallback alAbrirPedidos;
  final String? avatarUrl;

  /// Que hace el avatar al tocarlo. Sin esto es solo la foto: quien monte
  /// el encabezado fuera de la navegacion principal no tiene a donde llevar.
  final VoidCallback? alAbrirPerfil;
  final bool mostrarCategorias;
  final bool mostrarUbicacion;
  final bool bordeCurvoInferior;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: mostrarCategorias ? 218 : (bordeCurvoInferior ? 226 : 158),
    child: CampusHeaderDelegate(
      nombre: nombre,
      categorias: categorias,
      categoriaId: categoriaId,
      alBuscar: alBuscar,
      alSeleccionarCategoria: alSeleccionarCategoria,
      alAbrirCarrito: alAbrirCarrito,
      alAbrirPedidos: alAbrirPedidos,
      avatarUrl: avatarUrl,
      alAbrirPerfil: alAbrirPerfil,
      mostrarCategorias: mostrarCategorias,
      mostrarUbicacion: mostrarUbicacion,
      bordeCurvoInferior: bordeCurvoInferior,
    ).build(context, 0, false),
  );
}

class CampusHeaderDelegate extends SliverPersistentHeaderDelegate {
  CampusHeaderDelegate({
    required this.nombre,
    required this.categorias,
    required this.categoriaId,
    required this.alBuscar,
    required this.alSeleccionarCategoria,
    required this.alAbrirCarrito,
    required this.alAbrirPedidos,
    this.avatarUrl,
    this.alAbrirPerfil,
    this.mostrarCategorias = true,
    this.mostrarUbicacion = false,
    this.bordeCurvoInferior = false,
  });

  final String nombre;
  final List<CategoriaMarketplace> categorias;
  final String categoriaId;
  final ValueChanged<String> alBuscar;
  final ValueChanged<String> alSeleccionarCategoria;
  final VoidCallback alAbrirCarrito;
  final VoidCallback alAbrirPedidos;
  final String? avatarUrl;

  /// Que hace el avatar al tocarlo. Sin esto es solo la foto: quien monte
  /// el encabezado fuera de la navegacion principal no tiene a donde llevar.
  final VoidCallback? alAbrirPerfil;
  final bool mostrarCategorias;
  final bool mostrarUbicacion;
  final bool bordeCurvoInferior;

  Future<void> _elegirUbicacion(BuildContext context) async {
    final elegida = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 14),
          children: [
            const ListTile(
              title: Text(
                '¿Dónde quieres encontrarte?',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              ),
              subtitle: Text('Elige una zona del campus UPSA.'),
            ),
            for (final ubicacion in UbicacionComprador.zonas)
              ListTile(
                leading: const Icon(
                  Icons.location_on_outlined,
                  color: ConfiguracionTema.primario,
                ),
                title: Text(ubicacion),
                trailing: UbicacionComprador.instancia.zona == ubicacion
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: ConfiguracionTema.primario,
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(ubicacion),
              ),
          ],
        ),
      ),
    );
    if (elegida != null) await UbicacionComprador.instancia.elegir(elegida);
  }

  @override
  double get maxExtent =>
      mostrarCategorias ? 218 : (bordeCurvoInferior ? 226 : 158);

  @override
  double get minExtent => bordeCurvoInferior ? 104 : 72;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final recorrido = (maxExtent - minExtent).clamp(1, double.infinity);
    final progreso = (shrinkOffset / recorrido).clamp(0.0, 1.0);
    final opacidadBuscador = bordeCurvoInferior
        ? 1.0
        : (1 - progreso * 1.75).clamp(0.0, 1.0);

    final encabezado = Material(
      color: ConfiguracionTema.azulNoche,
      elevation: overlapsContent ? 6 : 0,
      shadowColor: const Color(0x33474646),
      borderRadius: bordeCurvoInferior
          ? null
          : const BorderRadius.vertical(bottom: Radius.circular(30)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: bordeCurvoInferior ? 24 : 18),
        child: Align(
          alignment: bordeCurvoInferior
              ? Alignment.topCenter
              : Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Opacity(
              opacity: 1,
              child: IgnorePointer(
                ignoring: false,
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      if (bordeCurvoInferior)
                        Padding(
                          padding: EdgeInsets.only(top: 62 - 54 * progreso),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: BarraBusquedaMarketplace(
                                  alCambiar: alBuscar,
                                  altura: 70,
                                  estiloReferencia: true,
                                  sugerenciasAnimadas: true,
                                ),
                              ),
                              const SizedBox(width: 18),
                              _MenuAccionesInicio(
                                alAbrirCarrito: alAbrirCarrito,
                                alAbrirPedidos: alAbrirPedidos,
                              ),
                            ],
                          ),
                        ),
                      if (bordeCurvoInferior)
                        ClipRect(
                          child: Align(
                            heightFactor: (1 - progreso).clamp(0.0, 1.0),
                            child: Opacity(
                              opacity: (1 - progreso).clamp(0.0, 1.0),
                              child: IgnorePointer(
                                ignoring: progreso > .7,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 17),
                                  child: AnimatedBuilder(
                                    animation: UbicacionComprador.instancia,
                                    builder: (context, _) {
                                      final ubicacion =
                                          UbicacionComprador.instancia.etiqueta;
                                      return InkWell(
                                        onTap: () => _elegirUbicacion(context),
                                        borderRadius: BorderRadius.circular(18),
                                        child: Column(
                                          children: [
                                            const Text(
                                              'Ubicación actual',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            const SizedBox(height: 5),
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    ubicacion,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 23,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                const Icon(
                                                  Icons.near_me_outlined,
                                                  color: Colors.white,
                                                  size: 23,
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (!bordeCurvoInferior) ...[
                        SizedBox(
                          height: 66,
                          child: Row(
                            children: [
                              Expanded(
                                child: AnimatedBuilder(
                                  animation: UbicacionComprador.instancia,
                                  builder: (context, _) => InkWell(
                                    onTap: () => _elegirUbicacion(context),
                                    borderRadius: BorderRadius.circular(16),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'ENTREGA EN',
                                            style: TextStyle(
                                              color: Color(
                                                0xFFE6E1D5,
                                              ).withValues(alpha: .72),
                                              fontSize: 10,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: .8,
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  UbicacionComprador
                                                          .instancia
                                                          .elegida
                                                      ? UbicacionComprador
                                                            .instancia
                                                            .etiqueta
                                                      : 'Campus UPSA',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 17,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              const Icon(
                                                Icons
                                                    .keyboard_arrow_down_rounded,
                                                color: Colors.white,
                                                size: 21,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              BotonCarritoCompras(
                                alPresionar: alAbrirCarrito,
                                sobreFondoMarca: true,
                              ),
                              _AccionEncabezado(
                                tooltip: 'Mis pedidos',
                                icono: Icons.receipt_long_outlined,
                                alPresionar: alAbrirPedidos,
                              ),
                              const BotonCampana(sobreFondoMarca: true),
                              const SizedBox(width: 4),
                              _AvatarEncabezado(
                                nombre: nombre,
                                avatarUrl: avatarUrl,
                                alPresionar: alAbrirPerfil,
                              ),
                            ],
                          ),
                        ),
                        ClipRect(
                          child: Align(
                            heightFactor: opacidadBuscador,
                            child: IgnorePointer(
                              ignoring: opacidadBuscador < .1,
                              child: Opacity(
                                opacity: opacidadBuscador,
                                child: BarraBusquedaMarketplace(
                                  alCambiar: alBuscar,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (mostrarCategorias)
                        ClipRect(
                          child: Align(
                            heightFactor: opacidadBuscador,
                            child: Opacity(
                              opacity: opacidadBuscador,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Row(
                                  children: [
                                    const Text(
                                      'Compra y vende dentro del campus',
                                      style: TextStyle(
                                        color: Color(0xFFE6E1D5),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${categorias.length} categorías',
                                      style: TextStyle(
                                        color: Color(
                                          0xFFE6E1D5,
                                        ).withValues(alpha: .76),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!bordeCurvoInferior) return encabezado;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(38)),
      child: encabezado,
    );
  }

  @override
  bool shouldRebuild(covariant CampusHeaderDelegate oldDelegate) =>
      oldDelegate.categoriaId != categoriaId ||
      oldDelegate.categorias != categorias ||
      oldDelegate.nombre != nombre ||
      oldDelegate.avatarUrl != avatarUrl ||
      oldDelegate.mostrarCategorias != mostrarCategorias ||
      oldDelegate.mostrarUbicacion != mostrarUbicacion ||
      oldDelegate.bordeCurvoInferior != bordeCurvoInferior;
}

/// Los accesos se despliegan sobre el contenido sin recortarse con la cabecera.
class _MenuAccionesInicio extends StatefulWidget {
  const _MenuAccionesInicio({
    required this.alAbrirCarrito,
    required this.alAbrirPedidos,
  });

  final VoidCallback alAbrirCarrito;
  final VoidCallback alAbrirPedidos;

  @override
  State<_MenuAccionesInicio> createState() => _MenuAccionesInicioState();
}

class _MenuAccionesInicioState extends State<_MenuAccionesInicio> {
  final _portal = OverlayPortalController();
  final _enlace = LayerLink();
  bool _abierto = false;

  void _alternar() {
    if (_abierto) {
      _portal.hide();
    } else {
      _portal.show();
    }
    setState(() => _abierto = !_abierto);
  }

  void _abrir(VoidCallback accion) {
    _portal.hide();
    setState(() => _abierto = false);
    accion();
  }

  Widget _accion(
    IconData icono,
    String nombre,
    VoidCallback accion, {
    int contador = 0,
    bool punto = false,
  }) => Badge(
    backgroundColor: const Color(0xFFE53935),
    textColor: Colors.white,
    isLabelVisible: contador > 0,
    label: punto ? null : Text('$contador'),
    child: Material(
      color: Colors.white,
      elevation: 9,
      shadowColor: const Color(0x990D1639),
      shape: const CircleBorder(),
      child: SizedBox.square(
        dimension: 68,
        child: IconButton(
          tooltip: nombre,
          onPressed: () => _abrir(accion),
          icon: Icon(icono, color: ConfiguracionTema.azulNoche, size: 38),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _enlace,
    child: OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (overlayContext) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _alternar,
              child: const ColoredBox(color: Colors.transparent),
            ),
          ),
          CompositedTransformFollower(
            link: _enlace,
            showWhenUnlinked: false,
            offset: const Offset(-155, 0),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutBack,
              builder: (context, avance, child) => Transform.scale(
                scale: .55 + .45 * avance,
                alignment: const Alignment(.59, -.73),
                child: Opacity(opacity: avance.clamp(0.0, 1.0), child: child),
              ),
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  ControladorCarritoCompras.instancia,
                  ControladorNotificaciones.instancia,
                ]),
                builder: (context, _) => SizedBox(
                  width: 230,
                  height: 210,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 19,
                        top: 14,
                        child: _accion(
                          Icons.shopping_cart_outlined,
                          'Carrito',
                          widget.alAbrirCarrito,
                          contador:
                              ControladorCarritoCompras.instancia.unidades,
                        ),
                      ),
                      Positioned(
                        left: 59,
                        top: 104,
                        child: _accion(
                          Icons.receipt_long_outlined,
                          'Pedidos',
                          widget.alAbrirPedidos,
                        ),
                      ),
                      Positioned(
                        left: 149,
                        top: 134,
                        child: _accion(
                          Icons.notifications_outlined,
                          'Notificaciones',
                          () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const PantallaNotificaciones(),
                              ),
                            );
                          },
                          contador:
                              ControladorNotificaciones.instancia.noLeidas,
                          punto: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      child: SizedBox.square(
        dimension: 66,
        child: AnimatedBuilder(
          animation: Listenable.merge([
            ControladorCarritoCompras.instancia,
            ControladorNotificaciones.instancia,
          ]),
          builder: (context, _) => Badge(
            backgroundColor: const Color(0xFFE53935),
            isLabelVisible:
                !_abierto && ControladorNotificaciones.instancia.noLeidas > 0,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(),
              child: SizedBox.square(
                dimension: 66,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _alternar,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 260),
                      transitionBuilder: (child, animation) =>
                          RotationTransition(
                            turns: Tween<double>(
                              begin: .75,
                              end: 1,
                            ).animate(animation),
                            child: ScaleTransition(
                              scale: animation,
                              child: child,
                            ),
                          ),
                      child: Icon(
                        _abierto ? Icons.close_rounded : Icons.menu_rounded,
                        key: ValueKey(_abierto),
                        color: ConfiguracionTema.azulNoche,
                        size: 39,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Cuatro accesos directos y un acceso al catálogo completo.
class CategoriasInicio extends StatelessWidget {
  const CategoriasInicio({
    required this.progreso,
    required this.categorias,
    required this.categoriaId,
    required this.alSeleccionar,
    super.key,
  });

  final double progreso;
  final List<CategoriaMarketplace> categorias;
  final String categoriaId;
  final ValueChanged<String> alSeleccionar;

  Widget _circulo(
    CategoriaMarketplace categoria, {
    required double dimension,
    required VoidCallback onTap,
    bool esMenu = false,
  }) => Material(
    color: Colors.white,
    elevation: 7,
    shadowColor: const Color(0x770D1639),
    shape: CircleBorder(
      side: BorderSide(
        color: categoria.id == categoriaId
            ? ConfiguracionTema.naranjaCoral
            : Colors.transparent,
        width: 2,
      ),
    ),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Tooltip(
        message: esMenu ? 'Ver todas las categorías' : categoria.nombreCirculo,
        child: SizedBox.square(
          dimension: dimension,
          child: Padding(
            padding: EdgeInsets.all(dimension * .065),
            child: esMenu
                ? Icon(
                    Icons.grid_view_rounded,
                    size: dimension * .48,
                    color: ConfiguracionTema.azulNoche,
                  )
                : categoria.imagenCirculo != null
                ? Image.asset(
                    categoria.imagenCirculo!,
                    fit: BoxFit.contain,
                    cacheWidth: 200,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => Icon(
                      categoria.icono,
                      size: dimension * .7,
                      color: ConfiguracionTema.azulNoche,
                    ),
                  )
                : Icon(
                    categoria.icono,
                    size: dimension * .7,
                    color: ConfiguracionTema.azulNoche,
                  ),
          ),
        ),
      ),
    ),
  );

  void _mostrarTodas(BuildContext context) {
    final ordenadas =
        categorias.where((categoria) => categoria.id != 'otros').toList()
          ..sort((a, b) {
            const prioridad = ['todas', 'comida', 'ropa', 'salud', 'streaming'];
            final ia = prioridad.indexOf(a.id);
            final ib = prioridad.indexOf(b.id);
            if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
            if (ia >= 0) return -1;
            if (ib >= 0) return 1;
            return a.nombre.compareTo(b.nombre);
          });
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .65,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: Text(
                  'Todas las categorías',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: constraints.maxWidth >= 520 ? 4 : 3,
                      mainAxisSpacing: 20,
                      crossAxisSpacing: 12,
                      childAspectRatio: .85,
                    ),
                    itemCount: ordenadas.length,
                    itemBuilder: (context, index) {
                      final categoria = ordenadas[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          alSeleccionar(categoria.id);
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Center(
                                child: AspectRatio(
                                  aspectRatio: 1,
                                  child: _circulo(
                                    categoria,
                                    dimension: 78,
                                    onTap: () {
                                      Navigator.of(sheetContext).pop();
                                      alSeleccionar(categoria.id);
                                    },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              categoria.nombreCirculo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const prioridad = ['comida', 'ropa', 'salud', 'streaming'];
    final principales = [
      for (final id in prioridad)
        ...categorias.where((categoria) => categoria.id == id).take(1),
    ];
    final accesos = [...principales, CategoriaMarketplace.todas];
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: accesos.length,
      separatorBuilder: (_, _) => const SizedBox(width: 14),
      itemBuilder: (context, indice) {
        final categoria = accesos[indice];
        final esMenu = indice == accesos.length - 1;
        return _circulo(
          categoria,
          dimension: 104,
          esMenu: esMenu,
          onTap: esMenu
              ? () => _mostrarTodas(context)
              : () => alSeleccionar(categoria.id),
        );
      },
    );
  }
}

class _AccionEncabezado extends StatelessWidget {
  const _AccionEncabezado({
    required this.tooltip,
    required this.icono,
    required this.alPresionar,
  });

  final String tooltip;
  final IconData icono;
  final VoidCallback alPresionar;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: alPresionar,
    style: IconButton.styleFrom(foregroundColor: Colors.white),
    icon: Icon(icono, size: 26, weight: 700),
  );
}

class _AvatarEncabezado extends StatelessWidget {
  const _AvatarEncabezado({
    required this.nombre,
    this.avatarUrl,
    this.alPresionar,
  });

  final String nombre;
  final String? avatarUrl;
  final VoidCallback? alPresionar;

  @override
  Widget build(BuildContext context) {
    final url = avatarUrl?.trim();
    final inicial = nombre.trim().isEmpty
        ? null
        : nombre.trim()[0].toUpperCase();

    Widget respaldo() => ColoredBox(
      color: const Color(0xFFE6E1D5),
      child: Center(
        child: inicial == null
            ? const Icon(
                Icons.person_rounded,
                color: ConfiguracionTema.grafito,
                size: 23,
              )
            : Text(
                inicial,
                style: const TextStyle(
                  color: ConfiguracionTema.grafito,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
      ),
    );

    final foto = Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Color(0xFFE6E1D5).withValues(alpha: .82),
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      // FotoRed y no Image.network: el encabezado se reconstruye en cada
      // cuadro mientras se contrae, y asi la foto se guarda en disco y se
      // decodifica a 38 puntos en vez de a su tamano original. Mientras
      // baja se ve la inicial, que es lo mismo que se ve si no hay foto.
      child: url == null || url.isEmpty
          ? respaldo()
          : FotoRed(
              url: url,
              anchoVisible: 38,
              marcador: respaldo(),
              alFallar: respaldo(),
            ),
    );

    // Con U market Pro, la foto lleva el anillo de la marca.
    final circulo = ListenableBuilder(
      listenable: InsigniasPro.instancia,
      builder: (context, foto) => AnilloPro(
        activo: InsigniasPro.instancia.esPro(usuarioActualId()),
        grosor: 2.2,
        child: foto!,
      ),
      child: foto,
    );

    final presionar = alPresionar;
    if (presionar == null) {
      return Semantics(label: 'Foto de perfil', image: true, child: circulo);
    }
    return Semantics(
      button: true,
      label: 'Tu perfil',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Tu perfil',
        child: EscalaAlPresionar(
          escala: .9,
          builder: (_, alResaltar) => Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: presionar,
              onHighlightChanged: alResaltar,
              child: circulo,
            ),
          ),
        ),
      ),
    );
  }
}
