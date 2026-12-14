import 'package:flutter/material.dart' show BuildContext;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../configuracion_aplicacion/modo_local.dart';
import '../../../elementos_compartidos/tiempo_real/escucha_tabla.dart';
import '../datos/servicio_push.dart';
import '../modelos/notificacion.dart';
import '../../../elementos_compartidos/estados_aplicacion/aviso_seguro.dart';
import '../../../elementos_compartidos/sesion/sesion_usuario.dart';

/// Notificaciones del usuario y su contador de no leidas.
///
/// Singleton porque lo comparten la campana del encabezado (contador) y la
/// pantalla de la lista. Escucha Realtime para reaccionar al instante y,
/// como respaldo ante cortes del websocket, refresca al abrir la pantalla.
class ControladorNotificaciones extends ChangeNotifier with AvisoSeguro {
  ControladorNotificaciones._();

  static final ControladorNotificaciones instancia =
      ControladorNotificaciones._();

  SupabaseClient get _cliente => Supabase.instance.client;

  /// Las de la tabla `notifications`.
  List<Notificacion> _reales = const [];

  /// Avisos de vista previa (Publicidad y Partners con datos de ejemplo).
  /// Viven solo en memoria: nunca se escriben en la tabla.
  final List<Notificacion> _simuladas = [];

  List<Notificacion> get notificaciones {
    if (_simuladas.isEmpty) return _reales;
    return [..._simuladas, ..._reales]
      ..sort((a, b) => b.creadaEn.compareTo(a.creadaEn));
  }

  set notificaciones(List<Notificacion> valor) => _reales = valor;

  /// Agrega un aviso de vista previa. La [clave] evita duplicados: un aviso
  /// nuevo con la misma clave reemplaza al anterior en vez de sumarse.
  void agregarSimulada({
    required String clave,
    required String tipo,
    required String titulo,
    required String cuerpo,
    required void Function(BuildContext context) abrir,
    DateTime? cuando,
  }) {
    _simuladas
      ..removeWhere((n) => n.id == 'sim:$clave')
      ..add(
        Notificacion(
          id: 'sim:$clave',
          tipo: tipo,
          titulo: titulo,
          cuerpo: cuerpo,
          creadaEn: cuando ?? DateTime.now(),
          abrirSimulada: abrir,
        ),
      );
    notifyListeners();
  }

  /// Para las pruebas y al cerrar sesión.
  void limpiarSimuladas() {
    if (_simuladas.isEmpty) return;
    _simuladas.clear();
    notifyListeners();
  }

  bool cargando = false;
  String? error;
  EscuchaTabla? _escucha;
  final Set<String> _idsConocidos = {};

  int get noLeidas => notificaciones.where((n) => !n.leida).length;

  Future<void> cargar() async {
    if (ModoLocal.activo) {
      cargando = false;
      error = null;
      avisar();
      return;
    }
    final usuario = _cliente.auth.currentUser;
    if (usuario == null) return;

    cargando = true;
    error = null;
    avisar();
    try {
      final filas = await _cliente
          .from('notifications')
          .select()
          .order('created_at', ascending: false)
          .limit(60);
      notificaciones = filas.map(Notificacion.desdeMapa).toList();
      _idsConocidos.addAll(notificaciones.map((n) => n.id));
    } catch (_) {
      error = 'No se pudieron cargar tus notificaciones.';
    } finally {
      cargando = false;
      notifyListeners();
    }

    // Una sola escucha por sesion, filtrada a los avisos propios. El sondeo
    // interno del ayudante cubre los cortes del websocket.
    _escucha ??= EscuchaTabla(
      tabla: 'notifications',
      filtro: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'user_id',
        value: usuario.id,
      ),
      alCambiar: _refrescarEnSilencio,
    )..iniciar();
  }

  /// Refresca sin tocar el indicador de carga: la campana no debe parpadear.
  Future<void> _refrescarEnSilencio() async {
    try {
      final filas = await _cliente
          .from('notifications')
          .select()
          .order('created_at', ascending: false)
          .limit(60);
      final actualizadas = filas.map(Notificacion.desdeMapa).toList();
      final nuevas = actualizadas
          .where((n) => !_idsConocidos.contains(n.id) && !n.leida)
          .toList();

      notificaciones = actualizadas;
      _idsConocidos.addAll(actualizadas.map((n) => n.id));
      notifyListeners();

      // Un admin aprobo o rechazo la marca de egresado: el perfil cambio en
      // el servidor, y sin esto la app seguia diciendo "en revision" hasta
      // reiniciarla.
      if (nuevas.any((n) => n.tipo == 'egresado_resuelto')) {
        await SesionUsuario.instancia.cargar(forzar: true);
      }

      // Android convierte aquí la fila nueva en un aviso local. En iPhone el
      // servidor ya envió esa misma fila directamente mediante APNs.
      for (final notificacion in nuevas.reversed) {
        await ServicioPush.mostrar(notificacion);
      }
    } catch (_) {
      // Se reintenta en el siguiente evento o sondeo.
    }
  }

  Future<void> marcarLeida(Notificacion notificacion) async {
    if (notificacion.leida) return;
    if (notificacion.esSimulada) {
      final i = _simuladas.indexWhere((n) => n.id == notificacion.id);
      if (i >= 0) _simuladas[i] = _simuladas[i].comoLeida(DateTime.now());
      notifyListeners();
      return;
    }
    try {
      await _cliente
          .from('notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', notificacion.id);
      await cargar();
    } catch (_) {
      // Sin drama: seguira apareciendo como no leida.
    }
  }

  Future<void> marcarTodasLeidas() async {
    for (var i = 0; i < _simuladas.length; i++) {
      if (!_simuladas[i].leida) {
        _simuladas[i] = _simuladas[i].comoLeida(DateTime.now());
      }
    }
    try {
      await _cliente
          .from('notifications')
          .update({'read_at': DateTime.now().toUtc().toIso8601String()})
          .filter('read_at', 'is', null);
      await cargar();
    } catch (_) {}
  }

  /// Al cerrar sesion: sin esto, el siguiente usuario veria avisos ajenos.
  void limpiar() {
    notificaciones = const [];
    _simuladas.clear();
    _idsConocidos.clear();
    _escucha?.detener();
    _escucha = null;
    notifyListeners();
  }
}
