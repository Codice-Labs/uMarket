import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../configuracion_aplicacion/modo_local.dart';

/// Los colores de la marca que identifican a U market Pro: el Morado U que
/// se vuelve Naranja Antojo, pasando por un rosa. Solo para lo que es Pro.
abstract final class GradientePro {
  static const morado = Color(0xFF8A1FFC);
  static const rosa = Color(0xFFD13D9E);
  static const naranja = Color(0xFFFB8905);

  /// Un destello casi durazno: es el brillo que da la vuelta, como en las
  /// cartas legendarias.
  static const destello = Color(0xFFFFE2B0);

  static const lineal = LinearGradient(
    colors: [morado, rosa, naranja],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  /// Para el anillo: da la vuelta entera y cierra sin corte.
  static const circular = SweepGradient(
    colors: [morado, rosa, naranja, rosa, morado],
  );

  /// Los del borde que gira: la marca con el destello en medio.
  static const vuelta = [
    morado,
    rosa,
    naranja,
    destello,
    naranja,
    rosa,
    morado,
  ];
}

/// El paso de todas las insignias Pro: una vuelta cada [vuelta].
///
/// Sale del reloj y no de cada animación, así las de una misma pantalla giran
/// juntas aunque hayan aparecido en momentos distintos.
abstract final class _RitmoPro {
  static const vuelta = Duration(milliseconds: 2800);

  static double get fase {
    final ms = DateTime.now().millisecondsSinceEpoch;
    return (ms % vuelta.inMilliseconds) / vuelta.inMilliseconds;
  }
}

/// Late a cada cuadro mientras la insignia se ve y haya que moverla.
///
/// Quieta si el teléfono pide menos movimiento. Con [RepaintBoundary]: lo
/// que se repinta a cada cuadro es solo la insignia.
class _GiroPro extends StatefulWidget {
  const _GiroPro({required this.builder});

  final Widget Function(BuildContext context, Listenable? latido) builder;

  @override
  State<_GiroPro> createState() => _GiroProState();
}

class _GiroProState extends State<_GiroPro>
    with SingleTickerProviderStateMixin {
  late final _reloj = AnimationController(
    vsync: this,
    duration: _RitmoPro.vuelta,
  );
  bool _animar = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animar =
        PastillaPro.animada &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (_animar) {
      if (!_reloj.isAnimating) _reloj.repeat();
    } else {
      _reloj.stop();
    }
  }

  @override
  void dispose() {
    _reloj.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: widget.builder(context, _animar ? _reloj : null));
}

/// El borde de la marca, girando. Pinta la forma entera: lo de adentro (la
/// pastilla negra o la foto) tapa el centro y queda solo el borde.
class _PintorBordePro extends CustomPainter {
  _PintorBordePro({this.latido, this.circulo = false}) : super(repaint: latido);

  final Listenable? latido;
  final bool circulo;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final giro = latido == null ? 0.0 : _RitmoPro.fase * 2 * math.pi;
    final pintura = Paint()
      ..isAntiAlias = true
      ..shader = SweepGradient(
        colors: GradientePro.vuelta,
        transform: GradientRotation(giro),
      ).createShader(rect);
    if (circulo) {
      canvas.drawOval(rect, pintura);
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
        pintura,
      );
    }
  }

  @override
  bool shouldRepaint(_PintorBordePro anterior) =>
      (anterior.latido == null) != (latido == null) ||
      anterior.circulo != circulo;
}

/// La franja de luz que cruza la pastilla una vez por vuelta, en el primer
/// tramo, y después descansa: brilla sin cansar la vista.
class _PintorBrillo extends CustomPainter {
  _PintorBrillo({this.latido}) : super(repaint: latido);

  final Listenable? latido;

  static const _tramo = .42;

  @override
  void paint(Canvas canvas, Size size) {
    if (latido == null) return;
    final fase = _RitmoPro.fase;
    if (fase > _tramo) return;
    final avance = Curves.easeInOut.transform(fase / _tramo);
    final ancho = size.width * .55;
    final x = -ancho + avance * (size.width + ancho * 2);
    final banda = Rect.fromLTWH(x, 0, ancho, size.height);
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      )
      ..drawRect(
        banda,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: .34),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(banda),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_PintorBrillo anterior) =>
      (anterior.latido == null) != (latido == null);
}

/// La pastilla "PRO" que va junto al nombre, como la de LinkedIn Premium:
/// negra (firme, se ve en fondo claro y oscuro) con el borde de la marca
/// dando vueltas, como las cartas legendarias.
class PastillaPro extends StatelessWidget {
  const PastillaPro({this.alto = 16, super.key});

  final double alto;

  /// Las pruebas la dejan quieta: una animación sin fin no deja que la
  /// pantalla termine de asentarse.
  @visibleForTesting
  static bool animada = true;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Miembro U market Pro',
    child: Semantics(
      label: 'U market Pro',
      child: _GiroPro(
        builder: (context, latido) => SizedBox(
          height: alto,
          child: CustomPaint(
            painter: _PintorBordePro(latido: latido),
            child: Padding(
              padding: EdgeInsets.all(alto * .085),
              child: CustomPaint(
                foregroundPainter: _PintorBrillo(latido: latido),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(alto),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: alto * .34),
                    // Ancho justo para "PRO": dentro de un texto (un
                    // WidgetSpan) algo centrado se estiraba a todo el renglón.
                    child: Align(
                      widthFactor: 1,
                      child: Text(
                        'PRO',
                        maxLines: 1,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: Colors.white,
                          fontFamily: 'Metropolis',
                          fontWeight: FontWeight.w900,
                          fontSize: alto * .54,
                          letterSpacing: alto * .05,
                          height: 1,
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
    ),
  );
}

/// El anillo de la marca alrededor de una foto de perfil, como el de Yango
/// Plus, girando como la pastilla: quien es Pro se reconoce de lejos. Sin
/// Pro, la foto queda igual.
class AnilloPro extends StatelessWidget {
  const AnilloPro({
    required this.activo,
    required this.child,
    this.grosor = 2.4,
    super.key,
  });

  final bool activo;
  final Widget child;
  final double grosor;

  @override
  Widget build(BuildContext context) {
    if (!activo) return child;
    return _GiroPro(
      builder: (context, latido) => CustomPaint(
        painter: _PintorBordePro(latido: latido, circulo: true),
        child: Padding(
          padding: EdgeInsets.all(grosor),
          // La foto no se repinta con cada vuelta del anillo.
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

/// El id de la cuenta con la que se entró, o nulo (sin sesión, en pruebas o
/// en el modo local, donde Supabase no está iniciado).
String? usuarioActualId() {
  if (ModoLocal.activo) return null;
  try {
    return Supabase.instance.client.auth.currentUser?.id;
  } catch (_) {
    return null;
  }
}

/// Quiénes son Pro, para poner la insignia junto a sus nombres.
///
/// Las pantallas preguntan por cada nombre que muestran; los pedidos de un
/// mismo cuadro se juntan en una sola consulta (`quienes_son_pro`) y la
/// respuesta queda guardada mientras la app esté abierta. Cuando llega,
/// avisa y los nombres se redibujan con su insignia.
class InsigniasPro extends ChangeNotifier {
  InsigniasPro._();

  static final instancia = InsigniasPro._();

  final _pro = <String>{};
  final _sabidos = <String>{};
  final _pendientes = <String>{};
  bool _programado = false;
  bool _sinServidor = false;

  /// Si [usuarioId] es Pro. Mientras no se sabe dice que no, y lo pregunta.
  bool esPro(String? usuarioId) {
    if (usuarioId == null || usuarioId.isEmpty) return false;
    if (!_sabidos.contains(usuarioId) && !_sinServidor) {
      _pendientes.add(usuarioId);
      if (!_programado) {
        _programado = true;
        // Al terminar el cuadro: junta todo lo que se pidió mientras tanto.
        scheduleMicrotask(_consultar);
      }
    }
    return _pro.contains(usuarioId);
  }

  Future<void> _consultar() async {
    _programado = false;
    final lote = _pendientes.toList();
    _pendientes.clear();
    if (lote.isEmpty) return;

    final SupabaseClient cliente;
    try {
      if (ModoLocal.activo) throw StateError('modo local');
      cliente = Supabase.instance.client;
    } catch (_) {
      // Sin servidor (pruebas, modo local) no hay a quién preguntar.
      _sinServidor = true;
      return;
    }

    _sabidos.addAll(lote);
    try {
      final respuesta = await cliente.rpc(
        'quienes_son_pro',
        params: {'p_usuarios': lote},
      );
      final antes = _pro.length;
      _pro.addAll(((respuesta as List?) ?? const []).map((id) => '$id'));
      if (_pro.length != antes) notifyListeners();
    } on PostgrestException catch (fallo) {
      // Sin la migración todavía, nadie es Pro: no se vuelve a preguntar.
      if (fallo.code != 'PGRST202') _sabidos.removeAll(lote);
    } catch (_) {
      // Sin red: se vuelve a preguntar la próxima vez que se dibujen.
      _sabidos.removeAll(lote);
    }
  }

  /// Para las pruebas.
  @visibleForTesting
  void fijar(Iterable<String> pro) {
    _pro
      ..clear()
      ..addAll(pro);
    _sabidos.addAll(pro);
    _sinServidor = true;
    notifyListeners();
  }
}
