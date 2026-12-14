import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_publicidad.dart';
import '../datos/selector_contenido.dart';
import '../datos/selector_foto_anuncio.dart';
import '../diseno/piezas_publicidad.dart';
import '../logica/errores_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import '../publicidad_compartida.dart';
import 'flujo_crear_campana.dart';
import 'hoja_pedir_creditos.dart';
import 'pantalla_detalle_campana.dart';

/// Publicidad del local: créditos, crear y "Mis anuncios".
///
/// Lo que espera, circula o está en pausa va junto en una sola lista. Lo
/// terminado se consulta con sus resultados en Mis finanzas; los
/// movimientos de créditos se conservan aunque hoy no tengan pantalla.
class PantallaPublicidad extends StatefulWidget {
  const PantallaPublicidad({
    this.controlador,
    this.localId,
    this.selector,
    this.refresco = const Duration(seconds: 1),
    super.key,
  });

  /// Sin él, el de la sesión.
  final FuentePublicidad? controlador;

  /// El local que se abre (el de Mi local). Sin él, el del dueño.
  final String? localId;

  /// De dónde sale la foto. Sin él: la galería con fotos y videos en la
  /// simulación, y solo fotos con el servidor (el video queda para después).
  final SelectorContenido? selector;

  /// Cada cuánto avanzan los relojes. Un solo temporizador para toda la
  /// pantalla; null lo apaga (pruebas).
  final Duration? refresco;

  static Route<void> ruta({String? localId}) => MaterialPageRoute<void>(
    builder: (_) => PantallaPublicidad(localId: localId),
  );

  @override
  State<PantallaPublicidad> createState() => _PantallaPublicidadState();
}

class _PantallaPublicidadState extends State<PantallaPublicidad>
    with WidgetsBindingObserver {
  late final FuentePublicidad _c =
      widget.controlador ?? PublicidadCompartida.para(widget.localId);
  late final _ahora = ValueNotifier(_c.repositorio.ahora());
  Timer? _reloj;

  SelectorContenido get _selector =>
      widget.selector ??
      (_c.repositorio.esSimulado
          ? const SelectorContenidoGaleria()
          : const SelectorFotoAnuncio());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_c.asegurarCarga());
    if (widget.refresco case final cada?) {
      _reloj = Timer.periodic(cada, (_) {
        _ahora.value = _c.repositorio.ahora();
      });
    }
  }

  /// Al volver a la app se vuelven a pedir los datos si ya están viejos
  /// (los avisos de un anuncio llegan aunque la pantalla esté abierta).
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado == AppLifecycleState.resumed) unawaited(_c.asegurarCarga());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reloj?.cancel();
    _ahora.dispose();
    super.dispose();
  }

  void _abrir(Campana campana) => Navigator.of(
    context,
  ).push(PantallaDetalleCampana.ruta(controlador: _c, id: campana.id));

  Future<void> _pedirCreditos() => mostrarHojaPedirCreditos(context, _c);

  /// Primero la galería; el flujo abre solo si se eligió algo.
  Future<void> _crear() async {
    final ContenidoAnuncio? contenido;
    try {
      contenido = await _selector.elegir();
    } on FalloPublicidad catch (e) {
      // Un video (en la web el selector de archivos deja elegirlo).
      if (mounted) mostrarAviso(context, e.mensaje);
      return;
    }
    if (contenido == null || !mounted) return;
    final creada = await Navigator.of(context).push<Campana>(
      FlujoCrearCampana.ruta(
        controlador: _c,
        contenido: contenido,
        selector: _selector,
      ),
    );
    if (creada == null || !mounted) return;
    _ahora.value = _c.repositorio.ahora();
  }

  /// Lo que se le dice a la persona cuando no se pudo cargar.
  String get _textoError => switch (_c.error) {
    final FalloPublicidad e => e.mensaje,
    _ => 'No se pudo cargar Publicidad. Intenta de nuevo.',
  };

  /// Las horas que alcanzan con el saldo, con la tarifa de prueba.
  int get _horasPosibles {
    var h = 0;
    while (h < 16 && _c.costoDe(h + 1) <= _c.saldo) {
      h++;
    }
    return h;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Publicidad')),
      body: _c.cargando
          ? const Padding(
              padding: EdgeInsets.fromLTRB(18, 6, 18, 0),
              child: EsqueletoComercial(),
            )
          : _conRefresco(
              ListView(
                // Para que se pueda tirar a refrescar aunque no llene la pantalla.
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  18,
                  6,
                  18,
                  28 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  ContenidoCentrado(
                    anchoMaximo: 680,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_c.error != null) ...[
                          _AvisoError(
                            texto: _textoError,
                            alReintentar: _c.cargar,
                          ),
                          const SizedBox(height: 12),
                        ],
                        AparicionEscalonada(
                          orden: 0,
                          child: _TarjetaSaldo(
                            saldo: _c.saldo,
                            horasPosibles: _horasPosibles,
                            alPedirCreditos: _pedirCreditos,
                          ),
                        ),
                        const SizedBox(height: 12),
                        AparicionEscalonada(
                          orden: 1,
                          child: BotonPrincipalAncho(
                            texto: 'Crear publicidad',
                            icono: Icons.add_photo_alternate_outlined,
                            alTocar: _crear,
                          ),
                        ),
                        if (_c.repositorio.esSimulado) ...[
                          const SizedBox(height: 10),
                          const Center(child: AvisoDatosEjemplo()),
                        ],
                        const SubtituloComercial('Mis anuncios'),
                        ValueListenableBuilder<DateTime>(
                          valueListenable: _ahora,
                          builder: (context, ahora, _) {
                            final anuncios = _c.misAnuncios(ahora);
                            if (anuncios.isEmpty) {
                              return VacioComercial(
                                icono: Icons.campaign_outlined,
                                texto: _c.repositorio.esSimulado
                                    ? 'No tienes anuncios para hoy. Crea uno con '
                                          'una foto o video de tu galería.'
                                    : 'No tienes anuncios para hoy. Crea uno con '
                                          'una foto de tu galería.',
                              );
                            }
                            return Column(
                              children: [
                                for (final (i, c) in anuncios.indexed)
                                  Padding(
                                    key: ValueKey(c.id),
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: AparicionEscalonada(
                                      orden: i + 2,
                                      child: TarjetaAnuncio(
                                        campana: c,
                                        ahora: ahora,
                                        alTocar: () => _abrir(c),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    ),
  );

  /// Con el servidor se puede tirar para refrescar; la simulación no
  /// necesita (recargarla mostraría el esqueleto de nuevo).
  Widget _conRefresco(Widget lista) => _c.repositorio.esSimulado
      ? lista
      : RefreshIndicator(onRefresh: _c.cargar, child: lista);
}

/// No se pudo cargar: lo dice y deja reintentar, sin esconder lo que ya
/// había.
class _AvisoError extends StatelessWidget {
  const _AvisoError({required this.texto, required this.alReintentar});

  final String texto;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) => PanelComercial(
    child: Row(
      children: [
        Icon(Icons.cloud_off_rounded, color: colorAlerta(context)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            texto,
            style: TextStyle(
              color: context.colorTexto,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
        ),
        TextButton(
          onPressed: alReintentar,
          style: TextButton.styleFrom(foregroundColor: context.colorTexto),
          child: const Text('Reintentar'),
        ),
      ],
    ),
  );
}

class _TarjetaSaldo extends StatelessWidget {
  const _TarjetaSaldo({
    required this.saldo,
    required this.horasPosibles,
    required this.alPedirCreditos,
  });

  final int saldo;
  final int horasPosibles;
  final VoidCallback alPedirCreditos;

  static const _crema = ConfiguracionTema.crema;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(20, 18, 14, 18),
    decoration: BoxDecoration(
      color: context.segunTema(
        ConfiguracionTema.grafito,
        ConfiguracionTema.superficieOscura,
      ),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Tus créditos',
                style: TextStyle(
                  color: Color(0xBFE6E1D5),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              ContadorAnimado(
                valor: saldo,
                estilo: const TextStyle(
                  color: _crema,
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                  letterSpacing: -.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                horasPosibles == 1
                    ? 'Alcanza para 1 hora de publicidad'
                    : 'Alcanza para $horasPosibles horas de publicidad',
                style: const TextStyle(
                  color: Color(0xBFE6E1D5),
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        FilledButton(
          onPressed: alPedirCreditos,
          style: FilledButton.styleFrom(
            backgroundColor: _crema,
            foregroundColor: ConfiguracionTema.grafito,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            textStyle: const TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w800,
            ),
          ),
          child: const Text('Pedir créditos'),
        ),
      ],
    ),
  );
}
