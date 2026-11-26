import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../modelos/modelos_pro.dart';
import 'marca_pro.dart';

/// Un tramo del gráfico de barras: un día, una semana, un mes o una hora.
class TramoGraficoPro {
  const TramoGraficoPro({
    required this.etiqueta,
    required this.detalle,
    required this.ingresos,
    this.ganancia,
  });

  /// Lo que va debajo de la barra (puede quedar vacío si no entra).
  final String etiqueta;

  /// Lo que se lee arriba al tocarla: "jueves 21", "semana del 3/11".
  final String detalle;
  final double ingresos;

  /// Nula cuando no se sabe por tramo (por hora, por ejemplo).
  final double? ganancia;
}

/// Barras de lo vendido con lo ganado adentro, en dorado. Se toca una barra
/// para leer sus números.
class GraficoVentasPro extends StatefulWidget {
  const GraficoVentasPro({required this.tramos, super.key});

  final List<TramoGraficoPro> tramos;

  @override
  State<GraficoVentasPro> createState() => _GraficoVentasProState();
}

class _GraficoVentasProState extends State<GraficoVentasPro> {
  int? _elegido;

  @override
  void didUpdateWidget(GraficoVentasPro anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.tramos.length != widget.tramos.length) _elegido = null;
  }

  int? get _masAlto {
    if (widget.tramos.every((tramo) => tramo.ingresos == 0)) return null;
    var indice = 0;
    for (var i = 1; i < widget.tramos.length; i++) {
      if (widget.tramos[i].ingresos > widget.tramos[indice].ingresos) {
        indice = i;
      }
    }
    return indice;
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final tramos = widget.tramos;
    final indice = _elegido ?? _masAlto;
    final tramo = indice == null ? null : tramos[indice];
    final conGanancia = tramos.any((tramo) => tramo.ganancia != null);

    return TarjetaPro(
      relleno: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Alto mínimo y no fijo: con la letra agrandada del teléfono las
          // dos líneas no entraban en 40.
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: tramo == null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Sin ventas en este periodo',
                      style: TextStyle(color: colores.textoSuave),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _elegido == null
                            ? 'Lo mejor: ${tramo.detalle}'
                            : tramo.detalle,
                        style: TextStyle(
                          color: colores.textoSuave,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: bs(tramo.ingresos),
                              style: TextStyle(
                                color: colores.texto,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            TextSpan(
                              text: ' vendido',
                              style: TextStyle(color: colores.textoSuave),
                            ),
                            if (tramo.ganancia != null) ...[
                              TextSpan(
                                text: '  ·  ${bs(tramo.ganancia!)}',
                                style: TextStyle(
                                  color: ColoresPro.of(context).acentoTexto,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              TextSpan(
                                text: ' ganado',
                                style: TextStyle(color: colores.textoSuave),
                              ),
                            ],
                          ],
                        ),
                        style: const TextStyle(fontSize: 14),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 150,
            child: LayoutBuilder(
              builder: (context, medidas) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: tramos.isEmpty
                    ? null
                    : (toque) {
                        final ancho = medidas.maxWidth / tramos.length;
                        final i = (toque.localPosition.dx / ancho)
                            .floor()
                            .clamp(0, tramos.length - 1);
                        setState(() => _elegido = _elegido == i ? null : i);
                      },
                child: TweenAnimationBuilder<double>(
                  key: ValueKey(tramos.length),
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutCubic,
                  builder: (context, avance, _) => CustomPaint(
                    size: Size(medidas.maxWidth, 150),
                    painter: _PintorBarras(
                      tramos: tramos,
                      avance: avance,
                      elegido: _elegido,
                      colorBarra: colores.barra,
                      colorGanado: colores.acento,
                      colorLinea: colores.borde,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final tramo in tramos)
                Expanded(
                  child: Text(
                    tramo.etiqueta,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    softWrap: false,
                    style: TextStyle(
                      color: colores.textoSuave,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (conGanancia) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                _Leyenda(color: colores.barra, texto: 'Vendido'),
                const SizedBox(width: 16),
                _Leyenda(color: ColoresPro.of(context).acento, texto: 'Ganado'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Leyenda extends StatelessWidget {
  const _Leyenda({required this.color, required this.texto});

  final Color color;
  final String texto;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        texto,
        style: TextStyle(
          color: ColoresPro.of(context).textoSuave,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _PintorBarras extends CustomPainter {
  const _PintorBarras({
    required this.tramos,
    required this.avance,
    required this.elegido,
    required this.colorBarra,
    required this.colorGanado,
    required this.colorLinea,
  });

  final List<TramoGraficoPro> tramos;
  final double avance;
  final int? elegido;
  final Color colorBarra;
  final Color colorGanado;
  final Color colorLinea;

  @override
  void paint(Canvas canvas, Size size) {
    if (tramos.isEmpty) return;
    final maximo = tramos.fold<double>(
      0,
      (m, tramo) => math.max(m, tramo.ingresos),
    );

    // Dos líneas de guía: la mitad y el tope.
    final guia = Paint()
      ..color = colorLinea
      ..strokeWidth = 1;
    for (final fraccion in const [.5, 1.0]) {
      final y = size.height - (size.height - 6) * fraccion;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guia);
    }
    if (maximo <= 0) return;

    final ancho = size.width / tramos.length;
    final grosor = math.min(26.0, math.max(3.0, ancho * .62));
    final radio = Radius.circular(math.min(7, grosor / 2.2));
    final pintura = Paint();

    for (var i = 0; i < tramos.length; i++) {
      final tramo = tramos[i];
      if (tramo.ingresos <= 0) continue;
      final atenuada = elegido != null && elegido != i;
      final x = ancho * i + (ancho - grosor) / 2;
      final alto = (size.height - 6) * (tramo.ingresos / maximo) * avance;
      final alturaMinima = math.max(alto, 3.0);

      pintura.color = atenuada
          ? colorBarra.withValues(alpha: colorBarra.a * .45)
          : colorBarra;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, size.height - alturaMinima, grosor, alturaMinima),
          topLeft: radio,
          topRight: radio,
          bottomLeft: const Radius.circular(2),
          bottomRight: const Radius.circular(2),
        ),
        pintura,
      );

      final ganancia = tramo.ganancia;
      if (ganancia != null && ganancia > 0) {
        final altoGanancia = math.min(
          alturaMinima,
          (size.height - 6) * (ganancia / maximo) * avance,
        );
        pintura.color = atenuada
            ? colorGanado.withValues(alpha: .4)
            : colorGanado;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, size.height - altoGanancia, grosor, altoGanancia),
            topLeft: radio,
            topRight: radio,
            bottomLeft: const Radius.circular(2),
            bottomRight: const Radius.circular(2),
          ),
          pintura,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PintorBarras anterior) =>
      anterior.avance != avance ||
      anterior.elegido != elegido ||
      anterior.tramos != tramos ||
      anterior.colorBarra != colorBarra ||
      anterior.colorGanado != colorGanado;
}

/// Días de la semana por horas: dónde se juntan las ventas. Cuanto más
/// dorado, más se vendió.
class MapaCalorPro extends StatelessWidget {
  const MapaCalorPro({required this.celdas, super.key});

  final List<CeldaHoraPro> celdas;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final horasConVentas = celdas.map((celda) => celda.hora);
    final desde = math.min(7, horasConVentas.fold(23, math.min));
    final hasta = math.max(22, horasConVentas.fold(0, math.max));
    final columnas = hasta - desde + 1;
    final maximo = celdas.fold<double>(
      0,
      (m, celda) => math.max(m, celda.ingresos),
    );
    final porCelda = {
      for (final celda in celdas) (celda.dia, celda.hora): celda.ingresos,
    };

    return TarjetaPro(
      relleno: const EdgeInsets.fromLTRB(14, 16, 16, 14),
      child: Column(
        children: [
          for (var dia = 1; dia <= 7; dia++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    child: Text(
                      iniciales[dia - 1],
                      style: TextStyle(
                        color: colores.textoSuave,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  for (var hora = desde; hora <= hasta; hora++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.2),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: _Celda(
                            intensidad: maximo <= 0
                                ? 0
                                : (porCelda[(dia, hora)] ?? 0) / maximo,
                            vacia: colores.tarjetaAlta,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 2),
          Row(
            children: [
              const SizedBox(width: 18),
              for (var hora = desde; hora <= hasta; hora++)
                Expanded(
                  child: Text(
                    hora % 3 == 0 || columnas <= 8 ? '$hora' : '',
                    textAlign: TextAlign.center,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: TextStyle(
                      color: colores.textoSuave,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Celda extends StatelessWidget {
  const _Celda({required this.intensidad, required this.vacia});

  final double intensidad;
  final Color vacia;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: intensidad <= 0
          ? vacia.withValues(alpha: vacia.a * .7)
          // El mejor momento, en naranja; el resto, del morado tenue al
          // Morado U.
          : intensidad >= .999
          ? ColoresPro.of(context).acento
          : Color.lerp(
              ColoresPro.of(context).principal.withValues(alpha: .2),
              ColoresPro.of(context).principal,
              math.sqrt(intensidad),
            ),
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

/// Cuánto entró por la app y cuánto en mano.
class BarraCanalesPro extends StatelessWidget {
  const BarraCanalesPro({
    required this.porApp,
    required this.enMano,
    super.key,
  });

  final double porApp;
  final double enMano;

  @override
  Widget build(BuildContext context) {
    final total = porApp + enMano;
    final fraccionApp = total <= 0 ? .5 : porApp / total;
    return TarjetaPro(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  if (fraccionApp > 0)
                    Expanded(
                      flex: (fraccionApp * 1000).round().clamp(1, 1000),
                      child: ColoredBox(
                        color: ColoresPro.of(context).principal,
                      ),
                    ),
                  if (fraccionApp < 1)
                    Expanded(
                      flex: ((1 - fraccionApp) * 1000).round().clamp(1, 1000),
                      child: ColoredBox(color: ColoresPro.of(context).acento),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _DatoCanal(
                  color: ColoresPro.of(context).principal,
                  titulo: 'Por la app',
                  valor: bs(porApp),
                ),
              ),
              Expanded(
                child: _DatoCanal(
                  color: ColoresPro.of(context).acento,
                  titulo: 'En mano',
                  valor: bs(enMano),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DatoCanal extends StatelessWidget {
  const _DatoCanal({
    required this.color,
    required this.titulo,
    required this.valor,
  });

  final Color color;
  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: TextStyle(color: colores.textoSuave, fontSize: 11.5),
              ),
              Text(
                valor,
                style: TextStyle(
                  color: colores.texto,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
