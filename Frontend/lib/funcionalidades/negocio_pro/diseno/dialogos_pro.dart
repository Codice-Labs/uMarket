import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../elementos_compartidos/estados_aplicacion/mensaje_fallo.dart';
import '../datos/repositorio_pro.dart';
import '../modelos/modelos_pro.dart';
import 'marca_pro.dart';

/// Lee un número escrito con coma o con punto ("1,5" o "1.5").
double? leerNumeroPro(String texto) {
  final limpio = texto.trim().replaceAll(',', '.');
  if (limpio.isEmpty) return null;
  return double.tryParse(limpio);
}

final _soloDecimales = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'));

class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto, this.color});

  final String texto;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: TextStyle(
      color: color ?? ColoresPro.of(context).textoSuave,
      fontSize: 12.5,
      height: 1.35,
    ),
  );
}

// ---------------------------------------------------------------------------
// Costo y aviso de stock de un producto
// ---------------------------------------------------------------------------

Future<bool> mostrarDialogoCostoPro(
  BuildContext context,
  FuenteDatosPro fuente,
  ProductoPro producto,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoCosto(fuente: fuente, producto: producto),
    ) ??
    false;

class _DialogoCosto extends StatefulWidget {
  const _DialogoCosto({required this.fuente, required this.producto});

  final FuenteDatosPro fuente;
  final ProductoPro producto;

  @override
  State<_DialogoCosto> createState() => _DialogoCostoState();
}

class _DialogoCostoState extends State<_DialogoCosto> {
  late final _costo = TextEditingController(
    text: widget.producto.costoManual == null
        ? ''
        : formatearCantidad(widget.producto.costoManual!),
  );
  late final _minimo = TextEditingController(
    text: widget.producto.minimo?.toString() ?? '',
  );
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _costo.dispose();
    _minimo.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final costo = leerNumeroPro(_costo.text);
    final minimo = int.tryParse(_minimo.text.trim());
    if (_costo.text.trim().isNotEmpty && (costo == null || costo < 0)) {
      setState(
        () => _error = 'Escribe el costo como un número, por ejemplo 1.50.',
      );
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.fuente.guardarProducto(
        widget.producto.id,
        costo: costo,
        minimo: _minimo.text.trim().isEmpty ? null : minimo,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (fallo) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = mensajeDeFallo(
            fallo,
            porDefecto: 'No se pudo guardar. Intenta de nuevo.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final producto = widget.producto;
    final costo = producto.tieneReceta
        ? producto.costo
        : leerNumeroPro(_costo.text);
    final gana = costo == null ? null : producto.precio - costo;

    return AlertDialog(
      title: Text('${producto.emoji} ${producto.nombre}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (producto.tieneReceta)
              _Aviso(
                texto:
                    'Te cuesta ${bs(producto.costo ?? 0)} por unidad, según su '
                    'receta (una tanda de ${producto.rinde} cuesta '
                    '${bs(producto.costoTanda)}). Cambia la receta para '
                    'cambiarlo.',
              )
            else
              TextField(
                controller: _costo,
                enabled: !_guardando,
                autofocus: producto.costoManual == null,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [_soloDecimales],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Te cuesta hacer uno',
                  prefixText: 'Bs ',
                  hintText: '1.50',
                ),
              ),
            if (gana != null) ...[
              const SizedBox(height: 10),
              _Aviso(
                texto: gana >= 0
                    ? 'Lo vendes a ${bs(producto.precio)}: ganas ${bs(gana)} '
                          'por unidad'
                          '${producto.precio > 0 ? ' (${porcentaje(gana / producto.precio)})' : ''}.'
                    : 'Ojo: te cuesta más de lo que cobras '
                          '(${bs(producto.precio)}).',
                color: gana >= 0 ? null : ColoresPro.of(context).baja,
              ),
            ],
            const SizedBox(height: 18),
            TextField(
              controller: _minimo,
              enabled: !_guardando,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Avisarme cuando queden',
                suffixText: 'unidades',
                hintText: '5',
              ),
            ),
            const SizedBox(height: 8),
            const _Aviso(
              texto:
                  'Te llega una notificación cuando el stock baja a esa '
                  'cantidad. Déjalo vacío si no quieres aviso.',
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              _Aviso(texto: _error!, color: ColoresPro.of(context).baja),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _guardando ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: Text(_guardando ? 'Guardando…' : 'Guardar'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Crear o editar un insumo
// ---------------------------------------------------------------------------

/// Devuelve el id del insumo guardado, o nulo si se canceló.
Future<String?> mostrarDialogoInsumoPro(
  BuildContext context,
  FuenteDatosPro fuente,
  String localId, {
  InsumoPro? insumo,
}) => showDialog<String>(
  context: context,
  builder: (_) =>
      _DialogoInsumo(fuente: fuente, localId: localId, insumo: insumo),
);

class _DialogoInsumo extends StatefulWidget {
  const _DialogoInsumo({
    required this.fuente,
    required this.localId,
    required this.insumo,
  });

  final FuenteDatosPro fuente;
  final String localId;
  final InsumoPro? insumo;

  @override
  State<_DialogoInsumo> createState() => _DialogoInsumoState();
}

class _DialogoInsumoState extends State<_DialogoInsumo> {
  late final _nombre = TextEditingController(text: widget.insumo?.nombre);
  late final _cantidad = TextEditingController(
    text: widget.insumo == null
        ? ''
        : formatearCantidad(widget.insumo!.cantidad),
  );
  late final _costo = TextEditingController(
    text: widget.insumo == null
        ? ''
        : formatearCantidad(widget.insumo!.costoPorUnidad),
  );
  late final _minimo = TextEditingController(
    text: widget.insumo?.minimo == null
        ? ''
        : formatearCantidad(widget.insumo!.minimo!),
  );
  late String _unidad = widget.insumo?.unidad ?? 'kg';
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _nombre.dispose();
    _cantidad.dispose();
    _costo.dispose();
    _minimo.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final nombre = _nombre.text.trim();
    final cantidad = leerNumeroPro(_cantidad.text) ?? 0;
    final costo = leerNumeroPro(_costo.text) ?? 0;
    final minimo = leerNumeroPro(_minimo.text);
    if (nombre.isEmpty) {
      setState(() => _error = 'Ponle un nombre: queso, harina, huevos…');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final id = await widget.fuente.guardarInsumo(
        widget.localId,
        id: widget.insumo?.id,
        nombre: nombre,
        unidad: _unidad,
        cantidad: cantidad,
        costoPorUnidad: costo,
        minimo: minimo,
      );
      if (mounted) Navigator.of(context).pop(id);
    } catch (fallo) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = mensajeDeFallo(
            fallo,
            porDefecto: 'No se pudo guardar. Intenta de nuevo.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return AlertDialog(
      title: Text(widget.insumo == null ? 'Nuevo insumo' : 'Editar insumo'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nombre,
              enabled: !_guardando,
              autofocus: widget.insumo == null,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nombre',
                hintText: 'Queso',
                counterText: '',
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Lo mides en',
              style: TextStyle(color: colores.textoSuave, fontSize: 12.5),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final unidad in unidadesInsumo)
                  ChoiceChip(
                    label: Text(unidad),
                    selected: unidad == _unidad,
                    showCheckmark: false,
                    onSelected: _guardando
                        ? null
                        : (_) => setState(() => _unidad = unidad),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _cantidad,
              enabled: !_guardando,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_soloDecimales],
              decoration: InputDecoration(
                labelText: 'Tienes ahora',
                suffixText: _unidad,
                hintText: '2',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _costo,
              enabled: !_guardando,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_soloDecimales],
              decoration: InputDecoration(
                labelText: 'Te cuesta cada $_unidad',
                prefixText: 'Bs ',
                hintText: '60',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _minimo,
              enabled: !_guardando,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_soloDecimales],
              decoration: InputDecoration(
                labelText: 'Avisarme cuando queden (opcional)',
                suffixText: _unidad,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              _Aviso(texto: _error!, color: ColoresPro.of(context).baja),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _guardando ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: Text(_guardando ? 'Guardando…' : 'Guardar'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// "Compré": suma lo comprado y promedia el costo
// ---------------------------------------------------------------------------

Future<bool> mostrarDialogoCompraPro(
  BuildContext context,
  FuenteDatosPro fuente,
  InsumoPro insumo,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoCompra(fuente: fuente, insumo: insumo),
    ) ??
    false;

class _DialogoCompra extends StatefulWidget {
  const _DialogoCompra({required this.fuente, required this.insumo});

  final FuenteDatosPro fuente;
  final InsumoPro insumo;

  @override
  State<_DialogoCompra> createState() => _DialogoCompraState();
}

class _DialogoCompraState extends State<_DialogoCompra> {
  final _cantidad = TextEditingController();
  final _pagado = TextEditingController();
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _cantidad.dispose();
    _pagado.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final cantidad = leerNumeroPro(_cantidad.text);
    final pagado = leerNumeroPro(_pagado.text);
    if (cantidad == null || cantidad <= 0 || pagado == null || pagado < 0) {
      setState(() => _error = 'Escribe cuánto compraste y cuánto pagaste.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.fuente.comprarInsumo(widget.insumo.id, cantidad, pagado);
      if (mounted) Navigator.of(context).pop(true);
    } catch (fallo) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = mensajeDeFallo(
            fallo,
            porDefecto: 'No se pudo guardar. Intenta de nuevo.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final insumo = widget.insumo;
    final cantidad = leerNumeroPro(_cantidad.text);
    final pagado = leerNumeroPro(_pagado.text);
    final nuevoCosto = cantidad == null || cantidad <= 0 || pagado == null
        ? null
        : (insumo.cantidad * insumo.costoPorUnidad + pagado) /
              (insumo.cantidad + cantidad);

    return AlertDialog(
      title: Text('Compré ${insumo.nombre.toLowerCase()}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Aviso(texto: 'Tienes ${insumo.cantidadConUnidad}.'),
            const SizedBox(height: 14),
            TextField(
              controller: _cantidad,
              enabled: !_guardando,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_soloDecimales],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Compraste',
                suffixText: insumo.unidad,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pagado,
              enabled: !_guardando,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [_soloDecimales],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Pagaste en total',
                prefixText: 'Bs ',
              ),
            ),
            if (nuevoCosto != null) ...[
              const SizedBox(height: 10),
              _Aviso(
                texto:
                    'Vas a tener ${conUnidad(insumo.cantidad + cantidad!, insumo.unidad)}, '
                    'a ${bs(nuevoCosto)} cada ${insumo.unidad} '
                    '(el promedio entre lo que tenías y lo que compraste).',
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              _Aviso(texto: _error!, color: ColoresPro.of(context).baja),
            ],
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _guardando ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: Text(_guardando ? 'Guardando…' : 'Sumar'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Borrar un insumo
// ---------------------------------------------------------------------------

Future<bool> confirmarBorrarInsumoPro(
  BuildContext context,
  FuenteDatosPro fuente,
  InsumoPro insumo,
) async {
  final confirmado = await showDialog<bool>(
    context: context,
    builder: (contexto) => AlertDialog(
      title: Text('¿Borrar ${insumo.nombre.toLowerCase()}?'),
      content: Text(
        insumo.usadoEn.isEmpty
            ? 'Se borra de tu lista de insumos.'
            : 'También sale de la receta de ${insumo.usadoEn.join(', ')}: '
                  'su costo va a cambiar.',
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(contexto).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(contexto).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: ColoresPro.of(context).baja,
          ),
          child: const Text('Borrar'),
        ),
      ],
    ),
  );
  if (confirmado != true) return false;
  await fuente.borrarInsumo(insumo.id);
  return true;
}
