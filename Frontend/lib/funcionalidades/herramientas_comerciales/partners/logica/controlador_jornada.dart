import 'dart:async';

import 'package:flutter/foundation.dart';

import '../modelos/modelos_partners.dart';
import '../modelos/problema_partners.dart';

/// La jornada en curso: lo entregado, lo vendido y el cierre de caja.
///
/// El Partner solo registra ventas de los productos asignados; no cambia
/// inventario ni precios. Aquí es una limitación de la interfaz, no una
/// regla de seguridad.
class ControladorJornada extends ChangeNotifier {
  ControladorJornada({
    required List<ProductoAsignado> productos,
    required List<VentaJornada> ventas,
    required this.reloj,
  }) : productos = [...productos],
       _ventas = [...ventas];

  final List<ProductoAsignado> productos;
  final List<VentaJornada> _ventas;
  final DateTime Function() reloj;
  CierreJornada? cierre;

  List<VentaJornada> get ventas => List.unmodifiable(_ventas);

  int vendidas(String productoId) => _ventas
      .where((v) => v.productoId == productoId)
      .fold(0, (suma, v) => suma + v.cantidad);

  int quedan(ProductoAsignado p) => p.entregadas - vendidas(p.id);

  double total([MetodoPago? metodo]) => _ventas
      .where((v) => metodo == null || v.metodo == metodo)
      .fold(0, (suma, v) => suma + v.totalBs);

  bool get cerrada => cierre != null;

  /// Registra una venta. Devuelve false si no quedan unidades suficientes
  /// o la jornada ya se cerró.
  bool registrarVenta(
    ProductoAsignado producto,
    int cantidad,
    MetodoPago metodo,
  ) {
    if (cerrada || cantidad <= 0 || cantidad > quedan(producto)) return false;
    _ventas.add(
      VentaJornada(
        productoId: producto.id,
        cantidad: cantidad,
        totalBs: producto.precioBs * cantidad,
        metodo: metodo,
        hora: reloj(),
      ),
    );
    notifyListeners();
    return true;
  }

  /// Lo que llaman las pantallas: la simulación contesta al instante y el
  /// servidor (`ControladorJornadaServidor`) con un `Future`. Null es "hecho".
  /// [clave] solo la usa el servidor, para que reintentar no duplique.
  FutureOr<ProblemaAcuerdo?> vender(
    ProductoAsignado producto,
    int cantidad,
    MetodoPago metodo, {
    String? clave,
  }) => registrarVenta(producto, cantidad, metodo)
      ? null
      : (cerrada
            ? ProblemaAcuerdo.jornadaCerrada
            : ProblemaAcuerdo.sinUnidades);

  FutureOr<ProblemaAcuerdo?> cerrarJornada(double efectivoContadoBs) {
    cerrar(efectivoContadoBs);
    return null;
  }

  /// Simulación: el local entrega más productos a la jornada.
  void agregarEntrega(Iterable<ProductoAsignado> nuevos) {
    for (final n in nuevos) {
      final i = productos.indexWhere((p) => p.id == n.id);
      if (i < 0) {
        productos.add(n);
      } else {
        final p = productos[i];
        productos[i] = ProductoAsignado(
          id: p.id,
          productId: p.productId,
          nombre: p.nombre,
          emoji: p.emoji,
          precioBs: p.precioBs,
          entregadas: p.entregadas + n.entregadas,
        );
      }
    }
    notifyListeners();
  }

  CierreJornada cuadre({double? efectivoContadoBs}) {
    final esperado = total(MetodoPago.efectivo);
    return CierreJornada(
      efectivoEsperadoBs: esperado,
      efectivoContadoBs: efectivoContadoBs ?? esperado,
      qrBs: total(MetodoPago.qr),
      devueltas: {for (final p in productos) p.id: quedan(p)},
    );
  }

  void cerrar(double efectivoContadoBs) {
    if (cerrada) return;
    cierre = cuadre(efectivoContadoBs: efectivoContadoBs);
    notifyListeners();
  }
}
