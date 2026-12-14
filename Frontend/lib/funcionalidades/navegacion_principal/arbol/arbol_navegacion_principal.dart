import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../arbol_aplicacion/arbol_dependencias.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/hoja_arrastrable.dart';
import '../../../elementos_compartidos/imagenes/foto_producto.dart';
import '../../../elementos_compartidos/imagenes/foto_red.dart';
import '../../camara_publicacion/pantalla/pantalla_camara_publicacion.dart';
import '../../inicio_marketplace/diseno/imagen_publicidad.dart';
import '../../inicio_marketplace/logica/controlador_inicio_marketplace.dart';
import '../../inicio_marketplace/modelos/publicidad.dart';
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
import '../../herramientas_comerciales/partners/pantalla/pantalla_partners.dart';
import '../../perfil_vendedor/pantalla/pantalla_perfil_vendedor.dart';
import '../../publicar_producto/arbol/arbol_publicar_producto.dart';
import '../datos/indices_navegacion.dart';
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

class _ArbolNavegacionPrincipalState extends State<ArbolNavegacionPrincipal>
    with SingleTickerProviderStateMixin {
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

  /// La animacion de la hoja de publicar. Es propia (y no la de la ruta) para
  /// que [HojaArrastrable] pueda moverla con el dedo. Una sola para todas las
  /// aperturas: la ruta no la libera, la libera [dispose].
  late final _animacionHoja = BottomSheet.createAnimationController(this);

  @override
  void initState() {
    super.initState();
    inicio.prepararPortada = _precargarPortada;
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

  /// Las fotos que se ven al abrir el inicio: el primer aviso del banner y
  /// las primeras tarjetas (populares y catalogo usan la misma foto de
  /// tarjeta). Se precargan mientras dura el esqueleto para que la portada
  /// aparezca entera de una vez; el controlador pone el tope de tiempo.
  Future<void> _precargarPortada() async {
    if (!mounted) return;
    final anchoBanner = math.min(MediaQuery.sizeOf(context).width, 1000.0);
    final avisos = inicio.publicidadDe(UbicacionPublicidad.bannerPrincipal);
    final fotos = {
      for (final p in inicio.publicacionesPopulares.take(4)) p.imagenUrl,
      for (final p in inicio.catalogoCompleto.take(4)) p.imagenUrl,
    }.whereType<String>().where((url) => url.isNotEmpty);
    await Future.wait([
      if (avisos.isNotEmpty)
        precacheImage(
          proveedorImagenPublicidad(
            context,
            avisos.first,
            anchoVisible: anchoBanner,
          ),
          context,
          onError: (_, _) {},
        ),
      for (final url in fotos)
        FotoRed.precargar(context, url, anchoVisible: anchoFotoTarjeta),
    ]);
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
    _animacionHoja.dispose();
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
    // Los productos del negocio tambien deben desaparecer de Inicio, sin
    // volver al esqueleto.
    inicio.refrescar();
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
    controlador.seleccionarIndice(IndicesNavegacion.perfil);
  }

  /// "Ver todo" de los locales destacados lleva a la pestana Locales, no a una
  /// segunda copia apilada: la pantalla ya vive en la barra, con el mismo
  /// controlador que el carrusel del inicio.
  void _abrirLocales() {
    FocusManager.instance.primaryFocus?.unfocus();
    locales.mostrarTodos();
    controlador.seleccionarIndice(IndicesNavegacion.locales);
  }

  void _usarImagenesCamara(List<String> imagenes) {
    if (!mounted || imagenes.isEmpty) return;
    setState(() {
      _imagenesDesdeCamara = List.unmodifiable(imagenes);
      _loteImagenesCamara++;
    });
    controlador.seleccionarIndice(IndicesNavegacion.inicio);
    _abrirPublicacion();
  }

  Future<void> _abrirPublicacion() async {
    if (_publicacionAbierta) return;
    _publicacionAbierta = true;
    FocusManager.instance.primaryFocus?.unfocus();
    // Si la hoja anterior todavia se esta yendo, se espera a que termine:
    // las dos rutas no pueden compartir la animacion a la vez.
    if (_animacionHoja.status == AnimationStatus.reverse) {
      await _animacionHoja.reverse().orCancel.catchError((_) {});
    }
    if (!mounted) {
      _publicacionAbierta = false;
      return;
    }
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        transitionAnimationController: _animacionHoja,
        // El arrastre lo maneja HojaArrastrable, que ademas coordina con el
        // desplazamiento del formulario.
        enableDrag: false,
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        clipBehavior: Clip.antiAlias,
        builder: (context) => HojaArrastrable(
          animacion: _animacionHoja,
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
        // En silencio: el inicio ya tiene contenido y no debe volver al
        // esqueleto. Si no se publico nada, la firma evita redibujar.
        inicio.refrescar();
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([miLocal, controlador, inicio]),
    builder: (context, _) {
      // Un solo fundido del esqueleto a la portada ya preparada. Despues el
      // hijo es siempre el mismo tipo y AnimatedSwitcher no vuelve a animar.
      return AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: _catalogoInicialListo
            ? _navegacion(context)
            : const PantallaEsqueletoInicioMarketplace(),
      );
    },
  );

  Widget _navegacion(BuildContext context) {
    final pantallas = <Widget>[
      PantallaInicioMarketplace(
        controlador: inicio,
        mostrarUbicacion: miLocal.tieneLocalFormal,
        alVerLocalesDestacados: _abrirLocales,
        alAbrirPerfil: _abrirPerfil,
      ),
      // Locales es una pestana: su encabezado es el mismo del inicio y comparte
      // el controlador con el carrusel de "Los mejores del campus".
      PantallaLocalesUniversitarios(
        alCrearLocal: _abrirLocal,
        yaTieneLocal: miLocal.tieneLocalFormal,
        controladorExterno: locales,
        mostrarUbicacion: miLocal.tieneLocalFormal,
        bordeCurvoInferior: true,
        alAbrirPerfil: _abrirPerfil,
      ),
      // Publicar va entre Locales y Partners en la barra, pero abre una hoja:
      // no es pagina, asi que aqui no tiene lugar.
      const PantallaPartners(),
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
        alCerrar: () => controlador.seleccionarIndice(IndicesNavegacion.inicio),
        alContinuar: _usarImagenesCamara,
      ),
    );
  }
}
