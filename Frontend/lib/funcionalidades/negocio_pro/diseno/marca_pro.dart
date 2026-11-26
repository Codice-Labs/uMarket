import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/insignias/insignia_pro.dart';

/// Los colores de Pro: los mismos de la app, en claro y en oscuro.
///
/// Pro no es otro mundo dentro de U market: se ve como Mi local, con sus
/// tarjetas crema, el grafito para lo importante y el naranja coral para lo
/// ganado. Lo que lo distingue es la pastilla PRO, nada mas.
class ColoresPro {
  const ColoresPro._(this._oscuro);

  final bool _oscuro;

  static const _clara = ColoresPro._(false);
  static const _oscura = ColoresPro._(true);

  factory ColoresPro.of(BuildContext context) =>
      context.temaOscuro ? _oscura : _clara;

  Color get fondo =>
      _oscuro ? ConfiguracionTema.fondoOscuro : ConfiguracionTema.fondo;

  /// La tarjeta de siempre, como las categorias del inicio.
  Color get tarjeta => _oscuro
      ? ConfiguracionTema.superficieOscura
      : ConfiguracionTema.cremaSuperficie;

  /// Un paso arriba de la tarjeta: chips, iconos, la pestaña elegida.
  Color get tarjetaAlta => _oscuro
      ? ConfiguracionTema.superficieOscuraAlta
      : ConfiguracionTema.crema;

  Color get texto =>
      _oscuro ? ConfiguracionTema.crema : ConfiguracionTema.grafito;

  Color get textoSuave => _oscuro
      ? ConfiguracionTema.textoSecundarioOscuro
      : ConfiguracionTema.grisCalido;

  Color get borde =>
      _oscuro ? ConfiguracionTema.bordeOscuro : const Color(0x1A474646);

  /// La tarjeta grande de lo ganado: grafito, como la de Mis finanzas en
  /// Mi local; en oscuro, el azul noche del encabezado. Oscura en los dos
  /// temas: lo que va encima usa los colores `...SobreHeroe`.
  List<Color> get heroe => _oscuro
      ? const [Color(0xFF30366F), ConfiguracionTema.superficieOscuraAlta]
      : const [Color(0xFF595857), ConfiguracionTema.grafito];

  /// Las barras de lo vendido; lo ganado va en [acento].
  Color get barra =>
      _oscuro ? const Color(0xFF5B6199) : ConfiguracionTema.salviaClara;

  /// Botones y la opcion elegida: grafito como "+ Producto" en Mi local; en
  /// oscuro, crema con letra tinta.
  Color get principal =>
      _oscuro ? ConfiguracionTema.principalOscuro : ConfiguracionTema.grafito;

  /// La letra sobre [principal].
  Color get sobrePrincipal => _oscuro
      ? ConfiguracionTema.sobrePrincipalOscuro
      : ConfiguracionTema.crema;

  /// Enlaces y botones de texto.
  Color get enlace =>
      _oscuro ? ConfiguracionTema.crema : ConfiguracionTema.grafito;

  /// Lo ganado y lo que hay que mirar primero: barras, cifras grandes.
  Color get acento => ConfiguracionTema.naranjaCoral;

  /// El mismo naranja para letra chica, que llegue a 4,5:1 sobre la
  /// tarjeta: el coral puro se queda en 3,4:1.
  Color get acentoTexto =>
      _oscuro ? const Color(0xFFFFB896) : const Color(0xFFC43E12);

  /// Lo que mejora (verde) y lo que falta o empeora (rojo), legibles sobre
  /// el fondo de cada tema. Siempre van con un icono o un signo, no solos.
  Color get sube => _oscuro ? const Color(0xFF5FD3A9) : const Color(0xFF15803D);
  Color get baja => _oscuro ? const Color(0xFFFFA08F) : const Color(0xFFB42318);

  // Sobre la tarjeta grande, que es oscura en los dos temas.
  static const sobreHeroe = ConfiguracionTema.crema;
  static const suaveSobreHeroe = Color(0xFFCFCCC4);
  static const acentoSobreHeroe = Color(0xFFFF8A5C);
  static const subeSobreHeroe = Color(0xFF5FD3A9);
  static const bajaSobreHeroe = Color(0xFFFFA08F);
}

/// Cifras grandes: la Nunito de la app, gruesa y con numeros del mismo
/// ancho para que no bailen al cambiar.
abstract final class EstilosPro {
  static TextStyle cifra(double tamano, {Color? color}) => TextStyle(
    fontWeight: FontWeight.w900,
    fontSize: tamano,
    letterSpacing: -tamano * .02,
    height: 1.08,
    color: color,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// La pastilla "PRO" de la barra: la misma que va junto a los nombres.
class InsigniaPro extends StatelessWidget {
  const InsigniaPro({this.compacta = false, super.key});

  final bool compacta;

  @override
  Widget build(BuildContext context) => PastillaPro(alto: compacta ? 16 : 20);
}

/// Mientras carga: el mismo circulo de la app.
class CargandoPro extends StatelessWidget {
  const CargandoPro({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 34,
    height: 34,
    child: CircularProgressIndicator(
      strokeWidth: 3,
      color: ColoresPro.of(context).principal,
    ),
  );
}

/// La tarjeta de base de las pantallas de Pro: sin borde, como las de Mi
/// local.
class TarjetaPro extends StatelessWidget {
  const TarjetaPro({
    required this.child,
    this.relleno = const EdgeInsets.all(18),
    this.alTocar,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry relleno;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) => Material(
    color: ColoresPro.of(context).tarjeta,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: alTocar,
      child: Padding(padding: relleno, child: child),
    ),
  );
}

class TituloSeccionPro extends StatelessWidget {
  const TituloSeccionPro({
    required this.titulo,
    this.subtitulo,
    this.accion,
    super.key,
  });

  final String titulo;
  final String? subtitulo;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: TextStyle(
                  color: colores.texto,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (subtitulo != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitulo!,
                  style: TextStyle(color: colores.textoSuave, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        ?accion,
      ],
    );
  }
}

/// Cuando todavía no hay nada que mostrar: qué es y cómo empezar.
class VacioPro extends StatelessWidget {
  const VacioPro({
    required this.icono,
    required this.titulo,
    required this.texto,
    this.accion,
    super.key,
  });

  final IconData icono;
  final String titulo;
  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return TarjetaPro(
      relleno: const EdgeInsets.fromLTRB(22, 26, 22, 24),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colores.tarjetaAlta,
              shape: BoxShape.circle,
            ),
            child: Icon(icono, color: colores.texto, size: 26),
          ),
          const SizedBox(height: 14),
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colores.texto,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            texto,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colores.textoSuave,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          if (accion != null) ...[const SizedBox(height: 16), accion!],
        ],
      ),
    );
  }
}

class ErrorPro extends StatelessWidget {
  const ErrorPro({required this.alReintentar, this.mensaje, super.key});

  final VoidCallback alReintentar;
  final String? mensaje;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 44,
            color: ColoresPro.of(context).textoSuave,
          ),
          const SizedBox(height: 12),
          Text(
            mensaje ?? 'No se pudo cargar. Revisa tu conexión.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: alReintentar,
            child: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );
}

/// Un número chico con su etiqueta, para las filas de métricas.
class MetricaPro extends StatelessWidget {
  const MetricaPro({
    required this.etiqueta,
    required this.valor,
    required this.icono,
    super.key,
  });

  final String etiqueta;
  final String valor;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return TarjetaPro(
      relleno: const EdgeInsets.fromLTRB(14, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: colores.tarjetaAlta,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icono, size: 18, color: colores.texto),
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valor,
              maxLines: 1,
              style: EstilosPro.cifra(19, color: colores.texto),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            etiqueta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colores.textoSuave, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
