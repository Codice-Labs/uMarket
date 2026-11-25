import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Los colores de Pro: los de la app (crema, grafito, salvia) más un dorado
/// que marca lo que es Pro y lo que se gana. Funcionan en modo claro y oscuro.
class ColoresPro {
  const ColoresPro._({
    required this.tarjeta,
    required this.tarjetaAlta,
    required this.texto,
    required this.textoSuave,
    required this.borde,
    required this.heroe,
    required this.barra,
  });

  factory ColoresPro.of(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    return oscuro
        ? const ColoresPro._(
            tarjeta: Color(0xFF3B3A3A),
            tarjetaAlta: Color(0xFF555453),
            texto: ConfiguracionTema.crema,
            textoSuave: ConfiguracionTema.salviaClara,
            borde: Color(0x33E6E1D5),
            heroe: [Color(0xFF201F1F), Color(0xFF353434)],
            barra: Color(0x55BBBCA7),
          )
        : const ColoresPro._(
            tarjeta: ConfiguracionTema.cremaSuperficie,
            tarjetaAlta: ConfiguracionTema.crema,
            texto: ConfiguracionTema.grafito,
            textoSuave: ConfiguracionTema.grisCalido,
            borde: Color(0x14474646),
            heroe: [Color(0xFF2B2A29), Color(0xFF474646)],
            barra: Color(0xFFDCD8CB),
          );
  }

  final Color tarjeta;
  final Color tarjetaAlta;
  final Color texto;
  final Color textoSuave;
  final Color borde;

  /// El degradé de la tarjeta grande de ganancia.
  final List<Color> heroe;

  /// Las barras de lo vendido (lo ganado va en dorado).
  final Color barra;

  static const oro = ConfiguracionTema.amarilloDorado;
  static const oroOscuro = Color(0xFFB86E00);
  static const sube = Color(0xFF1E9E55);
  static const baja = Color(0xFFC8654A);
  static const crema = ConfiguracionTema.crema;
}

/// La pastilla dorada "PRO".
class InsigniaPro extends StatelessWidget {
  const InsigniaPro({this.compacta = false, super.key});

  final bool compacta;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: compacta ? 6 : 8,
      vertical: compacta ? 1.5 : 2.5,
    ),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFFFFC44D), ColoresPro.oro],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      'PRO',
      style: TextStyle(
        color: const Color(0xFF3A2500),
        fontSize: compacta ? 9 : 10.5,
        fontWeight: FontWeight.w900,
        letterSpacing: 1.1,
        height: 1.2,
      ),
    ),
  );
}

/// La tarjeta de base de las pantallas de Pro.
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
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return Material(
      color: colores.tarjeta,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alTocar,
        child: Padding(padding: relleno, child: child),
      ),
    );
  }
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
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -.4,
                ),
              ),
              if (subtitulo != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitulo!,
                  style: TextStyle(color: colores.textoSuave, fontSize: 12.5),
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
              color: ColoresPro.oro.withValues(alpha: .16),
              shape: BoxShape.circle,
            ),
            child: Icon(icono, color: ColoresPro.oroOscuro, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            titulo,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colores.texto,
              fontSize: 16.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            texto,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colores.textoSuave,
              fontSize: 13,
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
          Icon(icono, size: 19, color: colores.textoSuave),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valor,
              maxLines: 1,
              style: TextStyle(
                color: colores.texto,
                fontSize: 17,
                fontWeight: FontWeight.w900,
                letterSpacing: -.3,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            etiqueta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colores.textoSuave, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}
