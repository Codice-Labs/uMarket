import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/estados_aplicacion/esqueleto_carga.dart';
import '../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';

/// Piezas comunes de Publicidad, Partners y Mis finanzas: la misma familia
/// visual en las tres, con la paleta y la letra de siempre.

// ------------------------------------------------------------ Formatos

/// 1250 → "1.250".
String formatoMiles(int valor) {
  final texto = valor.abs().toString();
  final partes = <String>[];
  for (var fin = texto.length; fin > 0; fin -= 3) {
    partes.insert(0, texto.substring(fin - 3 < 0 ? 0 : fin - 3, fin));
  }
  return '${valor < 0 ? '-' : ''}${partes.join('.')}';
}

/// 18.4 → "18,40" (coma decimal, como se escribe aquí).
String formatoDecimal(double valor, {int decimales = 1}) =>
    valor.toStringAsFixed(decimales).replaceAll('.', ',');

/// 18.4 → "Bs 18,40"; 1840 → "Bs 1.840".
String formatoBs(double valor) => valor == valor.roundToDouble()
    ? 'Bs ${formatoMiles(valor.round())}'
    : 'Bs ${formatoDecimal(valor, decimales: 2)}';

/// "Hoy", "Ayer" o "Hace 5 días".
String haceCuanto(DateTime fecha, {DateTime? ahora}) {
  final hoy = DateUtils.dateOnly(ahora ?? DateTime.now());
  final dias = hoy.difference(DateUtils.dateOnly(fecha)).inDays;
  return switch (dias) {
    <= 0 => 'Hoy',
    1 => 'Ayer',
    _ => 'Hace $dias días',
  };
}

const diasCortos = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
const diasLargos = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

/// "Hoy", "Mañana" o "Jue 12".
String nombreDia(DateTime fecha, {DateTime? ahora}) {
  final hoy = DateUtils.dateOnly(ahora ?? DateTime.now());
  final dias = DateUtils.dateOnly(fecha).difference(hoy).inDays;
  if (dias == 0) return 'Hoy';
  if (dias == 1) return 'Mañana';
  return '${diasCortos[fecha.weekday - 1]} ${fecha.day}';
}

String horaTexto(int hora) => '${hora.toString().padLeft(2, '0')}:00';

// ------------------------------------------------------------ Colores

Color colorExito(BuildContext context) => context.segunTema(
  ConfiguracionTema.interruptorActivo,
  const Color(0xFF6EE7A0),
);

/// Ámbar tostado en claro (el dorado sobre crema no se leía).
Color colorAtencion(BuildContext context) => context.segunTema(
  const Color(0xFFB7791F),
  ConfiguracionTema.amarilloDorado,
);

Color colorAlerta(BuildContext context) =>
    context.segunTema(ConfiguracionTema.naranjaCoral, const Color(0xFFFF8A65));

// ------------------------------------------------------------ Bloques

/// La superficie donde va cada bloque.
class PanelComercial extends StatelessWidget {
  const PanelComercial({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color ?? context.colorTarjeta(),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// Un panel que se toca: se hunde un poco y abre algo.
class PanelTocable extends StatelessWidget {
  const PanelTocable({
    required this.child,
    required this.alTocar,
    this.padding = const EdgeInsets.all(16),
    this.color,
    super.key,
  });

  final Widget child;
  final VoidCallback alTocar;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.colorTarjeta(),
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: alTocar,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Título chico que separa bloques, con un enlace opcional a la derecha.
class SubtituloComercial extends StatelessWidget {
  const SubtituloComercial(
    this.texto, {
    this.accion,
    this.alTocarAccion,
    this.arriba = 22,
    super.key,
  });

  final String texto;
  final String? accion;
  final VoidCallback? alTocarAccion;
  final double arriba;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(2, arriba, 2, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            texto,
            style: TextStyle(
              color: context.colorTexto,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        if (accion != null)
          TextButton(
            onPressed: alTocarAccion,
            style: TextButton.styleFrom(
              foregroundColor: context.colorTextoSuave,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(
              accion!,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    ),
  );
}

/// Una cifra con su nombre debajo y, si hace falta, qué significa.
class CifraComercial extends StatelessWidget {
  const CifraComercial({
    required this.valor,
    required this.etiqueta,
    this.nota,
    this.colorNota,
    this.grande = false,
    super.key,
  });

  final String valor;
  final String etiqueta;

  /// Una frase que explica la cifra (nunca un porcentaje suelto).
  final String? nota;
  final Color? colorNota;
  final bool grande;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        valor,
        style: TextStyle(
          color: context.colorTexto,
          fontSize: grande ? 34 : 22,
          fontWeight: FontWeight.w900,
          height: 1.1,
          letterSpacing: grande ? -.5 : 0,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        etiqueta,
        style: TextStyle(color: context.colorTextoSuave, fontSize: 12.5),
      ),
      if (nota != null) ...[
        const SizedBox(height: 6),
        Text(
          nota!,
          style: TextStyle(
            color: colorNota ?? context.colorTextoSuave,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ],
  );
}

/// Una etiqueta corta en forma de píldora.
class PastillaTexto extends StatelessWidget {
  const PastillaTexto(this.texto, {required this.color, super.key});

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: color.withValues(alpha: context.temaOscuro ? .2 : .13),
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      child: Text(
        texto,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

/// Barra de avance redondeada que se llena al aparecer y al cambiar.
class BarraAvance extends StatelessWidget {
  const BarraAvance({
    required this.valor,
    required this.color,
    this.alto = 7,
    super.key,
  });

  /// De 0 a 1.
  final double valor;
  final Color color;
  final double alto;

  @override
  Widget build(BuildContext context) {
    final fondo = context.colorTexto.withValues(alpha: .08);
    return ClipRRect(
      borderRadius: BorderRadius.circular(alto / 2),
      child: SizedBox(
        height: alto,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: valor.clamp(0.0, 1.0)),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, avance, _) =>
              CustomPaint(painter: _PintorBarra(avance, color, fondo)),
        ),
      ),
    );
  }
}

class _PintorBarra extends CustomPainter {
  const _PintorBarra(this.avance, this.color, this.fondo);

  final double avance;
  final Color color;
  final Color fondo;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fondo);
    if (avance <= 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width * avance, size.height),
        Radius.circular(size.height / 2),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_PintorBarra antes) =>
      antes.avance != avance || antes.color != color || antes.fondo != fondo;
}

/// Un número que, al cambiar, cuenta desde el valor anterior hasta el
/// nuevo. Solo se reconstruye el texto.
class ContadorAnimado extends StatelessWidget {
  const ContadorAnimado({
    required this.valor,
    required this.estilo,
    this.formato = formatoMiles,
    super.key,
  });

  final int valor;
  final TextStyle estilo;
  final String Function(int) formato;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: valor.toDouble()),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 650),
    curve: Curves.easeOutCubic,
    builder: (context, actual, _) => Text(
      formato(actual.round()),
      style: estilo.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// Entrada escalonada: el elemento número [orden] aparece un poco después
/// del anterior, una sola vez. Sin controlador propio: un tween por elemento
/// y nada que limpiar.
class AparicionEscalonada extends StatelessWidget {
  const AparicionEscalonada({
    required this.orden,
    required this.child,
    super.key,
  });

  final int orden;
  final Widget child;

  static const _paso = 55;
  static const _base = 320;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final retraso = (orden.clamp(0, 7)) * _paso;
    final total = _base + retraso;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(retraso / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, hijo) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: hijo,
        ),
      ),
    );
  }
}

/// Recuerda que lo que se ve todavía no es real.
class AvisoDatosEjemplo extends StatelessWidget {
  const AvisoDatosEjemplo({this.texto, super.key});

  final String? texto;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.science_outlined, size: 15, color: context.colorTextoSuave),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          texto ?? 'Vista previa con datos de ejemplo',
          style: TextStyle(
            color: context.colorTextoSuave,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

/// Un aviso breve abajo.
void mostrarAviso(BuildContext context, String texto) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto)));
}

/// Las acciones que todavía no hacen nada real: lo dicen en vez de fingir.
void avisarProximamente(BuildContext context, String accion) {
  RetroalimentacionHaptica.seleccion();
  mostrarAviso(context, '$accion estará disponible pronto.');
}

/// El botón principal ancho de una pantalla.
class BotonPrincipalAncho extends StatelessWidget {
  const BotonPrincipalAncho({
    required this.texto,
    required this.alTocar,
    this.icono,
    super.key,
  });

  final String texto;
  final IconData? icono;

  /// null lo deshabilita.
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final estilo = FilledButton.styleFrom(
      backgroundColor: context.colorPrincipal,
      foregroundColor: context.colorSobrePrincipal,
      minimumSize: const Size.fromHeight(54),
      textStyle: const TextStyle(
        fontFamily: 'Nunito',
        fontSize: 15.5,
        fontWeight: FontWeight.w800,
      ),
    );
    return icono == null
        ? FilledButton(onPressed: alTocar, style: estilo, child: Text(texto))
        : FilledButton.icon(
            onPressed: alTocar,
            style: estilo,
            icon: Icon(icono),
            label: Text(texto),
          );
  }
}

/// Carga datos una vez y los muestra con un fundido; mientras, bloques de
/// esqueleto; si falla, un reintento.
class CargaComercial<T> extends StatefulWidget {
  const CargaComercial({
    required this.cargar,
    required this.construir,
    this.bloques = const [132, 92, 92],
    super.key,
  });

  final Future<T> Function() cargar;
  final Widget Function(BuildContext context, T datos) construir;

  /// Alto de cada bloque del esqueleto.
  final List<double> bloques;

  @override
  State<CargaComercial<T>> createState() => _CargaComercialState<T>();
}

class _CargaComercialState<T> extends State<CargaComercial<T>> {
  late Future<T> _datos = widget.cargar();

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _datos,
    builder: (context, estado) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (actual, anteriores) => Stack(
        alignment: Alignment.topCenter,
        children: [...anteriores, ?actual],
      ),
      child: switch (estado) {
        AsyncSnapshot(hasData: true, :final T data) => KeyedSubtree(
          key: const ValueKey('datos'),
          child: widget.construir(context, data),
        ),
        AsyncSnapshot(hasError: true) => _Fallo(
          key: const ValueKey('fallo'),
          alReintentar: () => setState(() => _datos = widget.cargar()),
        ),
        _ => EsqueletoComercial(
          key: const ValueKey('carga'),
          bloques: widget.bloques,
        ),
      },
    ),
  );
}

/// Bloques de carga con el radio de los paneles.
class EsqueletoComercial extends StatelessWidget {
  const EsqueletoComercial({this.bloques = const [132, 54, 92, 92], super.key});

  final List<double> bloques;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (i, alto) in bloques.indexed) ...[
        if (i > 0) const SizedBox(height: 14),
        SizedBox(
          height: alto,
          child: const EsqueletoCarga(
            borderRadius: BorderRadius.all(Radius.circular(22)),
          ),
        ),
      ],
    ],
  );
}

class _Fallo extends StatelessWidget {
  const _Fallo({required this.alReintentar, super.key});

  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) => PanelComercial(
    child: Column(
      children: [
        Text(
          'No se pudieron cargar los datos.',
          style: TextStyle(
            color: context.colorTexto,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: alReintentar,
          child: const Text('Reintentar'),
        ),
      ],
    ),
  );
}

/// Un hueco vacío con una invitación a actuar.
class VacioComercial extends StatelessWidget {
  const VacioComercial({required this.icono, required this.texto, super.key});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) => PanelComercial(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
    child: Row(
      children: [
        Icon(icono, color: context.colorTextoSuave),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            texto,
            style: TextStyle(color: context.colorTextoSuave, height: 1.35),
          ),
        ),
      ],
    ),
  );
}

/// Un selector de dos o tres opciones con la cápsula que se desliza, como la
/// barra de abajo.
class SelectorSegmentado<T> extends StatelessWidget {
  const SelectorSegmentado({
    required this.opciones,
    required this.valor,
    required this.alCambiar,
    super.key,
  });

  final Map<T, String> opciones;
  final T valor;
  final ValueChanged<T> alCambiar;

  @override
  Widget build(BuildContext context) {
    final claves = opciones.keys.toList();
    final elegido = claves.indexOf(valor);
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.colorTarjeta(),
        borderRadius: BorderRadius.circular(21),
      ),
      child: LayoutBuilder(
        builder: (context, limites) {
          final ancho = limites.maxWidth / claves.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                left: ancho * elegido,
                top: 0,
                bottom: 0,
                width: ancho,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colorPrincipal,
                    borderRadius: BorderRadius.circular(17),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (i, clave) in claves.indexed)
                    Expanded(
                      child: Semantics(
                        selected: i == elegido,
                        button: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(17),
                          onTap: () {
                            if (i == elegido) return;
                            RetroalimentacionHaptica.seleccion();
                            alCambiar(clave);
                          },
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              style: TextStyle(
                                fontFamily: 'Nunito',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: i == elegido
                                    ? context.colorSobrePrincipal
                                    : context.colorTextoSuave,
                              ),
                              child: Text(opciones[clave]!, maxLines: 1),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Avatar con iniciales, para personas (Partners).
class AvatarIniciales extends StatelessWidget {
  const AvatarIniciales({
    required this.nombre,
    required this.color,
    this.tamano = 46,
    super.key,
  });

  final String nombre;
  final Color color;
  final double tamano;

  String get _iniciales {
    final partes = nombre.trim().split(RegExp(r'\s+'));
    return partes.take(2).map((p) => p.characters.first).join().toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: tamano,
    height: tamano,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: Text(
      _iniciales,
      style: TextStyle(
        color: Colors.white,
        fontSize: tamano * .36,
        fontWeight: FontWeight.w900,
      ),
    ),
  );
}
