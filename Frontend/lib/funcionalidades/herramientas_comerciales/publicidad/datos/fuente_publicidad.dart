import 'dart:async';

import 'package:flutter/foundation.dart';

import '../modelos/catalogo_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import 'repositorio_publicidad.dart';

/// Lo que las pantallas de Publicidad le piden a "los datos de Publicidad".
///
/// Hay dos: `ControladorPublicidad` (la simulación en memoria, con datos de
/// ejemplo) y `ControladorPublicidadServidor` (el servidor real). Las
/// pantallas solo conocen esta fachada.
///
/// LECTURAS: siempre síncronas, desde lo ya cargado. Con servidor, la carga la
/// piden las pantallas ([asegurarCarga], [cargar]) y esperan [cargando] /
/// [error].
///
/// ACCIONES: devuelven `FutureOr`: la simulación contesta al instante
/// (síncrono) y el servidor con un `Future`. Con servidor, un rechazo (sin
/// saldo, hora llena) o un fallo del camino (sin red) se lanza como
/// `FalloPublicidad`; la simulación devuelve null cuando algo no cabe.
abstract class FuentePublicidad implements Listenable {
  /// Las lecturas del catálogo y las horas: [RepositorioPublicidad.ahora],
  /// `categorias`, `inventario`, `paquetes`, `sugerencias`, `clasificar`,
  /// `horasLibresHoy` y `mejoresHoras`. Todas son síncronas.
  RepositorioPublicidad get repositorio;

  /// Mientras se piden los datos por primera vez.
  bool get cargando;

  /// Por qué no se pudieron cargar (un `FalloPublicidad`), o null.
  Object? get error;

  /// Créditos del local.
  int get saldo;

  /// Entradas y salidas de créditos, la más reciente primero.
  List<MovimientoCredito> get movimientos;

  /// Carga una sola vez aunque varias pantallas lo pidan. Con servidor
  /// vuelve a pedir si no hay datos, si la última vez falló o si pasó más de
  /// un minuto.
  Future<void> asegurarCarga();

  /// Vuelve a pedir todo (tirar para refrescar, "Reintentar").
  Future<void> cargar();

  /// Pendientes y activas, juntas: primero lo que circula, después por la
  /// próxima hora.
  List<Campana> misAnuncios([DateTime? ahora]);

  /// Para Mis finanzas, donde se ven los resultados.
  List<Campana> get finalizadas;

  Campana? campana(String id);

  /// Créditos de contratar [horas] en un día.
  int costoDe(int horas);

  /// Las horas que se pueden contratar para ese borrador en el día que
  /// eligió (`b.dia`): las de hoy desde la hora siguiente a la actual, o las
  /// de mañana desde la apertura.
  List<int> horasLibres(BorradorCampana b);

  /// Smart Timing: elige las horas del borrador en su día. Si ese día no
  /// alcanzan, baja las horas a las que sí se pueden entregar.
  void asignarHoras(BorradorCampana b);

  /// Si se puede programar para mañana. Con servidor, solo si la migración
  /// de "programar para mañana" ya está aplicada; la simulación siempre.
  bool get permiteManana;

  /// El día de mañana (sin hora) en la hora de La Paz.
  DateTime get manana;

  /// Si la recarga se hace dentro de la app (solo en la simulación). Con
  /// servidor los créditos los acredita un administrador: el botón pasa a
  /// "Pedir créditos".
  bool get recargaEnApp;

  /// Solo simulación: suma los créditos sin cobrar nada.
  void recargarSimulado(PaqueteCreditos p);

  // ---------------------------------------------------------- Pedir créditos
  //
  // MacIAs regala créditos VIRTUALES de Publicidad (no se cobra nada ni se
  // compra nada, y no tienen que ver con las fichas del casino): 15 créditos,
  // una vez al día por local, solo si el saldo es menor que 30.

  /// Cuántos créditos regala cada vez.
  int get regaloCreditos;

  /// El regalo es solo para quien tiene menos de esto.
  int get regaloSaldoMaximo;

  /// Si pedir créditos funcionaría ahora: no pidió hoy y tiene menos del tope.
  bool get puedePedirCreditos;

  /// Cuándo puede volver a pedir, si ya pidió hoy (en la hora de Bolivia).
  DateTime? get proximoPedido;

  /// Pide el regalo. Lanza `FalloPublicidad` si no se puede (ya pidió hoy,
  /// todavía tiene créditos, sin red...). Pedir dos veces con el mismo toque
  /// o reintentar tras una duda de red no regala dos veces: la clave del
  /// intento se conserva hasta que el servidor contesta.
  FutureOr<ResultadoRegalo> pedirCreditos();

  /// Si ya hay una acción corriendo con esa clave (doble toque): la segunda
  /// no se repite, devuelve lo mismo que la primera.
  bool accionEnCurso(String clave);

  /// Programa la campaña del borrador. La simulación devuelve null si falta
  /// algo, si alguna hora ya no está libre o si no alcanza el saldo; el
  /// servidor lanza `FalloPublicidad` con el motivo.
  FutureOr<Campana?> programar(BorradorCampana b, {required String nombre});

  FutureOr<void> pausar(String id);
  FutureOr<void> reanudar(String id);
}
