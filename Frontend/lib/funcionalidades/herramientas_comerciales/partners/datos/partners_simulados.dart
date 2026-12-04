import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../pedidos/pantalla/pantalla_chat_pedido.dart' show FuenteChat;
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import '../modelos/problema_partners.dart';
import 'fuente_partners.dart';

/// Lo de [FuentePartners] que la simulación no tiene o resuelve sin hacer
/// nada: no carga, no hay servidor, no hay fotos que subir.
///
/// Lo que sí es de la simulación (acuerdos, directorio, jornada de ejemplo)
/// sigue en `RegistroPartners`.
mixin PartnersSimulados on ChangeNotifier implements FuentePartners {
  // Lo que el registro ya tiene y esto usa.
  void prepararLocal(LocalContratante local);

  @override
  FutureOr<ProblemaAcuerdo?> cancelar(String acuerdoId);

  @override
  bool get esSimulado => true;

  @override
  bool get cargando => false;

  @override
  Object? get falloCarga => null;

  @override
  Future<void> cargarEstudiante() async {}

  @override
  Future<void> cargarLocal(LocalContratante local) async =>
      prepararLocal(local);

  @override
  Future<void> recargar() async {}

  @override
  Future<Acuerdo?> cargarAcuerdo(String id) async => acuerdo(id);

  @override
  Listenable get insignias => this;

  @override
  bool accionEnCurso(String clave) => false;

  @override
  FuenteChat? fuenteChat({
    required LocalContratante local,
    required String partnerId,
    String? conversacionId,
  }) => null;

  /// Retirar una invitación es cancelarla.
  @override
  FutureOr<ProblemaAcuerdo?> retirarInvitacion(String acuerdoId) =>
      cancelar(acuerdoId);

  // Las fotos de ejemplo no se firman: no hay bucket.

  @override
  String? urlFoto(String ruta) => null;

  @override
  Future<void> firmarFotos(Iterable<String> rutas) async {}

  // La bandeja la arma el registro con sus conversaciones de ejemplo; aquí
  // no hay nada que pedir ni que escuchar.

  @override
  Future<void> cargarBandeja() async {}

  @override
  Stream<List<ConversacionPartners>> escucharBandeja() => const Stream.empty();

  @override
  int get sinLeer => conversaciones.fold(0, (s, c) => s + c.sinLeer);

  // Baja y reactivación de ejemplo: el perfil se conserva.

  var _deBaja = false;

  @override
  bool get deBaja => _deBaja;

  @override
  FutureOr<ProblemaAcuerdo?> darmeDeBaja() {
    final vigentes = delPartner(
      miId,
    ).any((a) => estadoVisible(a) == EstadoAcuerdo.aceptada);
    if (vigentes) return ProblemaAcuerdo.tieneAcuerdosVigentes;
    _deBaja = true;
    notifyListeners();
    return null;
  }

  @override
  FutureOr<ProblemaAcuerdo?> reactivar() {
    _deBaja = false;
    notifyListeners();
    return null;
  }

  // Entregas de ejemplo: un catálogo fijo, con su stock que baja.

  static const _catalogo = [
    ProductoEntregable(
      id: 'j1',
      nombre: 'Salteña de pollo',
      emoji: '🥟',
      precioBs: 9,
      stock: 40,
    ),
    ProductoEntregable(
      id: 'j2',
      nombre: 'Jugo de naranja',
      emoji: '🧃',
      precioBs: 7,
      stock: 30,
    ),
    ProductoEntregable(
      id: 'j3',
      nombre: 'Brownie',
      emoji: '🍫',
      precioBs: 8,
      stock: 20,
    ),
    ProductoEntregable(
      id: 'j4',
      nombre: 'Empanada de queso',
      emoji: '🥐',
      precioBs: 6,
      stock: 3,
    ),
  ];
  final _entregado = <String, int>{};

  @override
  Future<List<ProductoEntregable>> productosParaEntregar(
    String localId,
  ) async => [
    for (final p in _catalogo)
      if (p.stock - (_entregado[p.id] ?? 0) > 0)
        ProductoEntregable(
          id: p.id,
          nombre: p.nombre,
          emoji: p.emoji,
          precioBs: p.precioBs,
          stock: p.stock - (_entregado[p.id] ?? 0),
        ),
  ];

  @override
  FutureOr<ProblemaAcuerdo?> entregarProductos(
    Acuerdo acuerdo,
    List<ItemEntrega> items,
  ) {
    final nuevos = <ProductoAsignado>[];
    for (final i in items) {
      final p = _catalogo.where((c) => c.id == i.productId).firstOrNull;
      if (p == null) return ProblemaAcuerdo.productoNoDisponible;
      if (i.cantidad < 1 || i.cantidad > p.stock - (_entregado[p.id] ?? 0)) {
        return ProblemaAcuerdo.stockInsuficiente;
      }
      nuevos.add(
        ProductoAsignado(
          id: p.id,
          nombre: p.nombre,
          emoji: p.emoji,
          precioBs: p.precioBs,
          entregadas: i.cantidad,
        ),
      );
    }
    for (final i in items) {
      _entregado[i.productId] = (_entregado[i.productId] ?? 0) + i.cantidad;
    }
    jornada(acuerdo).agregarEntrega(nuevos);
    notifyListeners();
    return null;
  }

  @override
  FutureOr<ProblemaAcuerdo?> valorar(
    String jornadaId, {
    required int puntualidad,
    required int trato,
    required int ventas,
  }) => ProblemaAcuerdo.noDisponible;

  @override
  Future<List<ResumenJornada>> misJornadas({
    String? localId,
    int dias = 30,
  }) async => const [];
}
