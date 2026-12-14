import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../datos/indices_navegacion.dart';

/// Barra inferior de la app: Inicio, Locales, Publicar, Partners y Perfil.
///
/// Publicar va al centro, más grande y sobresaliendo de la cápsula, porque es
/// la acción que más se repite y no es una sección: abre la hoja de publicar.
/// Las otras cuatro sí son páginas del PageView.
///
/// La pastilla naranja no salta al soltar el dedo: [pagina] trae la posición
/// fraccionaria del PageView y la pastilla, los iconos y las etiquetas se
/// calculan de ahí en cada cuadro. Al arrastrar de Locales a Partners la
/// pastilla pasa por debajo del botón central (que no es página) y sale al
/// otro lado, sin detenerse en él.
///
/// Lo que se mueve cada cuadro (pastilla, iconos) no lleva sombras ni blur y
/// vive en su propia capa; la cápsula y el botón central, que sí llevan
/// sombra, están en capas aparte que no se repintan al deslizar.
class BarraPrincipal extends StatelessWidget {
  const BarraPrincipal({
    required this.indice,
    required this.pagina,
    required this.alSeleccionar,
    super.key,
  });

  /// Botón seleccionado (0 a 4). Publicar nunca lo está.
  final int indice;

  /// Página fraccionaria del PageView: 1,0 es Inicio y 4,0 es Perfil.
  final ValueListenable<double> pagina;

  final ValueChanged<int> alSeleccionar;

  /// Para que las pruebas encuentren la pastilla naranja.
  @visibleForTesting
  static const clavePastilla = ValueKey<String>('barra_pastilla');

  static const alturaCapsula = 72.0;

  /// Cuánto sobresale Publicar por encima de la cápsula.
  static const saliente = 16.0;

  /// Ancho de la columna de Publicar. Las otras cuatro se reparten el resto.
  static const anchoCentro = 64.0;

  static const _margenPastilla = 5.0;
  static const _tamanoBotonCentral = 58.0;

  // Una entrada por sección con página, en el orden del PageView.
  static const _destinos = [
    _Destino(
      IndicesNavegacion.inicio,
      Icons.home_outlined,
      Icons.home_rounded,
      'Inicio',
    ),
    _Destino(
      IndicesNavegacion.locales,
      Icons.storefront_outlined,
      Icons.storefront_rounded,
      'Locales',
    ),
    _Destino(
      IndicesNavegacion.partners,
      Icons.handshake_outlined,
      Icons.handshake_rounded,
      'Partners',
    ),
    _Destino(
      IndicesNavegacion.perfil,
      Icons.person_outline_rounded,
      Icons.person_rounded,
      'Perfil',
    ),
  ];

  /// Valor entre dos posiciones guardadas, siguiendo la sección fraccionaria.
  static double _entre(List<double> valores, double seccion) {
    final i = seccion.floor().clamp(0, valores.length - 2);
    return valores[i] + (valores[i + 1] - valores[i]) * (seccion - i);
  }

  @override
  Widget build(BuildContext context) {
    final colorBarra = context.colorTarjeta(ConfiguracionTema.cremaSuperficie);
    final reducir = MediaQuery.disableAnimationsOf(context);

    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          // El alto incluye lo que sobresale Publicar: fuera de los límites
          // del widget no se recibirían toques.
          child: SizedBox(
            height: alturaCapsula + saliente,
            child: LayoutBuilder(
              builder: (context, restricciones) {
                final anchoLado =
                    (restricciones.maxWidth - anchoCentro) /
                    IndicesNavegacion.secciones;
                // Izquierda de cada una de las cinco columnas del botón.
                final izquierdas = [
                  0.0,
                  anchoLado,
                  anchoLado * 2,
                  anchoLado * 2 + anchoCentro,
                  anchoLado * 3 + anchoCentro,
                ];
                // Las del PageView, sin el centro.
                final izquierdasSecciones = [
                  for (final d in _destinos) izquierdas[d.indice],
                ];

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: alturaCapsula,
                      child: RepaintBoundary(
                        child: _Capsula(color: colorBarra),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: alturaCapsula,
                      child: RepaintBoundary(
                        child: ValueListenableBuilder<double>(
                          valueListenable: pagina,
                          builder: (context, valor, _) {
                            final seccion =
                                IndicesNavegacion.seccionFraccionaria(valor);
                            final izquierdaPastilla = _entre(
                              izquierdasSecciones,
                              seccion,
                            );
                            final centroPastilla =
                                izquierdaPastilla + anchoLado / 2;
                            // Al cruzar la columna de Publicar la pastilla se
                            // apaga: pasa por debajo del botón y reaparece al
                            // otro lado, en vez de asomar bajo él.
                            final alcance = (anchoLado + anchoCentro) / 2;
                            final distanciaAlCentro =
                                (centroPastilla -
                                        (izquierdas[IndicesNavegacion
                                                .publicar] +
                                            anchoCentro / 2))
                                    .abs();
                            final opacidad =
                                ((distanciaAlCentro / alcance - .15) / .6)
                                    .clamp(0.0, 1.0);
                            return Stack(
                              children: [
                                Positioned(
                                  key: clavePastilla,
                                  left: izquierdaPastilla + _margenPastilla,
                                  top: _margenPastilla,
                                  width: anchoLado - _margenPastilla * 2,
                                  height: alturaCapsula - _margenPastilla * 2,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: ConfiguracionTema.naranjaCoral
                                          .withValues(alpha: opacidad),
                                      borderRadius: BorderRadius.circular(32),
                                    ),
                                  ),
                                ),
                                for (var i = 0; i < _destinos.length; i++)
                                  Positioned(
                                    left: izquierdasSecciones[i],
                                    width: anchoLado,
                                    top: 0,
                                    bottom: 0,
                                    child: _BotonDestino(
                                      destino: _destinos[i],
                                      seleccionado:
                                          indice == _destinos[i].indice,
                                      // Cuánto de la pastilla está sobre este
                                      // botón: 1 si la tiene encima, 0 si
                                      // está a un botón o más de distancia.
                                      intensidad:
                                          (1 -
                                                  (centroPastilla -
                                                              (izquierdasSecciones[i] +
                                                                  anchoLado /
                                                                      2))
                                                          .abs() /
                                                      anchoLado)
                                              .clamp(0.0, 1.0),
                                      reducirMovimiento: reducir,
                                      alPresionar: () =>
                                          alSeleccionar(_destinos[i].indice),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    Positioned(
                      left: izquierdas[IndicesNavegacion.publicar],
                      width: anchoCentro,
                      top: 0,
                      bottom: 0,
                      child: _BotonPublicar(
                        colorAnillo: colorBarra,
                        reducirMovimiento: reducir,
                        alPresionar: () =>
                            alSeleccionar(IndicesNavegacion.publicar),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Destino {
  const _Destino(this.indice, this.icono, this.iconoActivo, this.etiqueta);

  final int indice;
  final IconData icono;
  final IconData iconoActivo;
  final String etiqueta;
}

/// La cápsula de fondo. Estática: lleva sombra y no debe repintarse.
class _Capsula extends StatelessWidget {
  const _Capsula({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(BarraPrincipal.alturaCapsula / 2),
      border: Border.all(
        color: context.segunTema(
          ConfiguracionTema.salviaClara,
          ConfiguracionTema.bordeOscuro,
        ),
      ),
      boxShadow: [
        BoxShadow(
          color: context.segunTema(
            const Color(0x33474646),
            const Color(0x66000000),
          ),
          blurRadius: 16,
          offset: const Offset(0, 5),
        ),
      ],
    ),
  );
}

/// Etiqueta de un botón: una sola línea que se encoge antes que cortarse
/// (a 320 px de ancho cada botón mide unos 57 dp).
class _Etiqueta extends StatelessWidget {
  const _Etiqueta({
    required this.texto,
    required this.color,
    required this.peso,
  });

  final String texto;
  final Color color;
  final FontWeight peso;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        texto,
        maxLines: 1,
        style: TextStyle(
          color: color,
          fontFamily: 'Nunito',
          fontSize: 11,
          height: 1.3,
          fontWeight: peso,
        ),
      ),
    ),
  );
}

/// Un botón de sección. Su color y tamaño siguen [intensidad], no un estado
/// de sí/no, para acompañar a la pastilla mientras se arrastra.
class _BotonDestino extends StatelessWidget {
  const _BotonDestino({
    required this.destino,
    required this.seleccionado,
    required this.intensidad,
    required this.reducirMovimiento,
    required this.alPresionar,
  });

  final _Destino destino;
  final bool seleccionado;
  final double intensidad;
  final bool reducirMovimiento;
  final VoidCallback alPresionar;

  @override
  Widget build(BuildContext context) {
    final colorInactivo = context.colorTexto;
    final activo = intensidad > .5;
    return Semantics(
      button: true,
      selected: seleccionado,
      label: destino.etiqueta,
      onTap: alPresionar,
      excludeSemantics: true,
      child: _Pulsable(
        escalaPresionado: .9,
        reducirMovimiento: reducirMovimiento,
        alPresionar: alPresionar,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.scale(
              scale: 1 + .08 * intensidad,
              child: Icon(
                activo ? destino.iconoActivo : destino.icono,
                size: 25,
                color: Color.lerp(
                  colorInactivo,
                  ConfiguracionTema.blancoSuave,
                  intensidad,
                ),
              ),
            ),
            const SizedBox(height: 3),
            _Etiqueta(
              texto: destino.etiqueta,
              color:
                  Color.lerp(
                    colorInactivo,
                    ConfiguracionTema.azulNoche,
                    intensidad,
                  ) ??
                  colorInactivo,
              peso: activo ? FontWeight.w700 : FontWeight.w500,
            ),
          ],
        ),
      ),
    );
  }
}

/// El botón central: cuadrado redondeado naranja con un "+", más grande que
/// los demás y asomando por encima de la cápsula. Un anillo del color de la
/// barra lo separa del contenido que pasa por detrás.
class _BotonPublicar extends StatelessWidget {
  const _BotonPublicar({
    required this.colorAnillo,
    required this.reducirMovimiento,
    required this.alPresionar,
  });

  final Color colorAnillo;
  final bool reducirMovimiento;
  final VoidCallback alPresionar;

  @override
  Widget build(BuildContext context) {
    const lado = BarraPrincipal._tamanoBotonCentral;
    return Semantics(
      button: true,
      label: 'Publicar',
      onTap: alPresionar,
      excludeSemantics: true,
      child: _Pulsable(
        escalaPresionado: .88,
        reducirMovimiento: reducirMovimiento,
        alPresionar: alPresionar,
        // Se encoge hacia el botón y no hacia el centro de la columna.
        alineacion: const Alignment(0, -.34),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: 0,
              left: (BarraPrincipal.anchoCentro - lado) / 2,
              width: lado,
              height: lado,
              // Lleva sombra: en su capa no se repinta al encogerse.
              child: RepaintBoundary(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: ConfiguracionTema.naranjaCoral,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: colorAnillo, width: 3),
                    boxShadow: [
                      BoxShadow(
                        color: ConfiguracionTema.naranjaCoral.withValues(
                          alpha: .38,
                        ),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.add_rounded,
                      size: 34,
                      color: ConfiguracionTema.blancoSuave,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              // Misma altura que las etiquetas de los otros botones.
              bottom: 14,
              child: _Etiqueta(
                texto: 'Publicar',
                color: context.colorTexto,
                peso: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Zona tocable que se encoge un poco mientras el dedo está encima y vuelve
/// con un pequeño rebote. Solo escala la capa: no repinta lo de dentro.
class _Pulsable extends StatefulWidget {
  const _Pulsable({
    required this.escalaPresionado,
    required this.reducirMovimiento,
    required this.alPresionar,
    required this.child,
    this.alineacion = Alignment.center,
  });

  final double escalaPresionado;
  final bool reducirMovimiento;
  final VoidCallback alPresionar;
  final Alignment alineacion;
  final Widget child;

  @override
  State<_Pulsable> createState() => _PulsableState();
}

class _PulsableState extends State<_Pulsable> {
  bool _abajo = false;

  void _cambiar(bool abajo) {
    if (_abajo != abajo) setState(() => _abajo = abajo);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: (_) => _cambiar(true),
    onTapUp: (_) => _cambiar(false),
    onTapCancel: () => _cambiar(false),
    onTap: widget.alPresionar,
    child: AnimatedScale(
      scale: _abajo ? widget.escalaPresionado : 1,
      alignment: widget.alineacion,
      duration: widget.reducirMovimiento
          ? Duration.zero
          : Duration(milliseconds: _abajo ? 90 : 240),
      curve: _abajo ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    ),
  );
}
