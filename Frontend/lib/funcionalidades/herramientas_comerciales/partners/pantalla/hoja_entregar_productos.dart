import 'dart:math' as matematicas;

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../diseno/fallo_partners.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import 'acciones_partners.dart';

/// Abre la hoja con la que el dueño del local entrega productos a su
/// Partner. Devuelve true si se entregó algo.
Future<bool?> mostrarHojaEntregar(
  BuildContext context, {
  required FuentePartners registro,
  required Acuerdo acuerdo,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => HojaEntregarProductos(registro: registro, acuerdo: acuerdo),
);

/// Los productos del local con stock, para repartirlos a un Partner antes de
/// empezar su jornada (o "Entregar más" durante ella).
///
/// Lo que se entrega sale del stock del local al instante; lo que sobre
/// vuelve al cerrar la jornada. El servidor admite de 1 a 30 productos y de
/// 1 a 1000 unidades de cada uno.
class HojaEntregarProductos extends StatefulWidget {
  const HojaEntregarProductos({
    required this.registro,
    required this.acuerdo,
    super.key,
  });

  final FuentePartners registro;
  final Acuerdo acuerdo;

  static const maximoProductos = 30;
  static const maximoUnidades = 1000;

  @override
  State<HojaEntregarProductos> createState() => _HojaEntregarProductosState();
}

class _HojaEntregarProductosState extends State<HojaEntregarProductos> {
  FuentePartners get _r => widget.registro;

  List<ProductoEntregable>? _productos;
  Object? _fallo;
  var _cargando = true;
  var _enviando = false;

  /// Por qué no se pudo entregar ("Solo te quedan 2."), dentro de la hoja
  /// porque un aviso quedaría tapado por ella.
  String? _aviso;

  /// producto -> unidades elegidas (solo las mayores que cero).
  final _cantidades = <String, int>{};

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _fallo = null;
    });
    try {
      final lista = await _r.productosParaEntregar(widget.acuerdo.local.id);
      if (!mounted) return;
      setState(() {
        _productos = [
          for (final p in lista)
            if (p.stock > 0) p,
        ];
        _cargando = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _fallo = error;
        _cargando = false;
      });
    }
  }

  int get _total => _cantidades.values.fold(0, (s, c) => s + c);

  int _tope(ProductoEntregable p) =>
      matematicas.min(p.stock, HojaEntregarProductos.maximoUnidades);

  void _cambiar(ProductoEntregable p, int delta) {
    final actual = _cantidades[p.id] ?? 0;
    final nuevo = (actual + delta).clamp(0, _tope(p));
    if (nuevo == actual) return;
    RetroalimentacionHaptica.seleccion();
    setState(() {
      _aviso = null;
      if (nuevo == 0) {
        _cantidades.remove(p.id);
      } else {
        _cantidades[p.id] = nuevo;
      }
    });
  }

  Future<void> _entregar() async {
    if (_enviando || _total == 0) return;
    setState(() {
      _enviando = true;
      _aviso = null;
    });
    final items = [
      for (final e in _cantidades.entries)
        ItemEntrega(productId: e.key, cantidad: e.value),
    ];
    final ok = await accionPartners(
      context,
      () => _r.entregarProductos(widget.acuerdo, items),
      exito: 'Productos entregados.',
      alFallar: (mensaje) {
        if (mounted) setState(() => _aviso = mensaje);
      },
    );
    if (!mounted) return;
    if (ok) {
      RetroalimentacionHaptica.exito();
      Navigator.of(context).pop(true);
      return;
    }
    // Pudo cambiar el stock mientras tanto: se vuelve a leer.
    setState(() {
      _enviando = false;
      _cantidades.clear();
    });
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final nombre = switch (widget.acuerdo.partnerNombre.trim()) {
      '' => 'tu Partner',
      final n => n.split(RegExp(r'\s+')).first,
    };
    final total = _total;
    final altoMaximo = MediaQuery.sizeOf(context).height * .85;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: altoMaximo),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Entregar a $nombre',
                  style: TextStyle(
                    color: context.colorTexto,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'Elige cuánto de cada producto le das para vender hoy.',
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 14),
                Flexible(child: _cuerpo(context)),
                const SizedBox(height: 12),
                if (_aviso case final aviso?) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      aviso,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colorAlerta(context),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  'Salen de tu stock ahora; lo que sobre vuelve al cerrar.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 10),
                BotonPrincipalAncho(
                  texto: _enviando
                      ? 'Entregando…'
                      : total == 0
                      ? 'Elige qué entregar'
                      : 'Entregar $total ${total == 1 ? 'producto' : 'productos'}',
                  icono: Icons.inventory_2_rounded,
                  alTocar: total == 0 || _enviando ? null : _entregar,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cuerpo(BuildContext context) {
    if (_cargando && _productos == null) {
      return const EsqueletoComercial(bloques: [64, 64, 64]);
    }
    if (_fallo != null && _productos == null) {
      return SingleChildScrollView(
        child: FalloPartnersPanel(error: _fallo, alReintentar: _cargar),
      );
    }
    final productos = _productos ?? const <ProductoEntregable>[];
    if (productos.isEmpty) {
      return const SingleChildScrollView(
        child: VacioComercial(
          icono: Icons.inventory_2_outlined,
          texto: 'No tienes productos con stock para entregar.',
        ),
      );
    }
    final lleno = _cantidades.length >= HojaEntregarProductos.maximoProductos;
    return ListView.separated(
      shrinkWrap: true,
      itemCount: productos.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final p = productos[i];
        final cantidad = _cantidades[p.id] ?? 0;
        return _FilaEntrega(
          producto: p,
          cantidad: cantidad,
          puedeQuitar: cantidad > 0 && !_enviando,
          puedeAgregar:
              cantidad < _tope(p) && !_enviando && (cantidad > 0 || !lleno),
          alQuitar: () => _cambiar(p, -1),
          alAgregar: () => _cambiar(p, 1),
        );
      },
    );
  }
}

class _FilaEntrega extends StatelessWidget {
  const _FilaEntrega({
    required this.producto,
    required this.cantidad,
    required this.puedeQuitar,
    required this.puedeAgregar,
    required this.alQuitar,
    required this.alAgregar,
  });

  final ProductoEntregable producto;
  final int cantidad;
  final bool puedeQuitar;
  final bool puedeAgregar;
  final VoidCallback alQuitar;
  final VoidCallback alAgregar;

  @override
  Widget build(BuildContext context) {
    final p = producto;
    return Semantics(
      label:
          '${p.nombre}, ${formatoBs(p.precioBs)}, stock ${p.stock}, '
          '$cantidad elegidas',
      child: PanelComercial(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          children: [
            Text(p.emoji, style: const TextStyle(fontSize: 26)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    '${formatoBs(p.precioBs)} · stock ${p.stock}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Quitar una ${p.nombre}',
              onPressed: puedeQuitar ? alQuitar : null,
              icon: const Icon(Icons.remove_rounded),
            ),
            SizedBox(
              width: 34,
              child: Text(
                '$cantidad',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Agregar una ${p.nombre}',
              onPressed: puedeAgregar ? alAgregar : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
      ),
    );
  }
}
