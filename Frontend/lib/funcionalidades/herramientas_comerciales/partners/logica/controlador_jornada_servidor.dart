import 'dart:async';
import 'dart:math';

import '../datos/repositorio_partners.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import '../modelos/problema_partners.dart';
import 'acciones_unicas.dart';
import 'controlador_jornada.dart';
import 'errores_partners.dart';

/// Un identificador único para una venta (UUID v4), generado en el teléfono.
///
/// Es la llave que hace seguro reintentar: mandar dos veces la misma venta con
/// la misma clave registra UNA. No se reutiliza nada de otras funciones de la
/// app (el casino tiene el suyo): cada pieza genera la suya.
String nuevaClaveVenta([Random? azar]) {
  final r = azar ?? Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40; // versión 4
  b[8] = (b[8] & 0x3f) | 0x80; // variante
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-'
      '${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
}

/// La jornada de hoy de un acuerdo, con el servidor como dueño de los datos.
///
/// Es un [ControladorJornada] (lo que las pantallas ya usan: productos,
/// ventas, totales, cierre), pero lo que muestra es lo último que dijo el
/// servidor, y vender, cerrar o entregar son llamadas asíncronas.
///
/// Mientras la pantalla de la jornada está abierta ([iniciarSondeo]) se vuelve
/// a leer cada pocos segundos, para que el local vea lo que vende el Partner
/// y el Partner vea lo que el local le entregó. Con la pantalla cerrada no
/// corre nada.
class ControladorJornadaServidor extends ControladorJornada {
  ControladorJornadaServidor({
    required this.repositorio,
    required this.acuerdoId,
    this.jornadaId,
    this.buscarJornadaId,
    this.alCambiar,
    this.sondeo = const Duration(seconds: 15),
    DateTime Function()? reloj,
  }) : super(
         productos: const [],
         ventas: const [],
         reloj: reloj ?? DateTime.now,
       );

  final RepositorioPartners repositorio;
  final String acuerdoId;

  /// La jornada de hoy. null mientras el local no entrega productos.
  String? jornadaId;

  /// Cómo averiguar si la jornada ya existe (el local acaba de entregar).
  final Future<String?> Function()? buscarJornadaId;

  /// Se llama cuando algo cambió por una acción (para que quien lo creó
  /// refresque lo suyo).
  final void Function()? alCambiar;

  /// Cada cuánto se vuelve a leer mientras la pantalla está abierta.
  final Duration sondeo;

  JornadaPartners? _datos;
  FalloPartners? _fallo;
  var _cargando = false;
  var _sondeos = 0;
  var _desechado = false;
  Timer? _timer;
  final _acciones = AccionesUnicas();
  final _clavesPendientes = <String, String>{};

  /// Lo último que dijo el servidor, o null si todavía no hay jornada.
  JornadaPartners? get datos => _datos;

  /// Si se está leyendo la jornada por primera vez.
  bool get cargando => _cargando;

  /// Por qué no se pudo leer (sin red...), o null.
  FalloPartners? get fallo => _fallo;

  /// Si la jornada ya existe (el local le entregó productos).
  bool get existe => jornadaId != null;

  /// Si el servidor dice que ya la valoraron. null para el Partner, que no
  /// recibe ese dato.
  bool? get valorada => _datos?.valorada;

  /// Se cerró sola a medianoche y nadie contó el efectivo.
  bool get autocerrada => _datos?.cierre?.autocerrada ?? false;

  // ============================================================ Lo que ven las pantallas

  @override
  List<ProductoAsignado> get productos => _datos?.productos ?? const [];

  @override
  List<VentaJornada> get ventas => _datos?.ventas ?? const [];

  @override
  int vendidas(String productoId) => ventas
      .where((v) => v.productoId == productoId)
      .fold(0, (suma, v) => suma + v.cantidad);

  @override
  double total([MetodoPago? metodo]) => ventas
      .where((v) => metodo == null || v.metodo == metodo)
      .fold(0, (suma, v) => suma + v.totalBs);

  @override
  CierreJornada? get cierre => _datos?.cierre;

  @override
  set cierre(CierreJornada? valor) {
    // El cierre lo pone el servidor: aquí no se asigna a mano.
  }

  @override
  bool registrarVenta(
    ProductoAsignado producto,
    int cantidad,
    MetodoPago metodo,
  ) => throw UnsupportedError(
    'Con servidor se vende con vender(): es asíncrono.',
  );

  @override
  void cerrar(double efectivoContadoBs) => throw UnsupportedError(
    'Con servidor se cierra con cerrarJornada(): es asíncrono.',
  );

  // ============================================================ Leer

  /// Lee la jornada. Un fallo no se lanza: queda en [fallo] para que la
  /// pantalla muestre "Reintentar".
  Future<void> cargar() => _acciones.unaVez('cargar', _cargar);

  Future<void> _cargar() async {
    if (_desechado) return;
    final primera = _datos == null;
    if (primera) {
      _cargando = true;
      notifyListeners();
    }
    try {
      jornadaId ??= await buscarJornadaId?.call();
      final id = jornadaId;
      if (id != null) {
        final datos = await repositorio.jornada(id);
        if (_desechado) return;
        _datos = datos;
      }
      _fallo = null;
    } catch (error) {
      if (_desechado) return;
      _fallo = FalloPartners(traducirErrorPartners(error));
    } finally {
      _cargando = false;
      if (!_desechado) notifyListeners();
    }
  }

  /// Empieza a leer cada [sondeo] (mientras la pantalla de la jornada está
  /// abierta). Cada llamada debe acompañarse de su [detenerSondeo].
  void iniciarSondeo() {
    if (_desechado) return;
    _sondeos++;
    _timer ??= Timer.periodic(sondeo, (_) {
      // Una jornada cerrada ya no cambia (salvo la valoración, que la pide
      // quien valora).
      if (_datos?.cerrada ?? false) return;
      unawaited(cargar());
    });
  }

  void detenerSondeo() {
    if (_sondeos > 0) _sondeos--;
    if (_sondeos == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  // ============================================================ Acciones

  /// El Partner registra una venta. Devuelve null si quedó registrada.
  ///
  /// [clave] hace seguro el reintento. Si no se da, la controladora la
  /// recuerda: una venta que falló por la red (no se sabe si llegó) se
  /// reintenta con la MISMA clave; una que el servidor rechazó, con una
  /// nueva. El doble toque no manda dos veces.
  @override
  Future<ProblemaAcuerdo?> vender(
    ProductoAsignado producto,
    int cantidad,
    MetodoPago metodo, {
    String? clave,
  }) async {
    final id = jornadaId;
    if (id == null) return ProblemaAcuerdo.jornadaInexistente;
    if (_datos?.cerrada ?? false) return ProblemaAcuerdo.jornadaCerrada;
    if (cantidad < 1) return ProblemaAcuerdo.cantidadInvalida;

    final huella = '${producto.id}|$cantidad|${metodo.name}';
    final usada = clave ?? (_clavesPendientes[huella] ??= nuevaClaveVenta());
    return _acciones.unaVez('vender:$usada', () async {
      try {
        await repositorio.registrarVenta(
          jornadaId: id,
          jornadaProductoId: producto.id,
          cantidad: cantidad,
          metodo: metodo,
          clave: usada,
        );
      } catch (error) {
        final e = traducirErrorPartners(error, alVender: true);
        if (e.esDeInfraestructura) {
          // No se sabe si llegó: la clave se queda para el reintento.
          throw FalloPartners(e);
        }
        _clavesPendientes.remove(huella);
        if (e.problema.recargar) await cargar();
        return e.problema;
      }
      _clavesPendientes.remove(huella);
      await _refrescarTrasAccion();
      return null;
    });
  }

  /// Cualquiera de las dos partes cierra la caja con el efectivo contado.
  @override
  Future<ProblemaAcuerdo?> cerrarJornada(double efectivoContadoBs) async {
    final id = jornadaId;
    if (id == null) return ProblemaAcuerdo.jornadaInexistente;
    return _acciones.unaVez('cerrar', () async {
      try {
        final datos = await repositorio.cerrarJornada(id, efectivoContadoBs);
        if (!_desechado) {
          _datos = datos;
          notifyListeners();
        }
        alCambiar?.call();
        return null;
      } catch (error) {
        return _problema(error);
      }
    });
  }

  /// El dueño entrega productos. Abre la jornada si no existía.
  Future<ProblemaAcuerdo?> entregar(List<ItemEntrega> items) async {
    return _acciones.unaVez('entregar', () async {
      try {
        jornadaId = await repositorio.entregarProductos(acuerdoId, items);
        await _refrescarTrasAccion();
        alCambiar?.call();
        return null;
      } catch (error) {
        final e = traducirErrorPartners(error);
        // STOCK_INSUFICIENTE trae cuántas quedan ("Solo te quedan 2."): un
        // [ProblemaAcuerdo] no puede llevar ese dato, así que viaja como
        // fallo con su texto y quien llama lo muestra tal cual.
        if (e.detalle != null) {
          if (e.problema.recargar) unawaited(cargar());
          throw FalloPartners(e);
        }
        return _problema(error);
      }
    });
  }

  /// El dueño valora la jornada cerrada. YA_VALORADA cuenta como hecho.
  Future<ProblemaAcuerdo?> valorar({
    required int puntualidad,
    required int trato,
    required int ventas,
  }) async {
    final id = jornadaId;
    if (id == null) return ProblemaAcuerdo.jornadaInexistente;
    return _acciones.unaVez('valorar', () async {
      try {
        await repositorio.valorarJornada(
          id,
          puntualidad: puntualidad,
          trato: trato,
          ventas: ventas,
        );
      } catch (error) {
        final e = traducirErrorPartners(error);
        if (e.problema != ProblemaAcuerdo.yaValorada) return _problema(error);
      }
      await _refrescarTrasAccion();
      return null;
    });
  }

  /// Después de una acción que salió bien: vuelve a leer sin mostrar errores
  /// (la acción ya se hizo; un fallo al releer no la desdice).
  Future<void> _refrescarTrasAccion() async {
    final id = jornadaId;
    if (id == null || _desechado) return;
    try {
      final datos = await repositorio.jornada(id);
      if (_desechado) return;
      _datos = datos;
      _fallo = null;
      notifyListeners();
    } catch (_) {
      // El sondeo o el próximo toque la vuelven a leer.
    }
  }

  ProblemaAcuerdo _problema(Object error) {
    final e = traducirErrorPartners(error);
    if (e.esDeInfraestructura) throw FalloPartners(e);
    if (e.problema.recargar) unawaited(cargar());
    return e.problema;
  }

  @override
  void dispose() {
    _desechado = true;
    _timer?.cancel();
    _timer = null;
    _acciones.limpiar();
    super.dispose();
  }
}
