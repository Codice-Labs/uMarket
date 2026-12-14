import 'dart:async';

import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/modo_local.dart';
import '../../notificaciones/logica/controlador_notificaciones.dart';
import 'anuncios_circulacion_compartido.dart';
import 'datos/fuente_publicidad.dart';
import 'datos/repositorio_publicidad_simulado.dart';
import 'datos/repositorio_publicidad_supabase.dart';
import 'logica/controlador_publicidad.dart';
import 'logica/controlador_publicidad_servidor.dart';
import 'pantalla/pantalla_detalle_campana.dart';

/// Un solo estado de Publicidad para toda la sesión: lo comparten la
/// pantalla, Mis finanzas y los avisos (que pueden abrir una campaña aunque
/// la pantalla ya se haya cerrado).
///
/// Con la app de verdad es `ControladorPublicidadServidor`. La simulación con
/// datos de ejemplo (`ControladorPublicidad`) queda solo para
/// `ModoLocal.activo`, para los demos locales ([usarSimulacion]) y para las
/// pruebas.
///
/// Hay una sola instancia en toda la sesión, creada la primera vez que se
/// pide. Al cerrar sesión o entrar con otra cuenta se vacía en vez de crear
/// otra: nada de la cuenta anterior queda en memoria (saldo, campañas,
/// movimientos, fotos subidas).
abstract final class PublicidadCompartida {
  static FuentePublicidad? _fuente;

  /// La fuente que creó esta clase (la real o la de ejemplo), y no una
  /// prueba: es la única que se suelta (`dispose`) al cambiarla.
  static ChangeNotifier? _propio;
  static String? _usuario;

  /// La fuente de datos de Publicidad de esta sesión, ya pidiendo sus datos
  /// si todavía no los tiene. Es la que usan Mis finanzas y los avisos, que no
  /// saben de qué local son: el servidor lo resuelve con el del dueño.
  static FuentePublicidad get controlador {
    final f = _fuente ??= _crear();
    // La simulación y el servidor piden una sola vez (o cuando los datos
    // ya son viejos): llamarlo de nuevo no repite nada.
    unawaited(f.asegurarCarga());
    return f;
  }

  /// La fuente para el local [localId] (el de Mi local). Sin local, la
  /// misma que [controlador].
  static FuentePublicidad para(String? localId) {
    final f = _fuente ??= _crear();
    if (f is ControladorPublicidadServidor && localId != null) {
      f.usarLocal(localId);
    }
    return f;
  }

  static FuentePublicidad _crear() => ModoLocal.activo ? _simulada() : _real();

  /// La simulación, conectada para que un aviso abra su campaña.
  static ControladorPublicidad _simulada() {
    late final ControladorPublicidad c;
    c = ControladorPublicidad(
      RepositorioPublicidadSimulado(),
      // Una revisión cada medio minuto alcanza para avisar a tiempo.
      revisarCada: const Duration(seconds: 30),
      abrirCampana: (context, id) => Navigator.of(
        context,
      ).push(PantallaDetalleCampana.ruta(controlador: c, id: id)),
    )..asegurarCarga();
    _propio = c;
    return c;
  }

  /// El cliente real. Escucha los avisos de la app: uno nuevo de un anuncio
  /// vuelve a leer el estado.
  static ControladorPublicidadServidor _real() {
    final c = ControladorPublicidadServidor(
      repositorio: RepositorioPublicidadSupabase(),
      avisos: ControladorNotificaciones.instancia,
      leerAvisos: () => ControladorNotificaciones.instancia.notificaciones,
    );
    _propio = c;
    return c;
  }

  /// Para los demos locales (`main_demo_*.dart`), cuyo servidor de juguete no
  /// conoce las funciones de Publicidad: usan los datos de ejemplo. Pedirlo
  /// de nuevo con la simulación puesta no crea otra.
  static void usarSimulacion() {
    final actual = _fuente;
    if (actual is ControladorPublicidad && identical(actual, _propio)) return;
    _cambiar(null);
    _fuente = _simulada();
  }

  /// Las pruebas ponen la fuente que necesitan (null: la de siempre, que se
  /// crea de nuevo al pedirla).
  @visibleForTesting
  static set fuente(FuentePublicidad? valor) => _cambiar(valor);

  static void _cambiar(FuentePublicidad? nueva) {
    _fuente = nueva;
    _usuario = null;
    // La fuente que creó esta clase y ya no se usa suelta lo que escuchaba
    // (los avisos de la app, el reloj de revisión). Las que ponen las
    // pruebas son suyas.
    final propio = _propio;
    if (propio != null && !identical(propio, nueva)) {
      propio.dispose();
      _propio = null;
    }
  }

  /// Vacía lo de la cuenta que se va. No hace nada con la simulación (sus
  /// datos de ejemplo no son de ninguna cuenta).
  static void limpiar() {
    if (_fuente case final ControladorPublicidadServidor c) c.limpiar();
    // Lo que vio el comprador en el banner tampoco pasa a la cuenta siguiente.
    AnunciosCirculacionCompartido.limpiar();
  }

  /// La sesión se cerró: se vacía todo y no queda cuenta conocida.
  static void alCerrarSesion() {
    _usuario = null;
    limpiar();
  }

  /// Cada evento de sesión pasa por aquí: si la cuenta es otra que la que
  /// estaba (entró otra sin que se cerrara la anterior), se vacía.
  static void alCambiarSesion(String? usuarioId) {
    final anterior = _usuario;
    _usuario = usuarioId;
    if (anterior != null && anterior != usuarioId) limpiar();
  }
}
