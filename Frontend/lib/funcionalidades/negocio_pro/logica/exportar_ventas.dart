import '../modelos/modelos_pro.dart';

/// Las ventas como planilla (CSV) que se abre bien en Excel y en Google
/// Sheets en español: separador punto y coma, decimales con coma y la marca
/// UTF-8 al principio para que los acentos no salgan rotos.
String ventasACsv(List<LineaVentaPro> lineas) {
  final filas = <List<String>>[
    [
      'Fecha',
      'Canal',
      'Producto',
      'Variante',
      'Cantidad',
      'Precio (Bs)',
      'Total (Bs)',
      'Costo (Bs)',
      'Ganancia (Bs)',
    ],
    for (final linea in lineas)
      [
        linea.fecha,
        _canal(linea.canal),
        linea.producto,
        linea.variante ?? '',
        '${linea.cantidad}',
        _decimal(linea.precio),
        _decimal(linea.ingresos),
        linea.costo == null ? '' : _decimal(linea.costo!),
        linea.ganancia == null ? '' : _decimal(linea.ganancia!),
      ],
  ];
  return '﻿${filas.map((fila) => fila.map(_celda).join(';')).join('\r\n')}\r\n';
}

String nombreArchivoVentas(String local, DateTime desde, DateTime hasta) {
  final limpio = local
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'ventas-${limpio.isEmpty ? 'mi-local' : limpio}-'
      '${_fecha(desde)}-al-${_fecha(hasta)}.csv';
}

String _canal(String canal) => switch (canal) {
  'pedido' => 'App',
  'en_mano' => 'En mano',
  'envio' => 'Envío',
  _ => canal,
};

String _decimal(double valor) => valor.toStringAsFixed(2).replaceAll('.', ',');

String _fecha(DateTime fecha) =>
    '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-'
    '${fecha.day.toString().padLeft(2, '0')}';

String _celda(String valor) {
  if (valor.contains(RegExp(r'[;"\r\n]'))) {
    return '"${valor.replaceAll('"', '""')}"';
  }
  return valor;
}
