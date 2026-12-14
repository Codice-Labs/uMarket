import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../elementos_compartidos/sesion/sesion_usuario.dart';
import '../funcionalidades/acceso_upsa/arbol/arbol_acceso_upsa.dart';
import '../funcionalidades/carrito_compras/logica/controlador_carrito_compras.dart';
import '../funcionalidades/favoritos/logica/controlador_favoritos.dart';
import '../funcionalidades/herramientas_comerciales/partners/partners_compartido.dart';
import '../funcionalidades/herramientas_comerciales/publicidad/publicidad_compartida.dart';
import '../funcionalidades/inicio_marketplace/logica/ubicacion_comprador.dart';
import '../funcionalidades/inicio_marketplace/pantalla/pantalla_esqueleto_inicio_marketplace.dart';
import '../funcionalidades/notificaciones/datos/servicio_push.dart';
import '../funcionalidades/notificaciones/logica/controlador_notificaciones.dart';
import '../funcionalidades/navegacion_principal/arbol/arbol_navegacion_principal.dart';
import '../funcionalidades/onboarding_usuario/arbol/arbol_onboarding.dart';
import '../configuracion_aplicacion/configuracion_tema.dart';

/// Situacion del perfil del usuario autenticado.
enum _EstadoPerfil {
  /// Hay sesion pero no existe fila en `profiles` (usuario borrado).
  inexistente,

  /// Falta completar nombre, carrera y WhatsApp.
  pendiente,

  /// Listo para usar la aplicacion.
  completo,
}

/// Decide que pantalla mostrar segun la sesion real de Supabase:
/// sin sesion -> acceso; sesion sin onboarding -> onboarding; completo -> app.
///
/// Reemplaza la navegacion manual (Navigator.pushReplacementNamed) porque
/// en Flutter Web el login redirige la pestana entera: al volver, la app
/// arranca de cero y necesita leer el estado real, no recordar un push previo.
class PortonAutenticacion extends StatefulWidget {
  const PortonAutenticacion({super.key});

  @override
  State<PortonAutenticacion> createState() => _PortonAutenticacionState();
}

class _PortonAutenticacionState extends State<PortonAutenticacion> {
  static const _claveSolicitudPushInicial =
      'solicitud_notificaciones_inicial_mostrada';

  StreamSubscription<AuthState>? _suscripcion;
  bool _solicitudPushProgramada = false;

  /// La consulta del perfil del usuario actual, hecha una sola vez.
  ///
  /// Antes se lanzaba otra en cada evento de sesion (la renovacion del token
  /// llega sola cada hora y al volver a la app): una consulta repetida, y si
  /// esa fallaba por la red, la pantalla de error reemplazaba a la app ya
  /// abierta, que al reintentar arrancaba de nuevo desde el esqueleto. Se
  /// rehace solo si cambia el usuario, al reintentar o tras el onboarding.
  Future<_EstadoPerfil>? _estadoPerfil;
  String? _estadoPerfilDe;

  Future<_EstadoPerfil> _estadoPerfilPara(String userId) {
    if (_estadoPerfilDe != userId || _estadoPerfil == null) {
      _estadoPerfilDe = userId;
      _estadoPerfil = _leerEstadoPerfil(userId);
    }
    return _estadoPerfil!;
  }

  @override
  void initState() {
    super.initState();
    // La cuenta con la que arranca (el primer evento de sesión puede haber
    // salido antes de escuchar).
    PartnersCompartido.alCambiarSesion(
      Supabase.instance.client.auth.currentUser?.id,
    );
    PublicidadCompartida.alCambiarSesion(
      Supabase.instance.client.auth.currentUser?.id,
    );
    _suscripcion = Supabase.instance.client.auth.onAuthStateChange.listen((
      evento,
    ) {
      // Todo lo cacheado pertenece a la sesion anterior: se descarta para
      // que el siguiente usuario no vea datos que no son suyos.
      if (evento.event == AuthChangeEvent.signedOut) {
        SesionUsuario.instancia.limpiar();
        ControladorFavoritos.instancia.limpiar();
        ControladorCarritoCompras.instancia.vaciar();
        ControladorNotificaciones.instancia.limpiar();
        PartnersCompartido.alCerrarSesion();
        PublicidadCompartida.alCerrarSesion();
        _estadoPerfil = null;
      } else {
        // Entró otra cuenta sin cerrar la anterior: sus datos no se quedan.
        PartnersCompartido.alCambiarSesion(evento.session?.user.id);
        PublicidadCompartida.alCambiarSesion(evento.session?.user.id);
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _suscripcion?.cancel();
    super.dispose();
  }

  /// Con tope de tiempo A PROPOSITO.
  ///
  /// Mientras esta consulta no responde, se mantiene visible la portada
  /// completa en esqueleto. Si se cuelga (la red del campus a medias, el
  /// servidor sin contestar) no llega ni dato ni error: el `FutureBuilder` se
  /// quedaria cargando para siempre y desde fuera pareceria que la app no
  /// arranca.
  ///
  /// Con el tope, colgarse pasa a ser un error, y un error ya tiene pantalla
  /// propia con su boton de reintentar.
  Future<_EstadoPerfil> _leerEstadoPerfil(String userId) async {
    final fila = await Supabase.instance.client
        .from('profiles')
        .select('onboarding_completed')
        .eq('id', userId)
        .maybeSingle()
        .timeout(const Duration(seconds: 15));

    if (fila == null) return _EstadoPerfil.inexistente;

    return (fila['onboarding_completed'] as bool? ?? false)
        ? _EstadoPerfil.completo
        : _EstadoPerfil.pendiente;
  }

  /// Muestra una explicación propia antes del permiso del sistema. En una PWA
  /// el navegador exige que `requestPermission` nazca de un toque del usuario,
  /// por eso el botón "Permitir" es parte imprescindible de este flujo.
  void _programarSolicitudPushInicial() {
    if (_solicitudPushProgramada || !ServicioPush.soportado) return;
    _solicitudPushProgramada = true;

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      final preferencias = await SharedPreferences.getInstance();
      if (preferencias.getBool(_claveSolicitudPushInicial) ?? false) return;

      // Si el sistema ya conoce la decisión, no volvemos a interrumpir al
      // usuario. El interruptor de Ajustes sigue disponible para cambiarla.
      if (ServicioPush.denegado || await ServicioPush.estaActivo()) {
        await preferencias.setBool(_claveSolicitudPushInicial, true);
        return;
      }
      if (!mounted) return;

      final permitir = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (contextoDialogo) => AlertDialog(
          icon: const Icon(Icons.notifications_active_rounded, size: 42),
          title: const Text(
            'Activa las notificaciones',
            textAlign: TextAlign.center,
          ),
          content: const Text(
            'Te avisaremos sobre tus pedidos, mensajes y novedades importantes. '
            'Puedes cambiar esta opción después desde Configuración.',
            textAlign: TextAlign.center,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(contextoDialogo).pop(false),
              child: const Text('Ahora no'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(contextoDialogo).pop(true),
              icon: const Icon(Icons.notifications_rounded),
              label: const Text('Permitir'),
            ),
          ],
        ),
      );

      await preferencias.setBool(_claveSolicitudPushInicial, true);
      if (permitir != true) return;

      final activado = await ServicioPush.activar();
      if (!activado && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ServicioPush.ultimoError ??
                  'No se pudieron activar las notificaciones. Revisa el permiso del dispositivo.',
            ),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final usuario = Supabase.instance.client.auth.currentUser;
    if (usuario == null) return const ArbolAccesoUpsa();

    return FutureBuilder<_EstadoPerfil>(
      // La key reinicia el Future si cambia el usuario (p. ej. tras logout+login).
      key: ValueKey(usuario.id),
      future: _estadoPerfilPara(usuario.id),
      builder: (context, snapshot) {
        // Un fallo aqui (red caida, permisos) dejaba la pantalla en blanco
        // para siempre. Ahora se explica y se ofrece salida.
        if (snapshot.hasError) {
          return _PantallaErrorSesion(
            detalle: snapshot.error.toString(),
            alReintentar: () => setState(() => _estadoPerfil = null),
          );
        }
        if (!snapshot.hasData) {
          return const PantallaEsqueletoInicioMarketplace();
        }
        // Hay sesion pero el perfil no existe: el usuario fue borrado en el
        // servidor mientras el JWT seguia vigente. Sin esto, el onboarding
        // actualizaria cero filas y el usuario quedaria en un bucle.
        if (snapshot.data == _EstadoPerfil.inexistente) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            Supabase.instance.client.auth.signOut();
          });
          return const PantallaEsqueletoInicioMarketplace();
        }
        if (snapshot.data == _EstadoPerfil.completo) {
          _programarSolicitudPushInicial();
          // Precarga lo que varias pantallas comparten: el perfil (saludo y
          // configuracion) y los favoritos (corazones del catalogo).
          SesionUsuario.instancia.cargar();
          ControladorFavoritos.instancia.cargar();
          ControladorNotificaciones.instancia.cargar();
          // Otra vez aqui, y no solo al arrancar la aplicacion: el respaldo
          // de la zona vive en el perfil, y al arrancar todavia no hay sesion
          // con la que leerlo. Si el dispositivo ya la tenia, esta llamada no
          // hace ningun viaje.
          UbicacionComprador.instancia.cargar();
          // Si ya estaban activos, refresca su estado. En Web conserva la
          // suscripción Push; en móvil usa el centro de notificaciones local.
          ServicioPush.estaActivo().then((activo) {
            if (activo) ServicioPush.activar();
          });
          return ArbolNavegacionPrincipal(
            alCerrarSesion: () async {
              // Ajustes vive dentro de rutas apiladas sobre la navegacion
              // principal. Se cierran primero para que el acceso aparezca
              // inmediatamente cuando Supabase notifique el cierre.
              Navigator.of(context).popUntil((ruta) => ruta.isFirst);
              await Supabase.instance.client.auth.signOut();
              if (mounted) setState(() {});
            },
          );
        }
        return ArbolOnboarding(
          alCompletar: () {
            // El onboarding acaba de escribir el perfil: se refresca.
            SesionUsuario.instancia.cargar(forzar: true);
            setState(() => _estadoPerfil = null);
          },
        );
      },
    );
  }
}

/// Salida visible cuando no se puede leer el perfil del usuario autenticado.
class _PantallaErrorSesion extends StatelessWidget {
  const _PantallaErrorSesion({
    required this.detalle,
    required this.alReintentar,
  });

  final String detalle;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 54),
              const SizedBox(height: 18),
              Text(
                'No pudimos cargar tu perfil',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 10),
              Text(
                detalle,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colorTextoSuave, fontSize: 12),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: alReintentar,
                style: FilledButton.styleFrom(
                  backgroundColor: context.colorPrincipal,
                  shape: const StadiumBorder(),
                ),
                child: const Text('Reintentar'),
              ),
              TextButton(
                onPressed: () => Supabase.instance.client.auth.signOut(),
                child: const Text('Cerrar sesión'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
