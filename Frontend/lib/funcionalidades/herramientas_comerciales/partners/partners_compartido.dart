import 'package:flutter/foundation.dart';

import '../../../configuracion_aplicacion/modo_local.dart';
import '../../notificaciones/logica/controlador_notificaciones.dart';
import 'datos/fotos_partners.dart';
import 'datos/fuente_partners.dart';
import 'datos/registro_partners.dart';
import 'datos/repositorio_partners_supabase.dart';
import 'logica/controlador_partners.dart';
import 'pantalla/chat_partners.dart';

/// Los datos de Partners que comparten la pestaña, Mi local y las insignias.
///
/// Con la app de verdad es `ControladorPartners` (el servidor). La
/// simulación con datos de ejemplo (`RegistroPartners`) queda solo para
/// `ModoLocal.activo`, para los demos locales (`usarSimulacion`) y para las
/// pruebas.
///
/// Hay una sola instancia en toda la sesión de la app, creada la primera vez
/// que se pide. Al cerrar sesión o entrar con otra cuenta se vacía
/// ([limpiar]) en vez de crear otra: nada de la cuenta anterior queda en
/// memoria (acuerdos, bandeja, insignias, fotos firmadas, sondeos).
abstract final class PartnersCompartido {
  static FuentePartners? _fuente;

  /// El cliente real, si lo creó esta clase (y no una prueba).
  static ControladorPartners? _propio;
  static String? _usuario;

  /// La fuente de datos de Partners de esta sesión.
  static FuentePartners get registro => _fuente ??= _crear();

  static FuentePartners _crear() => ModoLocal.activo ? _simulada() : _real();

  /// La simulación, conectada para que un aviso abra su conversación.
  static RegistroPartners _simulada() {
    final r = RegistroPartners.instancia;
    r.abrirChat ??= (context, a) => abrirChatPartners(
      context,
      registro: r,
      local: a.local,
      partnerId: a.partnerId,
      comoLocal: a.partnerId != r.miId,
    );
    return r;
  }

  /// El cliente real. Escucha los avisos de la app: uno nuevo de Partners
  /// vuelve a leer los acuerdos.
  static ControladorPartners _real() => _propio = ControladorPartners(
    repositorio: RepositorioPartnersSupabase(),
    fotos: FotosPartners(),
    avisos: ControladorNotificaciones.instancia,
    leerAvisos: () => ControladorNotificaciones.instancia.notificaciones,
  );

  /// Para los demos locales (`main_demo_*.dart`), cuyo servidor de juguete no
  /// conoce las funciones de Partners: usan los datos de ejemplo.
  static void usarSimulacion() => _cambiar(_simulada());

  /// Las pruebas ponen la fuente que necesitan (null: la de siempre, que se
  /// crea de nuevo al pedirla).
  @visibleForTesting
  static set fuente(FuentePartners? valor) => _cambiar(valor);

  static void _cambiar(FuentePartners? nueva) {
    _fuente = nueva;
    _usuario = null;
    // El cliente real que creó esta clase y ya no se usa suelta lo que
    // escuchaba (los avisos de la app). Los que ponen las pruebas son suyos.
    final propio = _propio;
    if (propio != null && !identical(propio, nueva)) {
      propio.dispose();
      _propio = null;
    }
  }

  /// Vacía lo de la cuenta que se va. No hace nada con la simulación (sus
  /// datos de ejemplo no son de ninguna cuenta).
  static void limpiar() {
    if (_fuente case final ControladorPartners c) c.limpiar();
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
