import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../configuracion_aplicacion/modo_local.dart';
import '../modelos/modelos_pro.dart';

/// De dónde salen los datos de Pro. Las pantallas reciben esto y no el
/// repositorio, para poder probarlas (y mostrarlas) con datos de ejemplo.
abstract interface class FuenteDatosPro {
  /// Nulo si no se pudo saber (sin red): no es lo mismo que "no tiene".
  Future<bool?> tengoPro();

  Future<ResumenPro> resumen(String localId, DateTime desde, DateTime hasta);

  Future<List<LineaVentaPro>> ventasDetalle(
    String localId,
    DateTime desde,
    DateTime hasta,
  );

  Future<List<ProductoPro>> productos(String localId);

  Future<List<InsumoPro>> insumos(String localId);

  Future<SugerenciasPro> sugerencias(String localId);

  Future<void> guardarProducto(
    String productoId, {
    required double? costo,
    required int? minimo,
  });

  Future<String> guardarInsumo(
    String localId, {
    String? id,
    required String nombre,
    required String unidad,
    required double cantidad,
    required double costoPorUnidad,
    required double? minimo,
  });

  Future<void> comprarInsumo(String insumoId, double cantidad, double pagado);

  Future<void> borrarInsumo(String insumoId);

  Future<void> guardarReceta(
    String productoId, {
    required int? rinde,
    required List<({String insumoId, double cantidad})> items,
  });

  Future<ResultadoTandaPro> registrarTanda(String productoId, int tandas);

  Future<void> registrarVentaEnMano(
    String productoId,
    int cantidad, {
    String? variante,
  });
}

/// Todo pasa por las funciones `pro_*` de la base, que exigen Pro y ser
/// dueño del local: la app nunca decide sola quién tiene Pro.
class RepositorioPro implements FuenteDatosPro {
  const RepositorioPro();

  SupabaseClient get _cliente => Supabase.instance.client;

  static String _instante(DateTime fecha) => fecha.toUtc().toIso8601String();

  Map<String, dynamic> _mapa(Object? valor) =>
      ((valor as Map?) ?? const {}).cast<String, dynamic>();

  List<Map<String, dynamic>> _lista(Object? valor) =>
      ((valor as List?) ?? const [])
          .map((fila) => (fila as Map).cast<String, dynamic>())
          .toList();

  @override
  Future<bool?> tengoPro() async {
    if (ModoLocal.activo) return false;
    try {
      return await _cliente.rpc('tengo_pro') == true;
    } on PostgrestException catch (fallo) {
      // La migracion de Pro todavia no esta aplicada: nadie tiene Pro.
      if (fallo.code == 'PGRST202') return false;
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ResumenPro> resumen(
    String localId,
    DateTime desde,
    DateTime hasta,
  ) async => ResumenPro.desdeJson(
    _mapa(
      await _cliente.rpc(
        'pro_resumen',
        params: {
          'p_local': localId,
          'p_desde': _instante(desde),
          'p_hasta': _instante(hasta),
        },
      ),
    ),
  );

  @override
  Future<List<LineaVentaPro>> ventasDetalle(
    String localId,
    DateTime desde,
    DateTime hasta,
  ) async => [
    for (final fila in _lista(
      await _cliente.rpc(
        'pro_ventas_detalle',
        params: {
          'p_local': localId,
          'p_desde': _instante(desde),
          'p_hasta': _instante(hasta),
        },
      ),
    ))
      LineaVentaPro.desdeJson(fila),
  ];

  @override
  Future<List<ProductoPro>> productos(String localId) async => [
    for (final fila in _lista(
      await _cliente.rpc('pro_productos', params: {'p_local': localId}),
    ))
      ProductoPro.desdeJson(fila),
  ];

  @override
  Future<List<InsumoPro>> insumos(String localId) async => [
    for (final fila in _lista(
      await _cliente.rpc('pro_insumos', params: {'p_local': localId}),
    ))
      InsumoPro.desdeJson(fila),
  ];

  @override
  Future<SugerenciasPro> sugerencias(String localId) async =>
      SugerenciasPro.desdeJson(
        _mapa(
          await _cliente.rpc('pro_sugerencias', params: {'p_local': localId}),
        ),
      );

  @override
  Future<void> guardarProducto(
    String productoId, {
    required double? costo,
    required int? minimo,
  }) => _cliente.rpc(
    'pro_guardar_producto',
    params: {'p_producto': productoId, 'p_costo': costo, 'p_minimo': minimo},
  );

  @override
  Future<String> guardarInsumo(
    String localId, {
    String? id,
    required String nombre,
    required String unidad,
    required double cantidad,
    required double costoPorUnidad,
    required double? minimo,
  }) async {
    final guardado = await _cliente.rpc(
      'pro_guardar_insumo',
      params: {
        'p_local': localId,
        'p_id': id,
        'p_nombre': nombre,
        'p_unidad': unidad,
        'p_cantidad': cantidad,
        'p_costo_por_unidad': costoPorUnidad,
        'p_minimo': minimo,
      },
    );
    return '$guardado';
  }

  @override
  Future<void> comprarInsumo(String insumoId, double cantidad, double pagado) =>
      _cliente.rpc(
        'pro_comprar_insumo',
        params: {'p_id': insumoId, 'p_cantidad': cantidad, 'p_pagado': pagado},
      );

  @override
  Future<void> borrarInsumo(String insumoId) =>
      _cliente.rpc('pro_borrar_insumo', params: {'p_id': insumoId});

  @override
  Future<void> guardarReceta(
    String productoId, {
    required int? rinde,
    required List<({String insumoId, double cantidad})> items,
  }) => _cliente.rpc(
    'pro_guardar_receta',
    params: {
      'p_producto': productoId,
      'p_rinde': rinde,
      'p_items': [
        for (final item in items)
          {'insumo_id': item.insumoId, 'cantidad': item.cantidad},
      ],
    },
  );

  @override
  Future<ResultadoTandaPro> registrarTanda(
    String productoId,
    int tandas,
  ) async => ResultadoTandaPro.desdeJson(
    _mapa(
      await _cliente.rpc(
        'pro_registrar_tanda',
        params: {'p_producto': productoId, 'p_tandas': tandas},
      ),
    ),
  );

  @override
  Future<void> registrarVentaEnMano(
    String productoId,
    int cantidad, {
    String? variante,
  }) => _cliente.rpc(
    'register_quick_sale',
    params: {
      'p_product_id': productoId,
      'p_quantity': cantidad,
      'p_variant': variante,
    },
  );
}
