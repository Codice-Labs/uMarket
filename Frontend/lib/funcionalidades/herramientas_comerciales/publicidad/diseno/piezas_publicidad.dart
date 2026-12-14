import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/animaciones/escala_al_presionar.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../modelos/modelos_publicidad.dart';

/// El contenido que el local eligió para su anuncio: la foto real, o una
/// tarjeta de video con su nombre (sin reproductor: no se agregan
/// dependencias para eso).
class VistaContenido extends StatelessWidget {
  const VistaContenido({
    required this.contenido,
    required this.tamano,
    this.radio = 18,
    this.hero,
    this.alto,
    super.key,
  });

  final ContenidoAnuncio contenido;
  final double tamano;
  final double? alto;
  final double radio;
  final String? hero;

  @override
  Widget build(BuildContext context) {
    final escala = MediaQuery.devicePixelRatioOf(context);
    final ancho = (tamano * escala).round();
    // Sin imagen (un video) o si no se pudo leer: el nombre del archivo.
    final archivo = ColoredBox(
      color: ConfiguracionTema.grafito,
      child: Center(
        child: Text(
          contenido.nombreArchivo,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ),
    );
    final Widget imagen = switch (contenido) {
      ContenidoAnuncio(:final bytes?) => Image.memory(
        bytes,
        fit: BoxFit.cover,
        cacheWidth: ancho,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => archivo,
      ),
      ContenidoAnuncio(:final asset?) => Image.asset(
        asset,
        fit: BoxFit.cover,
        cacheWidth: ancho,
        errorBuilder: (_, _, _) => archivo,
      ),
      _ => archivo,
    };
    final caja = ClipRRect(
      borderRadius: BorderRadius.circular(radio),
      child: SizedBox(
        width: tamano,
        height: alto ?? tamano,
        child: Stack(
          fit: StackFit.expand,
          children: [
            imagen,
            if (contenido.esVideo)
              const Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0x99000000),
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return hero == null ? caja : Hero(tag: hero!, child: caja);
  }
}

/// Un color por estado: el de siempre para lo que circula, ámbar para lo
/// que espera, apagado para lo pausado.
Color colorEstadoCampana(BuildContext context, EstadoCampana estado) =>
    switch (estado) {
      EstadoCampana.circulando => colorExito(context),
      EstadoCampana.esperando => colorAtencion(context),
      EstadoCampana.pausada => context.colorTextoSuave,
      EstadoCampana.finalizada => context.colorTexto,
    };

/// "09:00 a 10:00".
String franjaTexto(int hora) => '${horaTexto(hora)} a ${horaTexto(hora + 1)}';

/// Reloj circular: cuánto le queda a la hora en curso. Se pinta con un
/// solo CustomPaint y la hora llega de afuera: ningún reloj tiene su propio
/// temporizador.
class RelojFranja extends StatelessWidget {
  const RelojFranja({
    required this.campana,
    required this.ahora,
    this.tamano = 58,
    super.key,
  });

  final Campana campana;
  final DateTime ahora;
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final estado = campana.estadoEn(ahora);
    final color = colorEstadoCampana(context, estado);
    final restante = campana.restante(ahora);
    final fraccion = restante == null ? 0.0 : restante.inSeconds / 3600;
    final (arriba, abajo) = switch (estado) {
      EstadoCampana.circulando => ('${restante!.inMinutes + 1}', 'min'),
      EstadoCampana.esperando => (
        horaTexto(campana.proximaFranja(ahora) ?? campana.franjas.first),
        'empieza',
      ),
      EstadoCampana.pausada => ('', ''),
      EstadoCampana.finalizada => ('', ''),
    };
    return Semantics(
      label: switch (estado) {
        EstadoCampana.circulando =>
          'Quedan ${restante!.inMinutes + 1} minutos de esta hora',
        EstadoCampana.esperando => 'Empieza a las $arriba',
        _ => estado.etiqueta,
      },
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: tamano,
        child: RepaintBoundary(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: fraccion),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, valor, hijo) => CustomPaint(
              painter: _PintorReloj(
                fraccion: valor,
                color: color,
                fondo: context.colorTexto.withValues(alpha: .09),
              ),
              child: hijo,
            ),
            child: Center(
              child: estado == EstadoCampana.pausada
                  ? Icon(Icons.pause_rounded, color: color, size: 24)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          arriba,
                          style: TextStyle(
                            color: context.colorTexto,
                            fontSize: estado == EstadoCampana.circulando
                                ? 17
                                : 12.5,
                            fontWeight: FontWeight.w900,
                            height: 1,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          abajo,
                          style: TextStyle(
                            color: context.colorTextoSuave,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PintorReloj extends CustomPainter {
  const _PintorReloj({
    required this.fraccion,
    required this.color,
    required this.fondo,
  });

  final double fraccion;
  final Color color;
  final Color fondo;

  @override
  void paint(Canvas canvas, Size size) {
    const grosor = 5.0;
    final rect = (Offset.zero & size).deflate(grosor / 2);
    final pincel = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, pincel..color = fondo);
    if (fraccion > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * fraccion.clamp(0.0, 1.0),
        false,
        pincel..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_PintorReloj viejo) =>
      viejo.fraccion != fraccion ||
      viejo.color != color ||
      viejo.fondo != fondo;
}

/// Las horas del día de una campaña; la que circula, marcada.
class FranjasDelDia extends StatelessWidget {
  const FranjasDelDia({required this.campana, required this.ahora, super.key});

  final Campana campana;
  final DateTime ahora;

  @override
  Widget build(BuildContext context) {
    final actual = campana.franjaActual(ahora);
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (final h in campana.franjas)
          _Hora(
            texto:
                '${h.toString().padLeft(2, '0')}–${(h + 1).toString().padLeft(2, '0')}',
            activa: h == actual,
            pasada: !campana.inicioDe(h + 1).isAfter(ahora),
          ),
      ],
    );
  }
}

class _Hora extends StatelessWidget {
  const _Hora({
    required this.texto,
    required this.activa,
    required this.pasada,
  });

  final String texto;
  final bool activa;
  final bool pasada;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 250),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      color: activa
          ? colorExito(
              context,
            ).withValues(alpha: context.temaOscuro ? .22 : .14)
          : context.colorTexto.withValues(alpha: .06),
    ),
    child: Text(
      texto,
      style: TextStyle(
        color: activa
            ? colorExito(context)
            : pasada
            ? context.colorTextoSuave.withValues(alpha: .6)
            : context.colorTextoSuave,
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        decoration: pasada && !activa ? TextDecoration.lineThrough : null,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// Un anuncio en "Mis anuncios": imagen, nombre, estado, reloj y horas.
class TarjetaAnuncio extends StatelessWidget {
  const TarjetaAnuncio({
    required this.campana,
    required this.ahora,
    required this.alTocar,
    super.key,
  });

  final Campana campana;
  final DateTime ahora;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final estado = campana.estadoEn(ahora);
    final color = colorEstadoCampana(context, estado);
    final actual = campana.franjaActual(ahora);
    final proxima = campana.proximaFranja(ahora);
    final linea = switch (estado) {
      EstadoCampana.circulando =>
        'Termina a las ${horaTexto(actual! + 1)}'
            '${proxima != null ? '. Vuelve a las ${horaTexto(proxima)}' : ''}',
      EstadoCampana.esperando => 'Empieza a las ${horaTexto(proxima!)}',
      EstadoCampana.pausada =>
        proxima != null
            ? 'Al reanudar, sigue a las ${horaTexto(proxima)}'
            : 'Sin horas pendientes hoy',
      EstadoCampana.finalizada => 'Terminó',
    };
    return EscalaAlPresionar(
      builder: (context, alResaltar) => Material(
        color: context.colorTarjeta(),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            RetroalimentacionHaptica.seleccion();
            alTocar();
          },
          onHighlightChanged: alResaltar,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VistaContenido(
                  contenido: campana.contenido,
                  // En un teléfono de 320 la foto cede lugar al nombre.
                  tamano: MediaQuery.sizeOf(context).width < 360 ? 60 : 74,
                  hero: 'campana-${campana.id}',
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        campana.nombre,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colorTexto,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      // En 320 px "Esperando horario" no entra entera: se achica.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: PastillaTexto(estado.etiqueta, color: color),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        linea,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.colorTextoSuave,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FranjasDelDia(campana: campana, ahora: ahora),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                RelojFranja(campana: campana, ahora: ahora),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Elegir un paquete y recargar. En la vista previa no cobra nada: suma los
/// créditos y lo dice.
Future<PaqueteCreditos?> elegirRecarga(
  BuildContext context,
  List<PaqueteCreditos> paquetes,
) => showModalBottomSheet<PaqueteCreditos>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: context.colorTarjeta(ConfiguracionTema.fondo),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
  ),
  builder: (_) => _HojaRecarga(paquetes),
);

class _HojaRecarga extends StatefulWidget {
  const _HojaRecarga(this.paquetes);

  final List<PaqueteCreditos> paquetes;

  @override
  State<_HojaRecarga> createState() => _HojaRecargaState();
}

class _HojaRecargaState extends State<_HojaRecarga> {
  late int _elegido = widget.paquetes
      .indexWhere((p) => p.recomendado)
      .clamp(0, widget.paquetes.length - 1);

  @override
  Widget build(BuildContext context) {
    final elegido = widget.paquetes[_elegido];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Recargar créditos',
            style: TextStyle(
              color: context.colorTexto,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Una hora de publicidad cuesta 10 créditos.',
            style: TextStyle(color: context.colorTextoSuave, fontSize: 13.5),
          ),
          const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, p) in widget.paquetes.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: _Paquete(
                      paquete: p,
                      elegido: i == _elegido,
                      alTocar: () {
                        RetroalimentacionHaptica.seleccion();
                        setState(() => _elegido = i);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          BotonPrincipalAncho(
            texto:
                'Recargar ${formatoMiles(elegido.total)} créditos por '
                '${formatoBs(elegido.precioBs)}',
            alTocar: () => Navigator.of(context).pop(elegido),
          ),
          const SizedBox(height: 10),
          const Center(
            child: AvisoDatosEjemplo(texto: 'Vista previa: no se cobra nada'),
          ),
        ],
      ),
    );
  }
}

class _Paquete extends StatelessWidget {
  const _Paquete({
    required this.paquete,
    required this.elegido,
    required this.alTocar,
  });

  final PaqueteCreditos paquete;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: elegido,
    button: true,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: context.colorTarjeta(),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: elegido ? context.colorTexto : Colors.transparent,
          width: 2,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: alTocar,
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 20,
                  child: paquete.recomendado
                      ? PastillaTexto('Popular', color: colorAtencion(context))
                      : null,
                ),
                const SizedBox(height: 8),
                Text(
                  formatoMiles(paquete.creditos),
                  style: TextStyle(
                    color: context.colorTexto,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (paquete.regalo > 0)
                  Text(
                    '+${paquete.regalo} de regalo',
                    style: TextStyle(
                      color: colorExito(context),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                const Spacer(),
                const SizedBox(height: 10),
                Text(
                  formatoBs(paquete.precioBs),
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
