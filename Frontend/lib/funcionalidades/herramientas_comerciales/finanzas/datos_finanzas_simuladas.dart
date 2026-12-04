import 'package:flutter/foundation.dart';

/// Datos de ejemplo para las pestañas Estadísticas e Inventario de Mis
/// finanzas. Viven aparte de `RepositorioFinanzasLocal` (el real, que sigue
/// alimentando el Resumen): nada de aquí se mezcla con ventas reales.

enum PeriodoEstadisticas { semana, mes }

@immutable
class VentaPorBloque {
  const VentaPorBloque(this.nombre, this.horas, this.ventasBs);

  final String nombre;
  final String horas;
  final double ventasBs;
}

@immutable
class ProductoVendido {
  const ProductoVendido(this.nombre, this.emoji, this.unidades);

  final String nombre;
  final String emoji;
  final int unidades;
}

@immutable
class EstadisticasVentas {
  const EstadisticasVentas({
    required this.ventasBs,
    required this.ventasAnterioresBs,
    required this.pedidos,
    required this.etiquetas,
    required this.ventas,
    required this.ventasAnteriores,
    required this.porHorario,
    required this.masVendidos,
    required this.pedidosPorPublicidad,
    required this.ventasPorPublicidadBs,
    required this.inversionCreditos,
  });

  final double ventasBs;

  /// Lo del periodo anterior (la semana o el mes pasado).
  final double ventasAnterioresBs;
  final int pedidos;

  /// Una etiqueta por barra: días o semanas.
  final List<String> etiquetas;
  final List<double> ventas;
  final List<double> ventasAnteriores;
  final List<VentaPorBloque> porHorario;
  final List<ProductoVendido> masVendidos;
  final int pedidosPorPublicidad;
  final double ventasPorPublicidadBs;
  final int inversionCreditos;
}

@immutable
class ItemInventario {
  const ItemInventario({
    required this.nombre,
    required this.emoji,
    required this.existencias,
    required this.preparadas,
    required this.vendidas,
    required this.promedioManana,
    required this.recomendadoManana,
  });

  final String nombre;
  final String emoji;

  /// Lo que queda ahora para vender.
  final int existencias;

  /// Lo que se preparó hoy.
  final int preparadas;
  final int vendidas;

  /// Lo que se suele vender el mismo día de la semana que mañana.
  final int promedioManana;

  /// Lo que conviene preparar mañana.
  final int recomendadoManana;

  int get sobrantes => (preparadas - vendidas).clamp(0, preparadas);
}

@immutable
class InventarioDelDia {
  const InventarioDelDia({required this.diaManana, required this.items});

  /// "martes".
  final String diaManana;
  final List<ItemInventario> items;
}

abstract interface class RepositorioFinanzasSimuladas {
  bool get esSimulado;
  Future<EstadisticasVentas> estadisticas(PeriodoEstadisticas periodo);
  Future<InventarioDelDia> inventario();
}

class RepositorioFinanzasEjemplo implements RepositorioFinanzasSimuladas {
  const RepositorioFinanzasEjemplo({
    this.demora = const Duration(milliseconds: 350),
    this.diaManana = 'martes',
  });

  final Duration demora;
  final String diaManana;

  @override
  bool get esSimulado => true;

  Future<T> _tras<T>(T valor) async {
    if (demora > Duration.zero) await Future<void>.delayed(demora);
    return valor;
  }

  static const _horario = [
    ('Mañana', '7 a 11'),
    ('Mediodía', '11 a 14'),
    ('Tarde', '14 a 18'),
    ('Noche', '18 a 22'),
  ];

  @override
  Future<EstadisticasVentas> estadisticas(PeriodoEstadisticas periodo) =>
      _tras(switch (periodo) {
        PeriodoEstadisticas.semana => EstadisticasVentas(
          ventasBs: 1840,
          ventasAnterioresBs: 1630,
          pedidos: 96,
          etiquetas: const ['L', 'M', 'X', 'J', 'V', 'S', 'D'],
          ventas: const [290, 205, 280, 330, 395, 210, 130],
          ventasAnteriores: const [260, 240, 250, 290, 330, 170, 90],
          porHorario: [
            for (final (i, (nombre, horas)) in _horario.indexed)
              VentaPorBloque(
                nombre,
                horas,
                const <double>[410, 820, 380, 230][i],
              ),
          ],
          masVendidos: const [
            ProductoVendido('Salteña de pollo', '🥟', 86),
            ProductoVendido('Menú del día', '🍛', 41),
            ProductoVendido('Café americano', '☕', 37),
          ],
          pedidosPorPublicidad: 18,
          ventasPorPublicidadBs: 324,
          inversionCreditos: 280,
        ),
        PeriodoEstadisticas.mes => EstadisticasVentas(
          ventasBs: 7260,
          ventasAnterioresBs: 7480,
          pedidos: 371,
          etiquetas: const ['Sem 1', 'Sem 2', 'Sem 3', 'Sem 4'],
          ventas: const [1720, 1810, 1890, 1840],
          ventasAnteriores: const [1900, 1880, 1950, 1750],
          porHorario: [
            for (final (i, (nombre, horas)) in _horario.indexed)
              VentaPorBloque(
                nombre,
                horas,
                const <double>[1620, 3240, 1480, 920][i],
              ),
          ],
          masVendidos: const [
            ProductoVendido('Salteña de pollo', '🥟', 338),
            ProductoVendido('Menú del día', '🍛', 172),
            ProductoVendido('Brownie', '🍫', 129),
          ],
          pedidosPorPublicidad: 64,
          ventasPorPublicidadBs: 1188,
          inversionCreditos: 960,
        ),
      });

  @override
  Future<InventarioDelDia> inventario() => _tras(
    InventarioDelDia(
      diaManana: diaManana,
      items: const [
        ItemInventario(
          nombre: 'Empanadas de queso',
          emoji: '🥟',
          existencias: 7,
          preparadas: 25,
          vendidas: 18,
          promedioManana: 17,
          recomendadoManana: 18,
        ),
        ItemInventario(
          nombre: 'Menú del día',
          emoji: '🍛',
          existencias: 2,
          preparadas: 20,
          vendidas: 18,
          promedioManana: 21,
          recomendadoManana: 22,
        ),
        ItemInventario(
          nombre: 'Brownie',
          emoji: '🍫',
          existencias: 9,
          preparadas: 15,
          vendidas: 6,
          promedioManana: 6,
          recomendadoManana: 8,
        ),
        ItemInventario(
          nombre: 'Café americano',
          emoji: '☕',
          existencias: 40,
          preparadas: 30,
          vendidas: 27,
          promedioManana: 29,
          recomendadoManana: 30,
        ),
      ],
    ),
  );
}
