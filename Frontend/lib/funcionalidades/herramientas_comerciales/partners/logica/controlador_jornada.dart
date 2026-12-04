import 'package:flutter/foundation.dart';

import '../modelos/modelos_partners.dart';

/// La jornada en curso: lo entregado, lo vendido y el cierre de caja.
///
/// El Partner solo registra ventas de los productos asignados; no cambia
/// inventario ni precios. Aquí es una limitación de la interfaz, no una
/// regla de seguridad.
class ControladorJornada extends ChangeNotifier {
  ControladorJornada({
    required this.productos,
    required List<VentaJornada> ventas,
    required this.reloj,
  }) : _ventas = [...ventas];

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
