import 'package:flutter/material.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

import '../../../elementos_compartidos/imagenes/foto_red.dart';
import '../modelos/elemento_carrito.dart';
import 'selector_cantidad_producto.dart';

class TarjetaProductoCarrito extends StatelessWidget {
  const TarjetaProductoCarrito({
    required this.elemento,
    required this.vendedor,
    required this.alAumentar,
    required this.alDisminuir,
    required this.alEliminar,
    super.key,
  });
  final ElementoCarrito elemento;
  final String vendedor;
  final VoidCallback alAumentar;
  final VoidCallback alDisminuir;
  final VoidCallback alEliminar;

  @override
  Widget build(BuildContext context) {
    final imagen = elemento.producto.imagenUrl;
    final respaldo = Center(
      child: Text(
        elemento.producto.emoji,
        style: const TextStyle(fontSize: 38),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox.square(
              dimension: 94,
              child: ColoredBox(
                color: const Color(0xFFF5F3EF),
                child: imagen != null && imagen.isNotEmpty
                    ? FotoRed(url: imagen, anchoVisible: 94, alFallar: respaldo)
                    : respaldo,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  elemento.producto.nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (elemento.variante case final variante?)
                  Text(
                    variante.nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF777777),
                      fontSize: 12,
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  'Bs ${elemento.precioUnitario.toStringAsFixed(2)}',
                  style: const TextStyle(
                    color: ConfiguracionTema.naranjaCoral,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            children: [
              SelectorCantidadProducto(
                cantidad: elemento.cantidad,
                alDisminuir: alDisminuir,
                alAumentar: alAumentar,
              ),
              TextButton(
                onPressed: alEliminar,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF888888),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Quitar', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
