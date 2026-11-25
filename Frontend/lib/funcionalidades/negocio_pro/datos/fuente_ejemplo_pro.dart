import 'dart:math' as math;

import '../modelos/modelos_pro.dart';
import 'repositorio_pro.dart';

/// Un local de ejemplo, con cuatro meses de ventas, para probar y mostrar Pro
/// sin tocar la base. Hace en memoria lo mismo que las funciones `pro_*`:
/// recetas, tandas, compras y ventas en mano cambian lo que se ve.
class FuenteEjemploPro implements FuenteDatosPro {
  FuenteEjemploPro({DateTime? ahora, this.demora = Duration.zero})
    : _ahora = ahora ?? DateTime.now() {
    _sembrar();
  }

  final DateTime _ahora;

  /// Para que se vea la carga, como con la red de verdad.
  final Duration demora;

  final _productos = <_Producto>[];
  final _insumos = <_Insumo>[];
  final _ventas = <_Venta>[];
  var _siguienteId = 1;

  String _nuevoId(String prefijo) => '$prefijo-${_siguienteId++}';

  Future<T> _responder<T>(T Function() valor) async {
    if (demora > Duration.zero) await Future<void>.delayed(demora);
    return valor();
  }

  void _sembrar() {
    final queso = _Insumo('i-queso', 'Queso', 'kg', 3.5, 60, 1);
    final almidon = _Insumo('i-almidon', 'Almidón de yuca', 'kg', 4, 18, null);
    final huevos = _Insumo('i-huevos', 'Huevos', 'unidad', 24, 1, 6);
    final harina = _Insumo('i-harina', 'Harina', 'kg', 0.4, 9, 1);
    final chocolate = _Insumo('i-chocolate', 'Chocolate', 'kg', 1.2, 70, null);
    final azucar = _Insumo('i-azucar', 'Azúcar', 'kg', 2, 8, null);
    _insumos.addAll([queso, almidon, huevos, harina, chocolate, azucar]);

    _productos.addAll([
      _Producto('p-cunape', 'Cuñapé', '🧀', 3, 34)
        ..rinde = 40
        ..minimo = 15
        ..receta.addAll({queso.id: 1, almidon.id: .6, huevos.id: 4}),
      _Producto('p-empanada', 'Empanada de queso', '🥟', 6, 12)
        ..costoManual = 2.5
        ..minimo = 10
        ..variantes.addAll([
          const VariantePro(nombre: 'Queso', precio: 6),
          const VariantePro(nombre: 'Pollo', precio: 7),
        ]),
      _Producto('p-brownie', 'Brownie', '🍫', 8, 18)
        ..rinde = 16
        ..receta.addAll({
          chocolate.id: .35,
          harina.id: .25,
          azucar.id: .3,
          huevos.id: 4,
        }),
      _Producto('p-jugo', 'Jugo de maracuyá', '🧃', 5, 20),
    ]);

    // Cuatro meses de ventas: más entre semana, nada los domingos, picos a
    // media mañana y a media tarde. Siempre las mismas (semilla fija).
    final azar = math.Random(7);
    const porDia = {
      'p-cunape': 22,
      'p-empanada': 9,
      'p-brownie': 6,
      'p-jugo': 7,
    };
    const horas = [9, 10, 10, 11, 12, 13, 15, 15, 16, 16, 17, 18];
    for (var atras = 120; atras >= 1; atras--) {
      final dia = DateTime(_ahora.year, _ahora.month, _ahora.day - atras);
      if (dia.weekday == DateTime.sunday) continue;
      final ritmo = switch (dia.weekday) {
        DateTime.saturday => .35,
        DateTime.thursday || DateTime.friday => 1.25,
        _ => 1.0,
      };
      // Las ventas crecen de a poco: el local es nuevo.
      final crecimiento = .6 + .4 * (1 - atras / 120);
      for (final producto in _productos) {
        final esperadas = porDia[producto.id]! * ritmo * crecimiento;
        var unidades = (esperadas * (.7 + azar.nextDouble() * .6)).round();
        while (unidades > 0) {
          final cantidad = math.min(unidades, 1 + azar.nextInt(4));
          unidades -= cantidad;
          final hora = horas[azar.nextInt(horas.length)];
          final variante = producto.variantes.isEmpty
              ? null
              : producto.variantes[azar.nextInt(producto.variantes.length)];
          _ventas.add(
            _Venta(
              id: _nuevoId('v'),
              fecha: dia.add(Duration(hours: hora, minutes: azar.nextInt(60))),
              canal: azar.nextDouble() < .45 ? 'en_mano' : 'pedido',
              productoId: producto.id,
              nombre: producto.nombre,
              emoji: producto.emoji,
              variante: variante?.nombre,
              cantidad: cantidad,
              precio: variante?.precio ?? producto.precio,
              costoUnitario: _costo(producto),
            ),
          );
        }
      }
    }
  }

  double? _costo(_Producto producto) {
    if (producto.rinde != null && producto.receta.isNotEmpty) {
      var tanda = 0.0;
      producto.receta.forEach((insumoId, cantidad) {
        tanda += cantidad * _insumo(insumoId).costoPorUnidad;
      });
      return (tanda / producto.rinde! * 100).roundToDouble() / 100;
    }
    return producto.costoManual;
  }

  _Insumo _insumo(String id) =>
      _insumos.firstWhere((insumo) => insumo.id == id);

  _Producto _producto(String id) =>
      _productos.firstWhere((producto) => producto.id == id);

  Iterable<_Venta> _entre(DateTime desde, DateTime hasta) => _ventas.where(
    (venta) => !venta.fecha.isBefore(desde) && venta.fecha.isBefore(hasta),
  );

  @override
  Future<bool?> tengoPro() => _responder(() => true);

  @override
  Future<ResumenPro> resumen(String localId, DateTime desde, DateTime hasta) =>
      _responder(() {
        final ventas = _entre(desde, hasta).toList();
        final previas = _entre(desde.subtract(hasta.difference(desde)), desde);
        double ganancia(Iterable<_Venta> lista) => lista
            .where((venta) => venta.costoUnitario != null)
            .fold(0, (suma, venta) => suma + venta.ganancia!);

        final porDia = <String, List<_Venta>>{};
        final porHora = <(int, int), List<_Venta>>{};
        final porProducto = <String, List<_Venta>>{};
        for (final venta in ventas) {
          final fecha = venta.fecha;
          porDia
              .putIfAbsent(
                '${fecha.year}-${fecha.month.toString().padLeft(2, '0')}-'
                '${fecha.day.toString().padLeft(2, '0')}',
                () => [],
              )
              .add(venta);
          porHora.putIfAbsent((fecha.weekday, fecha.hour), () => []).add(venta);
          porProducto.putIfAbsent(venta.productoId, () => []).add(venta);
        }

        double suma(Iterable<_Venta> lista) =>
            lista.fold(0, (total, venta) => total + venta.total);

        return ResumenPro.desdeJson({
          'totales': {
            'ingresos': suma(ventas),
            'ingresos_sin_costo': suma(
              ventas.where((venta) => venta.costoUnitario == null),
            ),
            'costo': ventas.fold<double>(
              0,
              (total, venta) => total + (venta.costo ?? 0),
            ),
            'ganancia': ganancia(ventas),
            'ventas': ventas.length,
            'unidades': ventas.fold<int>(
              0,
              (total, venta) => total + venta.cantidad,
            ),
            'costos_estimados': false,
          },
          'anterior': {
            'ingresos': suma(previas),
            'ganancia': ganancia(previas),
            'ventas': previas.length,
          },
          'por_dia': [
            for (final entrada in porDia.entries)
              {
                'fecha': entrada.key,
                'ingresos': suma(entrada.value),
                'ganancia': ganancia(entrada.value),
              },
          ],
          'por_hora': [
            for (final entrada in porHora.entries)
              {
                'dia': entrada.key.$1,
                'hora': entrada.key.$2,
                'ingresos': suma(entrada.value),
                'ventas': entrada.value.length,
              },
          ],
          'por_producto':
              [
                for (final entrada in porProducto.entries)
                  {
                    'id': entrada.key,
                    'nombre': entrada.value.first.nombre,
                    'emoji': entrada.value.first.emoji,
                    'unidades': entrada.value.fold<int>(
                      0,
                      (total, venta) => total + venta.cantidad,
                    ),
                    'ingresos': suma(entrada.value),
                    'costo': entrada.value.every((v) => v.costoUnitario != null)
                        ? entrada.value.fold<double>(0, (t, v) => t + v.costo!)
                        : null,
                    'ganancia':
                        entrada.value.every((v) => v.costoUnitario != null)
                        ? ganancia(entrada.value)
                        : null,
                    'con_costo': entrada.value.every(
                      (v) => v.costoUnitario != null,
                    ),
                  },
              ]..sort(
                (a, b) => ((b['ganancia'] as double?) ?? -1).compareTo(
                  (a['ganancia'] as double?) ?? -1,
                ),
              ),
          'por_canal': {
            'pedidos': suma(ventas.where((venta) => venta.canal == 'pedido')),
            'en_mano': suma(ventas.where((venta) => venta.canal == 'en_mano')),
          },
        });
      });

  @override
  Future<List<LineaVentaPro>> ventasDetalle(
    String localId,
    DateTime desde,
    DateTime hasta,
  ) => _responder(
    () => [
      for (final venta in _entre(desde, hasta))
        LineaVentaPro(
          fecha:
              '${venta.fecha.year}-${venta.fecha.month.toString().padLeft(2, '0')}-'
              '${venta.fecha.day.toString().padLeft(2, '0')} '
              '${venta.fecha.hour.toString().padLeft(2, '0')}:'
              '${venta.fecha.minute.toString().padLeft(2, '0')}',
          canal: venta.canal,
          producto: venta.nombre,
          variante: venta.variante,
          cantidad: venta.cantidad,
          precio: venta.precio,
          ingresos: venta.total,
          costo: venta.costo,
          ganancia: venta.ganancia,
        ),
    ],
  );

  @override
  Future<List<ProductoPro>> productos(String localId) => _responder(
    () => [
      for (final producto in List.of(
        _productos,
      )..sort((a, b) => a.nombre.compareTo(b.nombre)))
        _aPro(producto),
    ],
  );

  ProductoPro _aPro(_Producto producto) {
    final receta = [
      for (final MapEntry(key: id, value: cantidad) in producto.receta.entries)
        ItemRecetaPro(
          insumoId: id,
          nombre: _insumo(id).nombre,
          unidad: _insumo(id).unidad,
          cantidad: cantidad,
          disponible: _insumo(id).cantidad,
          costoPorUnidad: _insumo(id).costoPorUnidad,
        ),
    ];
    return ProductoPro(
      id: producto.id,
      nombre: producto.nombre,
      emoji: producto.emoji,
      precio: producto.precio,
      stock: producto.stock,
      visible: true,
      costoManual: producto.costoManual,
      costo: _costo(producto),
      minimo: producto.minimo,
      rinde: receta.isEmpty ? null : producto.rinde,
      receta: receta,
      tandasPosibles: receta.isEmpty
          ? null
          : receta
                .map((item) => (item.disponible / item.cantidad).floor())
                .reduce(math.min),
      variantes: List.of(producto.variantes),
    );
  }

  @override
  Future<List<InsumoPro>> insumos(String localId) => _responder(
    () => [
      for (final insumo
          in _insumos..sort((a, b) => a.nombre.compareTo(b.nombre)))
        InsumoPro(
          id: insumo.id,
          nombre: insumo.nombre,
          unidad: insumo.unidad,
          cantidad: insumo.cantidad,
          costoPorUnidad: insumo.costoPorUnidad,
          minimo: insumo.minimo,
          usadoEn: [
            for (final producto in _productos)
              if (producto.receta.containsKey(insumo.id)) producto.nombre,
          ],
        ),
    ],
  );

  @override
  Future<SugerenciasPro> sugerencias(String localId) => _responder(() {
    final manana = DateTime(_ahora.year, _ahora.month, _ahora.day + 1);
    final hoy = DateTime(_ahora.year, _ahora.month, _ahora.day);
    final historial = _entre(
      hoy.subtract(const Duration(days: 28)),
      hoy,
    ).where((venta) => venta.fecha.weekday == manana.weekday);
    final filas = <Map<String, dynamic>>[];
    for (final producto in _productos) {
      final unidades = historial
          .where((venta) => venta.productoId == producto.id)
          .fold<int>(0, (total, venta) => total + venta.cantidad);
      final bajo =
          producto.minimo != null && producto.stock <= producto.minimo!;
      if (unidades == 0 && !bajo) continue;
      final pro = _aPro(producto);
      filas.add({
        'id': producto.id,
        'nombre': producto.nombre,
        'emoji': producto.emoji,
        'stock': producto.stock,
        'minimo': producto.minimo,
        'promedio': (unidades / 4 * 10).round() / 10,
        'preparar': math.max(0, (unidades / 4 * 1.15).ceil() - producto.stock),
        'rinde': pro.rinde,
        'tandas_posibles': pro.tandasPosibles,
      });
    }
    filas.sort(
      (a, b) => (b['promedio'] as num).compareTo(a['promedio'] as num),
    );
    return SugerenciasPro.desdeJson({
      'dia': manana.weekday,
      'productos': filas,
      'insumos_bajos': [
        for (final insumo in _insumos)
          if (insumo.minimo != null && insumo.cantidad <= insumo.minimo!)
            {
              'id': insumo.id,
              'nombre': insumo.nombre,
              'unidad': insumo.unidad,
              'cantidad': insumo.cantidad,
              'minimo': insumo.minimo,
            },
      ],
    });
  });

  @override
  Future<void> guardarProducto(
    String productoId, {
    required double? costo,
    required int? minimo,
  }) => _responder(() {
    _producto(productoId)
      ..costoManual = costo
      ..minimo = minimo;
  });

  @override
  Future<String> guardarInsumo(
    String localId, {
    String? id,
    required String nombre,
    required String unidad,
    required double cantidad,
    required double costoPorUnidad,
    required double? minimo,
  }) => _responder(() {
    final repetido = _insumos.any(
      (insumo) =>
          insumo.id != id &&
          insumo.nombre.trim().toLowerCase() == nombre.trim().toLowerCase(),
    );
    if (repetido) throw Exception('INSUMO_REPETIDO');
    if (id == null) {
      final nuevo = _Insumo(
        _nuevoId('i'),
        nombre.trim(),
        unidad,
        cantidad,
        costoPorUnidad,
        minimo,
      );
      _insumos.add(nuevo);
      return nuevo.id;
    }
    _insumo(id)
      ..nombre = nombre.trim()
      ..unidad = unidad
      ..cantidad = cantidad
      ..costoPorUnidad = costoPorUnidad
      ..minimo = minimo;
    return id;
  });

  @override
  Future<void> comprarInsumo(String insumoId, double cantidad, double pagado) =>
      _responder(() {
        final insumo = _insumo(insumoId);
        insumo
          ..costoPorUnidad =
              (insumo.cantidad * insumo.costoPorUnidad + pagado) /
              (insumo.cantidad + cantidad)
          ..cantidad = insumo.cantidad + cantidad;
      });

  @override
  Future<void> borrarInsumo(String insumoId) => _responder(() {
    _insumos.removeWhere((insumo) => insumo.id == insumoId);
    for (final producto in _productos) {
      producto.receta.remove(insumoId);
    }
  });

  @override
  Future<void> guardarReceta(
    String productoId, {
    required int? rinde,
    required List<({String insumoId, double cantidad})> items,
  }) => _responder(() {
    final producto = _producto(productoId)..receta.clear();
    if (items.isEmpty) {
      producto.rinde = null;
      return;
    }
    if (rinde == null || rinde < 1) throw Exception('RINDE_INVALIDO');
    producto.rinde = rinde;
    for (final item in items) {
      producto.receta.update(
        item.insumoId,
        (previa) => previa + item.cantidad,
        ifAbsent: () => item.cantidad,
      );
    }
  });

  @override
  Future<ResultadoTandaPro> registrarTanda(String productoId, int tandas) =>
      _responder(() {
        final producto = _producto(productoId);
        if (producto.rinde == null || producto.receta.isEmpty) {
          throw Exception('SIN_RECETA');
        }
        final faltan = [
          for (final MapEntry(key: id, value: cantidad)
              in producto.receta.entries)
            if (_insumo(id).cantidad < cantidad * tandas) _insumo(id).nombre,
        ];
        if (faltan.isNotEmpty) {
          throw Exception('INSUMOS_INSUFICIENTES: ${faltan.join(', ')}');
        }
        var costo = 0.0;
        producto.receta.forEach((id, cantidad) {
          final insumo = _insumo(id);
          costo += cantidad * tandas * insumo.costoPorUnidad;
          insumo.cantidad -= cantidad * tandas;
        });
        producto.stock += producto.rinde! * tandas;
        return ResultadoTandaPro(
          unidades: producto.rinde! * tandas,
          costo: costo,
          stock: producto.stock,
        );
      });

  @override
  Future<void> registrarVentaEnMano(
    String productoId,
    int cantidad, {
    String? variante,
  }) => _responder(() {
    final producto = _producto(productoId);
    if (cantidad < 1) throw Exception('CANTIDAD_INVALIDA');
    if (producto.stock < cantidad) throw Exception('STOCK_INSUFICIENTE');
    final elegida = producto.variantes
        .where((opcion) => opcion.nombre == variante)
        .firstOrNull;
    producto.stock -= cantidad;
    _ventas.add(
      _Venta(
        id: _nuevoId('v'),
        fecha: DateTime.now(),
        canal: 'en_mano',
        productoId: producto.id,
        nombre: producto.nombre,
        emoji: producto.emoji,
        variante: elegida?.nombre,
        cantidad: cantidad,
        precio: elegida?.precio ?? producto.precio,
        costoUnitario: _costo(producto),
      ),
    );
  });
}

class _Producto {
  _Producto(this.id, this.nombre, this.emoji, this.precio, this.stock);

  final String id;
  final String nombre;
  final String emoji;
  final double precio;
  int stock;
  double? costoManual;
  int? minimo;
  int? rinde;
  final receta = <String, double>{};
  final variantes = <VariantePro>[];
}

class _Insumo {
  _Insumo(
    this.id,
    this.nombre,
    this.unidad,
    this.cantidad,
    this.costoPorUnidad,
    this.minimo,
  );

  final String id;
  String nombre;
  String unidad;
  double cantidad;
  double costoPorUnidad;
  double? minimo;
}

class _Venta {
  const _Venta({
    required this.id,
    required this.fecha,
    required this.canal,
    required this.productoId,
    required this.nombre,
    required this.emoji,
    required this.variante,
    required this.cantidad,
    required this.precio,
    required this.costoUnitario,
  });

  final String id;
  final DateTime fecha;
  final String canal;
  final String productoId;
  final String nombre;
  final String emoji;
  final String? variante;
  final int cantidad;
  final double precio;
  final double? costoUnitario;

  double get total => precio * cantidad;

  double? get costo => costoUnitario == null ? null : costoUnitario! * cantidad;

  double? get ganancia => costo == null ? null : total - costo!;
}
