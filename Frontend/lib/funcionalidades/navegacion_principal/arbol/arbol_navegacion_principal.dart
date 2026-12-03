import 'dart:async';

import 'package:flutter/material.dart';

import '../../../arbol_aplicacion/arbol_dependencias.dart';
import '../../camara_publicacion/pantalla/pantalla_camara_publicacion.dart';
import '../../inicio_marketplace/logica/controlador_inicio_marketplace.dart';
import '../../inicio_marketplace/pantalla/pantalla_esqueleto_inicio_marketplace.dart';
import '../../inicio_marketplace/pantalla/pantalla_inicio_marketplace.dart';
import '../../locales_universitarios/logica/controlador_locales.dart';
import '../../locales_universitarios/pantalla/pantalla_locales_universitarios.dart';
import '../../mi_local/logica/controlador_mi_local.dart';
import '../../mi_local/pantalla/pantalla_administrar_local.dart';
import '../../mi_local/pantalla/pantalla_crear_local.dart';
import '../../notificaciones/logica/navegador_notificaciones.dart';
import '../../notificaciones/datos/destino_notificacion_sistema.dart';
import '../../notificaciones/datos/servicio_push.dart';
import '../../perfil_vendedor/pantalla/pantalla_perfil_vendedor.dart';
import '../../publicar_producto/arbol/arbol_publicar_producto.dart';
import '../logica/controlador_navegacion_principal.dart';
import '../pantalla/pantalla_navegacion_principal.dart';

/// Une inicio, locales, publicación, configuración y la barra inferior.
class ArbolNavegacionPrincipal extends StatefulWidget {
  const ArbolNavegacionPrincipal({this.alCerrarSesion, super.key});

  final VoidCallback? alCerrarSesion;

  @override
  State<ArbolNavegacionPrincipal> createState() =>
      _ArbolNavegacionPrincipalState();
}

class _ArbolNavegacionPrincipalState extends State<ArbolNavegacionPrincipal> {
  final controlador = ControladorNavegacionPrincipal();
  final miLocal = ControladorMiLocal();
  late final inicio = ControladorInicioMarketplace(
    ArbolDependencias.crearRepositorioInicio(),
  );
  final locales = ControladorLocales();
  StreamSubscription<DestinoNotificacionSistema>? _destinosDelSistema;
  List<String> _imagenesDesdeCamara = const [];
  int _loteImagenesCamara = 0;
  bool _catalogoInicialListo = false;
  bool _publicacionAbierta = false;

  @override
  void initState() {
    super.initState();
    inicio.addListener(_alCambiarInicio);
    miLocal.cargar();
    miLocal.iniciarTiempoReal();
    inicio.cargar();
    locales.cargar();
    inicio.iniciarTiempoReal();
    locales.iniciarTiempoReal();
    _destinosDelSistema = ServicioPush.destinosAbiertos.listen(
      _abrirDestinoDeNotificacion,
    );
    _consumirDestinoInicial();
  }

  void _alCambiarInicio() {
    if (_catalogoInicialListo || inicio.estado.cargando) return;
    setState(() => _catalogoInicialListo = true);
  }

  Future<void> _consumirDestinoInicial() async {
    final destino = await ServicioPush.consumirDestinoInicial();
    if (destino != null) _abrirDestinoDeNotificacion(destino);
  }

  /// Web entrega parámetros de URL; iOS y Android usan el payload local.
  /// Desde aquí ambos recorren exactamente el mismo navegador de la app.
  void _abrirDestinoDeNotificacion(DestinoNotificacionSistema destino) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      NavegadorNotificaciones.abrir(
        context,
        pedidoId: destino.pedidoId,
        localId: destino.localId,
        productoId: destino.productoId,
      );
    });
  }

  @override
  void dispose() {
    _destinosDelSistema?.cancel();
    controlador.dispose();
    miLocal.dispose();
    inicio.removeListener(_alCambiarInicio);
    inicio.dispose();
    locales.dispose();
    super.dispose();
  }

  /// Con negocio abierto lleva a administrarlo; sin el, al alta.
  void _alCerrarLocal(String localId) {
    locales.quitarLocal(localId);
    // Los productos del negocio tambien deben desaparecer de Inicio.
    inicio.cargar();
  }

  void _abrirLocal() {
    if (miLocal.tieneLocalFormal) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PantallaAdministrarLocal(
            controlador: miLocal,
            alCerrarLocal: _alCerrarLocal,
          ),
        ),
      );
      return;
    }
    _abrirCreacion();
  }

  void _abrirCreacion() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PantallaCrearLocal(
          controlador: miLocal,
          alCompletar: () {
            // Recien creado, se abre directo su administracion.
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PantallaAdministrarLocal(
                  controlador: miLocal,
                  alCerrarLocal: _alCerrarLocal,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// El avatar del encabezado lleva a Perfil, igual que la barra de abajo.
  ///
  /// Cambia de pestana en vez de abrir una pantalla encima: asi no hay forma
  /// de apilar un perfil sobre otro tocando el avatar varias veces, y Atras
  /// sigue haciendo lo mismo que hacia. El teclado se cierra porque, si la
  /// busqueda estaba abierta, quedaria flotando sobre el perfil.
  void _abrirPerfil() {
    FocusManager.instance.primaryFocus?.unfocus();
    controlador.seleccionarIndice(_indicePerfil);
  }

  /// Posicion de Perfil en `pantallas`, mas abajo.
  static const _indicePerfil = 2;

  void _usarImagenesCamara(List<String> imagenes) {
    if (!mounted || imagenes.isEmpty) return;
    setState(() {
      _imagenesDesdeCamara = List.unmodifiable(imagenes);
      _loteImagenesCamara++;
    });
    controlador.seleccionarIndice(0);
    _abrirPublicacion();
  }

  Future<void> _abrirPublicacion() async {
    if (_publicacionAbierta) return;
    _publicacionAbierta = true;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        clipBehavior: Clip.antiAlias,
        builder: (context) => FractionallySizedBox(
          heightFactor: .92,
          child: ArbolPublicarProducto(
            miLocal: miLocal,
            imagenesIniciales: _imagenesDesdeCamara,
            loteImagenes: _loteImagenesCamara,
          ),
        ),
      );
    } finally {
      _publicacionAbierta = false;
      if (mounted) {
        setState(() => _imagenesDesdeCamara = const []);
        inicio.cargar();
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([miLocal, controlador, inicio]),
    builder: (context, _) {
      if (!_catalogoInicialListo) {
        return const PantallaEsqueletoInicioMarketplace();
      }
      final pantallas = <Widget>[
        PantallaInicioMarketplace(
          controlador: inicio,
          mostrarUbicacion: miLocal.tieneLocalFormal,
          alVerLocalesDestacados: () {
            locales.mostrarTodos();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Locales del campus')),
                  body: PantallaLocalesUniversitarios(
                    alCrearLocal: _abrirLocal,
                    yaTieneLocal: miLocal.tieneLocalFormal,
                    controladorExterno: locales,
                    mostrarEncabezado: false,
                  ),
                ),
              ),
            );
          },
          alAbrirPerfil: _abrirPerfil,
        ),
        PantallaPerfilVendedor(
          controlador: miLocal,
          alCerrarSesion: widget.alCerrarSesion,
        ),
      ];
      return PantallaNavegacionPrincipal(
        controlador: controlador,
        pantallas: pantallas,
        alAbrirPublicacion: _abrirPublicacion,
        camara: PantallaCamaraPublicacion(
          activa: controlador.indice == -1,
          alCerrar: () => controlador.seleccionarIndice(0),
          alContinuar: _usarImagenesCamara,
        ),
      );
    },
  );
}
