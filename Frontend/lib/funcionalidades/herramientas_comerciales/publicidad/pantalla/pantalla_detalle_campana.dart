import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../diseno/piezas_publicidad.dart';
import '../datos/fuente_publicidad.dart';
import '../logica/errores_publicidad.dart';
import '../modelos/modelos_publicidad.dart';

/// Una campaña abierta: el contenido, cómo va hoy y, si terminó, qué dejó.
class PantallaDetalleCampana extends StatefulWidget {
  const PantallaDetalleCampana({
    required this.controlador,
    required this.id,
    this.refresco = const Duration(seconds: 1),
    super.key,
  });

  final FuentePublicidad controlador;
  final String id;
  final Duration? refresco;

  static Route<void> ruta({
    required FuentePublicidad controlador,
    required String id,
  }) => MaterialPageRoute<void>(
    builder: (_) => PantallaDetalleCampana(controlador: controlador, id: id),
  );

  @override
  State<PantallaDetalleCampana> createState() => _PantallaDetalleCampanaState();
}

class _PantallaDetalleCampanaState extends State<PantallaDetalleCampana> {
  FuentePublicidad get _c => widget.controlador;
  late final _ahora = ValueNotifier(_c.repositorio.ahora());
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    if (widget.refresco case final cada?) {
      _reloj = Timer.periodic(
        cada,
        (_) => _ahora.value = _c.repositorio.ahora(),
      );
    }
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _ahora.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final campana = _c.campana(widget.id);
      return Scaffold(
        appBar: AppBar(),
        body: campana == null
            ? const VacioComercial(
                icono: Icons.campaign_outlined,
                texto: 'Esta campaña ya no existe.',
              )
            : ValueListenableBuilder<DateTime>(
                valueListenable: _ahora,
                builder: (context, ahora, _) =>
                    _contenido(context, campana, ahora),
              ),
      );
    },
  );

  /// Pausar o reanudar. Con el servidor puede fallar (sin red, campaña ya
  /// terminada): se dice por qué en vez de quedarse callado.
  Future<void> _cambiar(
    FutureOr<void> Function() accion, {
    String? aviso,
  }) async {
    try {
      await accion();
      if (aviso != null && mounted) mostrarAviso(context, aviso);
    } on FalloPublicidad catch (e) {
      if (mounted) mostrarAviso(context, e.mensaje);
    }
  }

  Widget _contenido(BuildContext context, Campana c, DateTime ahora) {
    final estado = c.estadoEn(ahora);
    final color = colorEstadoCampana(context, estado);
    final terminada = estado == EstadoCampana.finalizada;
    final categoria = _c.repositorio.categorias().firstWhere(
      (x) => x.id == c.clasificacion.categoriaId,
      orElse: () =>
          const CategoriaAnuncio(id: '', nombre: '', subcategorias: []),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        28 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        ContenidoCentrado(
          anchoMaximo: 620,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, limites) => VistaContenido(
                  contenido: c.contenido,
                  tamano: limites.maxWidth,
                  alto: 220,
                  radio: 26,
                  hero: 'campana-${c.id}',
                ),
              ),
              const SizedBox(height: 16),
              Text(
                c.nombre,
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  PastillaTexto(estado.etiqueta, color: color),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Anuncia: ${c.anunciado}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colorTextoSuave,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              if (terminada) ...[
                const SubtituloComercial('Resultados'),
                _Resultados(resultados: c.resultados),
              ] else ...[
                const SizedBox(height: 16),
                PanelComercial(
                  child: Row(
                    children: [
                      RelojFranja(campana: c, ahora: ahora, tamano: 76),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _Hoy(campana: c, ahora: ahora),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              PanelComercial(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    if (c.esDeManana(ahora))
                      _Fila('Día', nombreDia(c.dia, ahora: ahora)),
                    _Fila('Al tocarlo', c.destino.texto),
                    _Fila(
                      'Smart Timing',
                      '${categoria.nombre}: ${c.clasificacion.subcategoria}',
                    ),
                    _Fila('Costó', '${formatoMiles(c.costo)} créditos'),
                  ],
                ),
              ),
              if (!terminada) ...[
                const SizedBox(height: 20),
                if (c.pausada)
                  BotonPrincipalAncho(
                    texto: 'Reanudar',
                    icono: Icons.play_arrow_rounded,
                    alTocar: () {
                      RetroalimentacionHaptica.accion();
                      unawaited(_cambiar(() => _c.reanudar(c.id)));
                    },
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () {
                      RetroalimentacionHaptica.accion();
                      unawaited(
                        _cambiar(
                          () => _c.pausar(c.id),
                          aviso: c.esDeManana(ahora)
                              ? 'Pausado. Las horas que no circulen ese día '
                                    'no se recuperan.'
                              : 'Pausado. Las horas que no circulen hoy no se '
                                    'recuperan mañana.',
                        ),
                      );
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.colorTexto,
                      minimumSize: const Size.fromHeight(50),
                    ),
                    icon: const Icon(Icons.pause_rounded),
                    label: const Text('Pausar'),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Hoy extends StatelessWidget {
  const _Hoy({required this.campana, required this.ahora});

  final Campana campana;
  final DateTime ahora;

  @override
  Widget build(BuildContext context) {
    final actual = campana.franjaActual(ahora);
    final proxima = campana.proximaFranja(ahora);
    final manana = campana.esDeManana(ahora) ? ' mañana' : '';
    final titulo = actual != null
        ? 'Circula hasta las ${horaTexto(actual + 1)}'
        : proxima != null
        ? (campana.pausada
              ? 'En pausa'
              : 'Empieza$manana a las ${horaTexto(proxima)}')
        : 'Sin horas pendientes hoy';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: TextStyle(
            color: context.colorTexto,
            fontSize: 15.5,
            fontWeight: FontWeight.w900,
          ),
        ),
        if (actual != null && proxima != null)
          Text(
            'Después, a las ${horaTexto(proxima)}',
            style: TextStyle(color: context.colorTextoSuave, fontSize: 12.5),
          ),
        const SizedBox(height: 10),
        FranjasDelDia(campana: campana, ahora: ahora),
      ],
    );
  }
}

class _Resultados extends StatelessWidget {
  const _Resultados({required this.resultados});

  final ResultadosCampana resultados;

  @override
  Widget build(BuildContext context) {
    final r = resultados;
    return PanelComercial(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: CifraComercial(
                  valor: '${r.pedidos}',
                  etiqueta: 'pedidos desde el anuncio',
                  grande: true,
                ),
              ),
              Expanded(
                child: CifraComercial(
                  valor: formatoBs(r.ventasBs),
                  etiqueta: 'en esos pedidos',
                  grande: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            r.toques == 0
                ? 'Se mostró ${formatoMiles(r.vecesMostrada)} veces.'
                : 'Se mostró ${formatoMiles(r.vecesMostrada)} veces y '
                      '${formatoMiles(r.toques)} personas lo tocaron.',
            style: TextStyle(
              color: context.colorTextoSuave,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila(this.titulo, this.valor);

  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Text(
          titulo,
          style: TextStyle(color: context.colorTextoSuave, fontSize: 13.5),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            valor,
            textAlign: TextAlign.end,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.colorTexto,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Los anuncios terminados con sus resultados. Se abre desde Mis finanzas.
class PantallaResultadosAnuncios extends StatelessWidget {
  const PantallaResultadosAnuncios({required this.controlador, super.key});

  final FuentePublicidad controlador;

  static Route<void> ruta(FuentePublicidad controlador) =>
      MaterialPageRoute<void>(
        builder: (_) => PantallaResultadosAnuncios(controlador: controlador),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controlador,
    builder: (context, _) {
      final lista = controlador.finalizadas;
      return Scaffold(
        appBar: AppBar(title: const Text('Resultados de anuncios')),
        body: controlador.cargando
            ? const Padding(
                padding: EdgeInsets.all(18),
                child: EsqueletoComercial(bloques: [92, 92]),
              )
            : lista.isEmpty
            ? const VacioComercial(
                icono: Icons.insights_rounded,
                texto: 'Cuando termine un anuncio, aquí verás cómo le fue.',
              )
            : ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  for (final c in lista)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: PanelTocable(
                        alTocar: () => Navigator.of(context).push(
                          PantallaDetalleCampana.ruta(
                            controlador: controlador,
                            id: c.id,
                          ),
                        ),
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            VistaContenido(
                              contenido: c.contenido,
                              tamano: 56,
                              radio: 14,
                              hero: 'campana-${c.id}',
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.nombre,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: context.colorTexto,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  Text(
                                    '${c.resultados.pedidos} pedidos, '
                                    '${formatoBs(c.resultados.ventasBs)}',
                                    style: TextStyle(
                                      color: context.colorTextoSuave,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: context.colorTextoSuave,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      );
    },
  );
}
