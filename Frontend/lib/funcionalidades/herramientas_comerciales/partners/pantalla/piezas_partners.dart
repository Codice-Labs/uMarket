import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/imagenes/foto_red.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../modelos/modelos_partners.dart';

/// El tema no le da familia a las pastillas: sin esto saldrían con la letra
/// del sistema y no con Nunito.
TextStyle estiloChip(BuildContext context) => TextStyle(
  fontFamily: 'Nunito',
  fontWeight: FontWeight.w700,
  color: context.colorTexto,
);

/// "hoy", "mañana" o "el Jue 3", para armar frases.
String fechaCorta(DateTime fecha) {
  final t = nombreDia(fecha);
  return t == 'Hoy' || t == 'Mañana' ? t.toLowerCase() : 'el $t';
}

/// La foto del Partner de una lista: la del perfil si se conoce y, si no, la
/// que viene en el propio acuerdo (con servidor).
FotoPartner? fotoDeAcuerdo(FuentePartners r, Acuerdo a) =>
    r.perfil(a.partnerId)?.foto ??
    switch (a.partnerFotoPath) {
      final ruta? when ruta.isNotEmpty => FotoPartner.remota(ruta),
      _ => null,
    };

/// La foto tipo carnet, sobre blanco. Los perfiles de ejemplo llevan una
/// silueta y la marca "Foto demo": nunca se confunde con una persona real.
///
/// Una foto del servidor ([FotoPartner.remota]) se muestra con su URL
/// firmada, que pide a [fuente]. Mientras llega, o si no se pudo firmar, va
/// la silueta SIN la marca de demostración: no es de ejemplo, solo no cargó.
class FotoCarnet extends StatefulWidget {
  const FotoCarnet({
    required this.foto,
    this.ancho = 56,
    this.fuente,
    super.key,
  });

  final FotoPartner foto;
  final double ancho;

  /// Quien firma las fotos remotas. Sin ella, las remotas quedan en silueta.
  final FuentePartners? fuente;

  @override
  State<FotoCarnet> createState() => _FotoCarnetState();
}

class _FotoCarnetState extends State<FotoCarnet> {
  @override
  void initState() {
    super.initState();
    _pedirFirma();
  }

  @override
  void didUpdateWidget(FotoCarnet anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.foto.ruta != widget.foto.ruta) _pedirFirma();
  }

  /// Pide la firma una vez por ruta; las tarjetas que piden en el mismo
  /// instante se firman juntas.
  void _pedirFirma() {
    final ruta = widget.foto.ruta;
    final f = widget.fuente;
    if (ruta == null || f == null || f.urlFoto(ruta) != null) return;
    unawaited(f.firmarFotos([ruta]));
  }

  @override
  Widget build(BuildContext context) {
    final foto = widget.foto;
    final ancho = widget.ancho;
    final alto = ancho * 1.22;
    final radio = BorderRadius.circular(ancho * .18);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final url = switch (foto.ruta) {
      final ruta? => widget.fuente?.urlFoto(ruta),
      null => null,
    };
    Widget silueta() => Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _Silueta(foto.color ?? ConfiguracionTema.salvia)),
        if (foto.esDemo && ancho >= 48) _MarcaDemo(ancho: ancho),
      ],
    );
    return Container(
      width: ancho,
      height: alto,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: radio,
        border: Border.all(color: context.colorTexto.withValues(alpha: .08)),
      ),
      child: ClipRRect(
        borderRadius: radio,
        child: switch (foto) {
          FotoPartner(:final bytes?) => Image.memory(
            bytes,
            fit: BoxFit.cover,
            cacheWidth: (ancho * dpr).round(),
            gaplessPlayback: true,
          ),
          _ when url != null => FotoRed(
            url: url,
            anchoVisible: ancho,
            fundido: false,
            marcador: silueta(),
            alFallar: silueta(),
          ),
          _ => silueta(),
        },
      ),
    );
  }
}

class _MarcaDemo extends StatelessWidget {
  const _MarcaDemo({required this.ancho});

  final double ancho;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 2),
      color: ConfiguracionTema.grafito.withValues(alpha: .72),
      child: Text(
        'Foto demo',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.white,
          fontSize: ancho >= 90 ? 11 : 8.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

class _Silueta extends CustomPainter {
  const _Silueta(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = color.withValues(alpha: .85);
    canvas.drawCircle(Offset(s.width / 2, s.height * .36), s.width * .2, p);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(s.width / 2, s.height * .98),
        width: s.width * .86,
        height: s.height * .62,
      ),
      p,
    );
  }

  @override
  bool shouldRepaint(_Silueta old) => old.color != color;
}

/// La calificación. Solo se dibuja en las vistas de un local.
class Estrellas extends StatelessWidget {
  const Estrellas({required this.valor, super.key});

  final double valor;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Calificación ${formatoDecimal(valor)} de 5',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.star_rounded,
          size: 16,
          color: ConfiguracionTema.amarilloDorado,
        ),
        const SizedBox(width: 2),
        Text(
          formatoDecimal(valor),
          style: TextStyle(
            color: context.colorTexto,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

/// Los siete días, marcados los que tienen horas. Solo lectura.
class DiasDisponibles extends StatelessWidget {
  const DiasDisponibles({required this.dias, super.key});

  final Set<int> dias;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // En un teléfono angosto los círculos se achican en vez de desbordar.
    builder: (context, limites) {
      final lado = ((limites.maxWidth - 6 * 4) / 7).clamp(14.0, 22.0);
      return Row(
        children: [
          for (var d = 1; d <= 7; d++)
            Padding(
              padding: EdgeInsets.only(right: d < 7 ? 4 : 0),
              child: Container(
                width: lado,
                height: lado,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dias.contains(d)
                      ? context.colorPrincipal
                      : context.colorTexto.withValues(alpha: .06),
                ),
                child: Text(
                  letrasDia[d - 1],
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: dias.contains(d)
                        ? context.colorSobrePrincipal
                        : context.colorTextoSuave,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Los siete días para elegir.
class SelectorDias extends StatelessWidget {
  const SelectorDias({
    required this.elegidos,
    required this.alAlternar,
    this.habilitados,
    super.key,
  });

  final Set<int> elegidos;
  final ValueChanged<int> alAlternar;

  /// Si se da, solo esos días se pueden tocar.
  final Set<int>? habilitados;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limites) {
      final lado = ((limites.maxWidth - 6 * 4) / 7).clamp(30.0, 40.0);
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var d = 1; d <= 7; d++)
            Builder(
              builder: (context) {
                final puede = habilitados?.contains(d) ?? true;
                final elegido = elegidos.contains(d);
                return Semantics(
                  button: true,
                  enabled: puede,
                  selected: elegido,
                  label: nombresDia[d - 1],
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: puede
                        ? () {
                            RetroalimentacionHaptica.seleccion();
                            alAlternar(d);
                          }
                        : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      width: lado,
                      height: lado,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: elegido
                            ? context.colorPrincipal
                            : context.colorTexto.withValues(
                                alpha: puede ? .06 : .02,
                              ),
                      ),
                      child: Text(
                        letrasDia[d - 1],
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: elegido
                              ? context.colorSobrePrincipal
                              : context.colorTexto.withValues(
                                  alpha: puede ? 1 : .3,
                                ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    },
  );
}

/// Las habilidades como pastillas. Con [alAlternar] se pueden elegir.
class ChipsHabilidades extends StatelessWidget {
  const ChipsHabilidades({
    required this.elegidas,
    this.alAlternar,
    this.otras = '',
    super.key,
  });

  final Set<Habilidad> elegidas;
  final ValueChanged<Habilidad>? alAlternar;
  final String otras;

  @override
  Widget build(BuildContext context) {
    final editable = alAlternar != null;
    final lista = editable ? Habilidad.values : elegidas.toList();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final h in lista)
          FilterChip(
            label: Text(h.texto),
            labelStyle: estiloChip(context),
            selected: elegidas.contains(h),
            showCheckmark: editable,
            onSelected: editable
                ? (_) {
                    RetroalimentacionHaptica.seleccion();
                    alAlternar!(h);
                  }
                : (_) {},
          ),
        if (otras.trim().isNotEmpty)
          Chip(label: Text(otras.trim()), labelStyle: estiloChip(context)),
      ],
    );
  }
}

/// Un tramo por día: interruptor y, si está encendido, desde-hasta.
class EditorDisponibilidad extends StatelessWidget {
  const EditorDisponibilidad({
    required this.valor,
    required this.alCambiar,
    super.key,
  });

  final DisponibilidadSemanal valor;
  final ValueChanged<DisponibilidadSemanal> alCambiar;

  static const _primera = 6;
  static const _ultima = 22;

  void _poner(int dia, Intervalo? tramo) {
    final nuevo = {...valor};
    if (tramo == null) {
      nuevo.remove(dia);
    } else {
      nuevo[dia] = [tramo];
    }
    alCambiar(nuevo);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var d = 1; d <= 7; d++)
        Builder(
          builder: (context) {
            final tramo = valor[d]?.firstOrNull;
            final nombre = nombresDia[d - 1];
            return AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${nombre[0].toUpperCase()}${nombre.substring(1)}',
                          style: TextStyle(
                            color: context.colorTexto,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (tramo != null)
                        Text(
                          tramo.texto,
                          style: TextStyle(
                            color: context.colorTextoSuave,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      Switch(
                        value: tramo != null,
                        onChanged: (si) =>
                            _poner(d, si ? const Intervalo(8, 12) : null),
                      ),
                    ],
                  ),
                  if (tramo != null)
                    RangeSlider(
                      values: RangeValues(
                        tramo.desde.toDouble(),
                        tramo.hasta.toDouble(),
                      ),
                      min: _primera.toDouble(),
                      max: _ultima.toDouble(),
                      divisions: _ultima - _primera,
                      labels: RangeLabels(
                        horaTexto(tramo.desde),
                        horaTexto(tramo.hasta),
                      ),
                      onChanged: (r) {
                        final desde = r.start.round();
                        final hasta = r.end.round();
                        if (hasta > desde) _poner(d, Intervalo(desde, hasta));
                      },
                    ),
                ],
              ),
            );
          },
        ),
    ],
  );
}

/// Una colaboración en una fila: con quién, cuándo y en qué estado.
class TarjetaAcuerdo extends StatelessWidget {
  const TarjetaAcuerdo({
    required this.titulo,
    required this.acuerdo,
    required this.estado,
    this.foto,
    this.fuente,
    this.alTocar,
    super.key,
  });

  final String titulo;
  final Acuerdo acuerdo;
  final EstadoAcuerdo estado;
  final FotoPartner? foto;
  final FuentePartners? fuente;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final a = acuerdo;
    final color = switch (estado) {
      EstadoAcuerdo.aceptada => colorExito(context),
      EstadoAcuerdo.invitada => colorAtencion(context),
      _ => context.colorTextoSuave,
    };
    final cuando = a.esSemanal
        ? 'Cada semana desde ${fechaCorta(a.inicio)}'
        : a.fin == a.inicio
        ? 'Solo ${fechaCorta(a.inicio)}'
        : 'Desde ${fechaCorta(a.inicio)} hasta ${fechaCorta(a.fin!)}';
    return PanelTocable(
      alTocar: alTocar ?? () {},
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          if (foto case final f?) ...[
            FotoCarnet(foto: f, ancho: 48, fuente: fuente),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colorTexto,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  a.resumen,
                  style: TextStyle(color: context.colorTexto, fontSize: 13),
                ),
                Text(
                  '$cuando. ${formatoBs(a.pagoDiarioBs)} por día.',
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 6),
                PastillaTexto(estado.etiqueta, color: color),
              ],
            ),
          ),
          if (alTocar != null)
            Icon(Icons.chevron_right_rounded, color: context.colorTextoSuave),
        ],
      ),
    );
  }
}

/// La jornada de hoy, arriba de todo: con quién, desde cuándo y cuánto va.
class TarjetaJornadaHoy extends StatelessWidget {
  const TarjetaJornadaHoy({
    required this.titulo,
    required this.detalle,
    required this.totalBs,
    required this.alTocar,
    this.foto,
    this.fuente,
    super.key,
  });

  final String titulo;
  final String detalle;
  final double totalBs;
  final FotoPartner? foto;
  final FuentePartners? fuente;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => PanelTocable(
    alTocar: alTocar,
    color: ConfiguracionTema.grafito,
    padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
    // En un teléfono angosto la foto cede su lugar al texto.
    child: LayoutBuilder(
      builder: (context, limites) => Row(
        children: [
          if (foto != null && limites.maxWidth >= 300) ...[
            FotoCarnet(foto: foto!, ancho: 48, fuente: fuente),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detalle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .72),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ContadorAnimado(
                valor: totalBs.round(),
                formato: (v) => 'Bs ${formatoMiles(v)}',
                estilo: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                'vendido hoy',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .72),
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right_rounded,
            color: Colors.white.withValues(alpha: .72),
          ),
        ],
      ),
    ),
  );
}

/// Lo libre de los próximos siete días, un renglón por día con horas.
class LibreProximaSemana extends StatelessWidget {
  const LibreProximaSemana({required this.dias, super.key});

  final List<(DateTime, List<Intervalo>)> dias;

  @override
  Widget build(BuildContext context) {
    final conHoras = [
      for (final d in dias)
        if (d.$2.isNotEmpty) d,
    ];
    if (conHoras.isEmpty) {
      return Text(
        'Sin horas libres esta semana.',
        style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
      );
    }
    return Column(
      children: [
        for (final (fecha, tramos) in conHoras)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 96,
                  child: Text(
                    nombreDia(fecha),
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 13,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    tramos.map((t) => t.texto).join(', '),
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
