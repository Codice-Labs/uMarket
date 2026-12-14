import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/selector_contenido.dart';
import '../diseno/piezas_publicidad.dart';
import '../logica/controlador_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import '../publicidad_compartida.dart';
import 'flujo_crear_campana.dart';
import 'pantalla_detalle_campana.dart';

/// Publicidad del local: créditos, crear y "Mis anuncios".
///
/// Lo que espera, circula o está en pausa va junto en una sola lista. Lo
/// terminado se consulta con sus resultados en Mis finanzas; los
/// movimientos de créditos se conservan aunque hoy no tengan pantalla.
class PantallaPublicidad extends StatefulWidget {
  const PantallaPublicidad({
    this.controlador,
    this.selector = const SelectorContenidoGaleria(),
    this.refresco = const Duration(seconds: 1),
    super.key,
  });

  /// Sin él, el de la sesión.
  final ControladorPublicidad? controlador;
  final SelectorContenido selector;

  /// Cada cuánto avanzan los relojes. Un solo temporizador para toda la
  /// pantalla; null lo apaga (pruebas).
  final Duration? refresco;

  static Route<void> ruta() =>
      MaterialPageRoute<void>(builder: (_) => const PantallaPublicidad());

  @override
  State<PantallaPublicidad> createState() => _PantallaPublicidadState();
}

class _PantallaPublicidadState extends State<PantallaPublicidad> {
  late final ControladorPublicidad _c =
      widget.controlador ?? PublicidadCompartida.controlador;
  late final _ahora = ValueNotifier(_c.repositorio.ahora());
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _c.asegurarCarga();
    if (widget.refresco case final cada?) {
      _reloj = Timer.periodic(cada, (_) {
        _ahora.value = _c.repositorio.ahora();
      });
    }
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _ahora.dispose();
    super.dispose();
  }

  void _abrir(Campana campana) => Navigator.of(
    context,
  ).push(PantallaDetalleCampana.ruta(controlador: _c, id: campana.id));

  Future<void> _recargar() async {
    final paquete = await elegirRecarga(context, _c.repositorio.paquetes());
    if (paquete == null || !mounted) return;
    RetroalimentacionHaptica.exito();
    _c.recargarSimulado(paquete);
    mostrarAviso(
      context,
      'Sumaste ${formatoMiles(paquete.total)} créditos. No se cobró nada.',
    );
  }

  /// Primero la galería; el flujo abre solo si se eligió algo.
  Future<void> _crear() async {
    final contenido = await widget.selector.elegir();
    if (contenido == null || !mounted) return;
    final creada = await Navigator.of(context).push<Campana>(
      FlujoCrearCampana.ruta(
        controlador: _c,
        contenido: contenido,
        selector: widget.selector,
      ),
    );
    if (creada == null || !mounted) return;
    _ahora.value = _c.repositorio.ahora();
  }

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
          : ListView(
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
                      AparicionEscalonada(
                        orden: 0,
                        child: _TarjetaSaldo(
                          saldo: _c.saldo,
                          horasPosibles: _horasPosibles,
                          alRecargar: _recargar,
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
                            return const VacioComercial(
                              icono: Icons.campaign_outlined,
                              texto:
                                  'No tienes anuncios para hoy. Crea uno con '
                                  'una foto o video de tu galería.',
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
  );
}

class _TarjetaSaldo extends StatelessWidget {
  const _TarjetaSaldo({
    required this.saldo,
    required this.horasPosibles,
    required this.alRecargar,
  });

  final int saldo;
  final int horasPosibles;
  final VoidCallback alRecargar;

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
          onPressed: alRecargar,
          style: FilledButton.styleFrom(
            backgroundColor: _crema,
            foregroundColor: ConfiguracionTema.grafito,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            textStyle: const TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w800,
            ),
          ),
          child: const Text('Recargar'),
        ),
      ],
    ),
  );
}
