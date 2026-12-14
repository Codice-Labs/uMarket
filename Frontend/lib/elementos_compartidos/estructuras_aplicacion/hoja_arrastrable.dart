import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Contenido de un `showModalBottomSheet` que se cierra arrastrándolo hacia
/// abajo, como las hojas de iOS.
///
/// LO QUE RESUELVE:
///
/// · ALTURA SEGÚN EL CONTENIDO. Mide lo que mide lo de adentro, hasta
///   [fraccionMaxima] de la pantalla; si no entra, lo de adentro se
///   desplaza. Antes la hoja medía siempre el 92 % y, con el formulario
///   corto, quedaba un hueco vacío debajo del botón.
///
/// · ARRASTRE QUE SIGUE AL DEDO. Desde el asa siempre; desde el contenido,
///   solo cuando este ya está arriba del todo y el dedo baja. Si el dedo
///   sube, primero vuelve la hoja a su sitio y después se desplaza el
///   contenido: nunca se mueven los dos a la vez.
///
/// · SOLTAR. Si se lanzó hacia abajo o se proyecta más allá de la mitad, se
///   cierra con `maybePop` (respeta un `PopScope`, a diferencia del arrastre
///   propio de `BottomSheet`, que llama `pop`). Si no, vuelve suavemente.
///
/// · TECLADO. La hoja sube por encima del teclado y su alto se recorta al
///   espacio que queda, así el campo enfocado siempre se ve.
///
/// [animacion] tiene que ser el `transitionAnimationController` del mismo
/// `showModalBottomSheet`, y la hoja abrirse con `enableDrag: false` para que
/// no compita con este arrastre.
class HojaArrastrable extends StatefulWidget {
  const HojaArrastrable({
    required this.animacion,
    required this.child,
    this.fraccionMaxima = .78,
    super.key,
  });

  final AnimationController animacion;
  final Widget child;

  /// Alto máximo, como fracción del alto de la pantalla.
  final double fraccionMaxima;

  @override
  State<HojaArrastrable> createState() => _HojaArrastrableState();
}

class _HojaArrastrableState extends State<HojaArrastrable> {
  /// La curva con la que `showModalBottomSheet` convierte su animación en
  /// posición (`_kModalBottomSheetCurve` del SDK). Hace falta para que la
  /// hoja quede exactamente bajo el dedo: la animación no es lineal.
  static const _curvaDeLaHoja = Easing.legacyDecelerate;

  /// Velocidad hacia abajo (px/s) desde la que un lanzamiento cierra.
  static const _velocidadParaCerrar = 700.0;

  final _claveHoja = GlobalKey();

  /// Mientras es true, la hoja se lleva el arrastre y el contenido no se
  /// desplaza (ver [_FisicaHoja]).
  bool _arrastrandoHoja = false;

  /// El contenido está arriba del todo: bajar el dedo arrastra la hoja.
  bool _contenidoArriba = true;

  int? _puntero;
  bool _desdeAsa = false;
  VelocityTracker? _rastreador;
  Offset _recorrido = Offset.zero;
  bool? _gestoVertical;

  /// Cuánto bajó la hoja desde su sitio, en pixeles lógicos.
  double _desplazamiento = 0;

  double get _alturaHoja {
    final caja = _claveHoja.currentContext?.findRenderObject() as RenderBox?;
    return math.max(caja?.size.height ?? 1, 1);
  }

  /// El valor de la animación que deja la hoja [fraccion] de su alto más
  /// abajo, invirtiendo la curva por bisección (es monótona).
  double _valorPara(double fraccion) {
    final objetivo = 1 - fraccion.clamp(0.0, 1.0);
    var bajo = 0.0;
    var alto = 1.0;
    for (var i = 0; i < 20; i++) {
      final medio = (bajo + alto) / 2;
      if (_curvaDeLaHoja.transform(medio) < objetivo) {
        bajo = medio;
      } else {
        alto = medio;
      }
    }
    return (bajo + alto) / 2;
  }

  void _alBajarDedo(PointerDownEvent evento) {
    if (_puntero != null) return;
    _puntero = evento.pointer;
    _rastreador = VelocityTracker.withKind(evento.kind)
      ..addPosition(evento.timeStamp, evento.position);
    _recorrido = Offset.zero;
    _gestoVertical = null;
    // Agarrar la hoja mientras vuelve a su sitio la detiene donde está.
    if (widget.animacion.isAnimating &&
        widget.animacion.status == AnimationStatus.forward) {
      widget.animacion.stop();
      _desplazamiento =
          (1 - _curvaDeLaHoja.transform(widget.animacion.value)) * _alturaHoja;
      _arrastrandoHoja = _desplazamiento > 0;
    }
  }

  void _alMoverDedo(PointerMoveEvent evento) {
    if (evento.pointer != _puntero) return;
    _rastreador?.addPosition(evento.timeStamp, evento.position);
    final dy = evento.delta.dy;

    if (!_arrastrandoHoja) {
      _recorrido += evento.delta;
      // La dirección se decide una vez, tras unos pixeles: un deslizamiento
      // horizontal (fotos, chips) nunca debe mover la hoja.
      _gestoVertical ??= _recorrido.distance < 4
          ? null
          : _recorrido.dy.abs() > _recorrido.dx.abs();
      if (_gestoVertical != true || dy <= 0) return;
      if (!_desdeAsa && !_contenidoArriba) return;
      _arrastrandoHoja = true;
    }
    _mover(dy);
  }

  void _mover(double dy) {
    final altura = _alturaHoja;
    _desplazamiento = (_desplazamiento + dy).clamp(0.0, altura);
    widget.animacion.value = _valorPara(_desplazamiento / altura);
    // De vuelta en su sitio: el resto del gesto desplaza el contenido.
    if (_desplazamiento == 0 && !_desdeAsa) _arrastrandoHoja = false;
  }

  void _alLevantarDedo(PointerEvent evento) {
    if (evento.pointer != _puntero) return;
    final velocidad = evento is PointerUpEvent
        ? _rastreador?.getVelocity().pixelsPerSecond.dy ?? 0
        : 0.0;
    _puntero = null;
    _desdeAsa = false;
    _rastreador = null;
    if (_desplazamiento > 0) _soltar(velocidad);
    // El bloqueo dura hasta el cuadro siguiente: el desplazamiento recibe el
    // fin del gesto después que este Listener, y no debe lanzarse.
    if (_arrastrandoHoja) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_puntero == null) _arrastrandoHoja = false;
      });
    }
  }

  void _soltar(double velocidad) {
    final altura = _alturaHoja;
    // Donde quedaría la hoja si siguiera la inercia del dedo un instante.
    final proyectado = (_desplazamiento + velocidad * .12) / altura;
    _desplazamiento = 0;
    if (velocidad > _velocidadParaCerrar ||
        (velocidad >= 0 && proyectado > .5)) {
      // Si un PopScope no deja cerrar, vuelve a su sitio en vez de quedar
      // a medio bajar. (maybePop devuelve true también cuando el PopScope lo
      // frena, por eso se mira si la ruta sigue activa.)
      final ruta = ModalRoute.of(context);
      Navigator.of(context).maybePop().then((_) {
        if (mounted && (ruta?.isActive ?? false)) _volver();
      });
      return;
    }
    _volver();
  }

  void _volver() {
    widget.animacion.animateTo(
      1,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  bool _alDesplazarContenido(ScrollNotification aviso) {
    if (aviso.depth == 0 && aviso.metrics.axis == Axis.vertical) {
      _contenidoArriba = aviso.metrics.extentBefore <= 0;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final teclado = MediaQuery.viewInsetsOf(context).bottom;
    final altoPantalla = MediaQuery.sizeOf(context).height;
    final configuracion = ScrollConfiguration.of(context);
    final colorAsa = Theme.of(
      context,
    ).colorScheme.onSurfaceVariant.withValues(alpha: .4);

    return Padding(
      // Sube por encima del teclado.
      padding: EdgeInsets.only(bottom: teclado),
      child: LayoutBuilder(
        builder: (context, limites) => ConstrainedBox(
          key: _claveHoja,
          constraints: BoxConstraints(
            maxHeight: math.min(
              altoPantalla * widget.fraccionMaxima,
              limites.maxHeight,
            ),
          ),
          child: Listener(
            onPointerDown: _alBajarDedo,
            onPointerMove: _alMoverDedo,
            onPointerUp: _alLevantarDedo,
            onPointerCancel: _alLevantarDedo,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Listener(
                  // Se ejecuta antes que el Listener de la hoja: marca que el
                  // gesto empezó en el asa.
                  onPointerDown: (_) {
                    if (_puntero == null) _desdeAsa = true;
                  },
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    width: double.infinity,
                    height: 22,
                    child: Center(
                      child: Container(
                        width: 40,
                        height: 5,
                        decoration: BoxDecoration(
                          color: colorAsa,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
                Flexible(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _alDesplazarContenido,
                    child: ScrollConfiguration(
                      behavior: configuracion.copyWith(
                        physics: _FisicaHoja(
                          bloqueada: () => _arrastrandoHoja,
                        ).applyTo(configuracion.getScrollPhysics(context)),
                      ),
                      // El teclado ya lo resolvió el Padding de arriba.
                      child: MediaQuery.removeViewInsets(
                        context: context,
                        removeBottom: true,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La física de siempre de la plataforma, salvo mientras la hoja se está
/// arrastrando: entonces el contenido no se mueve ni se lanza.
class _FisicaHoja extends ScrollPhysics {
  const _FisicaHoja({required this.bloqueada, super.parent});

  final bool Function() bloqueada;

  @override
  _FisicaHoja applyTo(ScrollPhysics? ancestor) =>
      _FisicaHoja(bloqueada: bloqueada, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      bloqueada() ? 0 : super.applyPhysicsToUserOffset(position, offset);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (bloqueada() && !position.outOfRange) return null;
    return super.createBallisticSimulation(position, velocity);
  }
}
