import 'package:flutter/material.dart';

import '../configuracion_aplicacion/configuracion_rutas.dart';
import '../funcionalidades/acceso_upsa/arbol/arbol_acceso_upsa.dart';
import '../funcionalidades/carrito_compras/arbol/arbol_carrito_compras.dart';
import '../funcionalidades/navegacion_principal/arbol/arbol_navegacion_principal.dart';

/// Centraliza la navegación para poder migrar luego a rutas del backend o web.
abstract final class ArbolRutas {
  static Route<void> generarRuta(RouteSettings configuracion) {
    if (configuracion.name == ConfiguracionRutas.carrito) {
      return PageRouteBuilder<void>(
        settings: configuracion,
        opaque: false,
        barrierDismissible: true,
        barrierColor: const Color(0x88000000),
        barrierLabel: 'Cerrar carrito',
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 290),
        pageBuilder: (context, _, _) => Align(
          alignment: Alignment.topCenter,
          child: FractionallySizedBox(
            widthFactor: 1,
            heightFactor: .82,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(42),
              ),
              child: const ArbolCarritoCompras(),
            ),
          ),
        ),
        transitionsBuilder: (context, animation, _, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, -1), end: Offset.zero)
              .animate(
                CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                  reverseCurve: Curves.easeInCubic,
                ),
              ),
          child: child,
        ),
      );
    }
    final Widget pagina = switch (configuracion.name) {
      ConfiguracionRutas.principal => const ArbolNavegacionPrincipal(),
      _ => const ArbolAccesoUpsa(),
    };
    return _RutaSinDeslizamiento<void>(
      builder: (_) => pagina,
      settings: configuracion,
    );
  }
}

/// Ruta Material que conserva el botón Atrás, pero desactiva el gesto lateral.
class _RutaSinDeslizamiento<T> extends MaterialPageRoute<T> {
  _RutaSinDeslizamiento({required super.builder, super.settings});

  @override
  bool get popGestureEnabled => false;
}
