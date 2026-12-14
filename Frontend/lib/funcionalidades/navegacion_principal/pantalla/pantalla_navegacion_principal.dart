import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/navegacion/bloqueo_deslizamiento_principal.dart';
import '../datos/indices_navegacion.dart';
import '../diseno/barra_principal.dart';
import '../logica/controlador_navegacion_principal.dart';

/// Presenta las secciones con una navegación nativa y ligera.
///
/// `pantallas` son las cuatro secciones con página, en el orden de la barra
/// sin Publicar: Inicio, Locales, Partners y Perfil. Ver [IndicesNavegacion].
class PantallaNavegacionPrincipal extends StatefulWidget {
  const PantallaNavegacionPrincipal({
    required this.controlador,
    required this.pantallas,
    required this.camara,
    required this.alAbrirPublicacion,
    super.key,
  });

  final ControladorNavegacionPrincipal controlador;
  final List<Widget> pantallas;
  final Widget camara;
  final VoidCallback alAbrirPublicacion;

  @override
  State<PantallaNavegacionPrincipal> createState() =>
      _PantallaNavegacionPrincipalState();
}

class _PantallaNavegacionPrincipalState
    extends State<PantallaNavegacionPrincipal> {
  // El PageView y la barra comparten esto: la barra sigue la posición
  // fraccionaria de la página mientras el dedo arrastra, no solo el índice
  // que se confirma al soltar.
  late final _paginas = PageController(
    initialPage: IndicesNavegacion.paginaDeIndice(widget.controlador.indice),
  );
  late final _posicion = ValueNotifier<double>(_paginas.initialPage.toDouble());

  @override
  void dispose() {
    _paginas.dispose();
    _posicion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controlador,
    builder: (_, _) {
      final enCamara = widget.controlador.indice == -1;
      final estiloBarraEstado = const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      );

      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: estiloBarraEstado,
        child: Scaffold(
          extendBody: true,
          body: _PantallasDeslizables(
            indice: widget.controlador.indice,
            paginas: _paginas,
            posicion: _posicion,
            pantallas: widget.pantallas,
            camara: widget.camara,
            alDeslizar: widget.controlador.seleccionarIndice,
          ),
          bottomNavigationBar: _BarraAnimadaPublicar(
            ocultar: enCamara,
            ocultarInmediatamente: enCamara,
            solicitudMostrar: 0,
            child: BarraPrincipal(
              indice: widget.controlador.indice < 0
                  ? IndicesNavegacion.inicio
                  : widget.controlador.indice,
              pagina: _posicion,
              alSeleccionar: (indice) {
                if (indice == IndicesNavegacion.publicar) {
                  widget.alAbrirPublicacion();
                } else {
                  widget.controlador.seleccionarIndice(indice);
                }
              },
            ),
          ),
        ),
      );
    },
  );
}

/// Deja entrar primero a Publicar y después retira la navegación inferior.
/// Al salir, la barra reaparece sin espera para acompañar el deslizamiento.
class _BarraAnimadaPublicar extends StatefulWidget {
  const _BarraAnimadaPublicar({
    required this.ocultar,
    required this.ocultarInmediatamente,
    required this.solicitudMostrar,
    required this.child,
  });

  final bool ocultar;
  final bool ocultarInmediatamente;
  final int solicitudMostrar;
  final Widget child;

  @override
  State<_BarraAnimadaPublicar> createState() => _BarraAnimadaPublicarState();
}

class _BarraAnimadaPublicarState extends State<_BarraAnimadaPublicar> {
  Timer? _espera;
  late bool _oculta;

  @override
  void initState() {
    super.initState();
    _oculta = widget.ocultarInmediatamente;
    if (widget.ocultar && !widget.ocultarInmediatamente) {
      _programarOcultamiento();
    }
  }

  @override
  void didUpdateWidget(covariant _BarraAnimadaPublicar anterior) {
    super.didUpdateWidget(anterior);
    if (!widget.ocultar) {
      _espera?.cancel();
      if (_oculta) setState(() => _oculta = false);
      return;
    }
    if (widget.ocultarInmediatamente) {
      _espera?.cancel();
      if (!_oculta) setState(() => _oculta = true);
      return;
    }

    final acabaDeEntrar = !anterior.ocultar;
    final usuarioVolvioHaciaArriba =
        widget.solicitudMostrar != anterior.solicitudMostrar;
    if (acabaDeEntrar || usuarioVolvioHaciaArriba) {
      _mostrarYReprogramar();
    }
  }

  void _programarOcultamiento() {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && widget.ocultar) setState(() => _oculta = true);
    });
  }

  void _mostrarYReprogramar() {
    if (_oculta) setState(() => _oculta = false);
    _programarOcultamiento();
  }

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: _oculta,
    child: AnimatedSlide(
      offset: _oculta ? const Offset(0, 1.18) : Offset.zero,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOutCubic,
      child: AnimatedOpacity(
        opacity: _oculta ? 0 : 1,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    ),
  );
}

/// Secciones navegables con el dedo, además de con la barra inferior.
///
/// Cada sección se construye solo la primera vez que se visita y luego
/// conserva su estado (posición del scroll, texto escrito), igual que hacía
/// el IndexedStack anterior.
class _PantallasDeslizables extends StatefulWidget {
  const _PantallasDeslizables({
    required this.indice,
    required this.paginas,
    required this.posicion,
    required this.pantallas,
    required this.camara,
    required this.alDeslizar,
  });

  final int indice;
  final PageController paginas;

  /// Recibe la página fraccionaria del PageView en cada cuadro del gesto.
  final ValueNotifier<double> posicion;
  final List<Widget> pantallas;
  final Widget camara;
  final ValueChanged<int> alDeslizar;

  @override
  State<_PantallasDeslizables> createState() => _PantallasDeslizablesState();
}

class _PantallasDeslizablesState extends State<_PantallasDeslizables> {
  PageController get _paginas => widget.paginas;
  bool _deslizamientoBloqueado = false;

  // Animaciones de página lanzadas por un toque en la barra. Mientras dura
  // una, las páginas intermedias no deben tomarse por un cambio de sección:
  // el índice ya es el del destino.
  int _animaciones = 0;

  double? _posicionPendiente;

  int _pagina(int indice) => IndicesNavegacion.paginaDeIndice(indice);

  @override
  void didUpdateWidget(covariant _PantallasDeslizables anterior) {
    super.didUpdateWidget(anterior);

    // El cambio vino de la barra inferior: se acompaña con la animacion.
    // Si vino del propio deslizamiento, la pagina ya esta donde toca.
    final paginaDestino = _pagina(widget.indice);
    if (widget.indice != anterior.indice &&
        _paginas.hasClients &&
        _paginas.page?.round() != paginaDestino) {
      // Entre secciones se desliza, y la pastilla de la barra va con la
      // página. Con la cámara no: entra y sale de golpe, sin pasar por
      // páginas intermedias. Con animaciones reducidas, tampoco.
      final animar =
          widget.indice >= IndicesNavegacion.inicio &&
          anterior.indice >= IndicesNavegacion.inicio &&
          !MediaQuery.disableAnimationsOf(context);

      if (animar) {
        _animaciones++;
        _paginas
            .animateToPage(
              paginaDestino,
              duration: const Duration(milliseconds: 480),
              curve: Curves.easeInOutCubic,
            )
            .whenComplete(() => _animaciones--);
      } else {
        _paginas.jumpToPage(paginaDestino);
      }
    }
  }

  void _alCambiarPagina(int pagina) {
    if (_animaciones > 0) return;
    widget.alDeslizar(IndicesNavegacion.indiceDePagina(pagina));
  }

  bool _seguirPosicion(ScrollNotification notificacion) {
    final metricas = notificacion.metrics;
    // Solo el PageView (profundidad 0): las listas de dentro de cada página
    // también notifican.
    if (notificacion.depth == 0 &&
        metricas.axis == Axis.horizontal &&
        metricas.viewportDimension > 0) {
      _publicarPosicion(metricas.pixels / metricas.viewportDimension);
    }
    return false;
  }

  /// Un salto de página (`jumpToPage`) lanza su aviso en pleno build, cuando
  /// la barra no puede reconstruirse: ese caso espera al final del cuadro.
  void _publicarPosicion(double pagina) {
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      widget.posicion.value = pagina;
      return;
    }
    final pendiente = _posicionPendiente != null;
    _posicionPendiente = pagina;
    if (pendiente) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final valor = _posicionPendiente;
      _posicionPendiente = null;
      if (mounted && valor != null) widget.posicion.value = valor;
    });
  }

  @override
  Widget build(
    BuildContext context,
  ) => NotificationListener<BloqueoDeslizamientoPrincipal>(
    onNotification: (notificacion) {
      if (_deslizamientoBloqueado != notificacion.bloqueado) {
        if (notificacion.bloqueado && _paginas.hasClients) {
          // El primer dedo puede haber iniciado el arrastre antes de que
          // llegue el segundo. Se devuelve la página a su posición exacta
          // antes de bloquearla para que el pellizco nunca mueva el carrusel.
          _paginas.jumpToPage(_pagina(widget.indice));
        }
        setState(() => _deslizamientoBloqueado = notificacion.bloqueado);
      }
      return true;
    },
    child: NotificationListener<ScrollNotification>(
      onNotification: _seguirPosicion,
      child: PageView.builder(
        controller: _paginas,
        physics: _deslizamientoBloqueado
            ? const NeverScrollableScrollPhysics()
            : const PageScrollPhysics(parent: ClampingScrollPhysics()),
        clipBehavior: Clip.hardEdge,
        onPageChanged: _alCambiarPagina,
        itemCount: widget.pantallas.length + 1,
        itemBuilder: (_, pagina) {
          if (pagina == 0) return _PaginaViva(child: widget.camara);
          final indice = pagina - 1;
          return _PaginaViva(
            child: _PaginaConBarraEstado(
              encabezadoAzul: true,
              child: widget.pantallas[indice],
            ),
          );
        },
      ),
    ),
  );
}

/// Mantiene viva una seccion aunque no se este viendo.
///
/// Un PageView destruye las paginas que quedan fuera de pantalla. Al volver
/// se reconstruian enteras: el feed pedia otra vez las fotos, que
/// reaparecian en blanco y se descargaban de nuevo, y ademas se perdia por
/// donde ibas desplazandote.
///
/// Antes esto no pasaba porque las secciones vivian en un `IndexedStack`,
/// que las conserva todas. Al pasar a PageView para poder deslizar entre
/// ellas se perdio esa propiedad sin querer; el comentario de
/// `estado_navegacion_principal.dart` todavia habla del IndexedStack.
///
/// Son cinco secciones: conservarlas cuesta poca memoria y es justo lo que
/// hace que moverse entre pestañas se sienta inmediato.
class _PaginaViva extends StatefulWidget {
  const _PaginaViva({required this.child});

  final Widget child;

  @override
  State<_PaginaViva> createState() => _PaginaVivaState();
}

class _PaginaVivaState extends State<_PaginaViva>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    // Obligatorio con este mixin: es lo que registra la pagina como viva.
    super.build(context);
    return widget.child;
  }
}

/// La zona de la hora pertenece a cada página y se desliza junto con ella.
/// Así Inicio no pierde de golpe su azul mientras Publicar todavía está
/// entrando, y ninguna página cambia su posición vertical durante el gesto.
class _PaginaConBarraEstado extends StatelessWidget {
  const _PaginaConBarraEstado({
    required this.encabezadoAzul,
    required this.child,
  });

  final bool encabezadoAzul;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorBarra = encabezadoAzul
        ? ConfiguracionTema.azulNoche
        : Theme.of(context).scaffoldBackgroundColor;

    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.paddingOf(context).top + 1,
          child: ColoredBox(color: colorBarra),
        ),
        Positioned.fill(child: SafeArea(bottom: false, child: child)),
      ],
    );
  }
}
