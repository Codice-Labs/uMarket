import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../elementos_compartidos/estados_aplicacion/indicador_carga.dart';
import '../../../elementos_compartidos/estados_aplicacion/mensaje_fallo.dart';
import '../datos/repositorio_pro.dart';
import '../modelos/modelos_pro.dart';
import 'dialogos_pro.dart';
import 'marca_pro.dart';

Future<T?> _hoja<T>(BuildContext context, Widget contenido) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (hoja) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(hoja).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(hoja).height * .9,
          ),
          child: contenido,
        ),
      ),
    );

class _Encabezado extends StatelessWidget {
  const _Encabezado({required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: TextStyle(
            color: colores.texto,
            fontSize: 21,
            fontWeight: FontWeight.w900,
            letterSpacing: -.4,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          texto,
          style: TextStyle(
            color: colores.textoSuave,
            fontSize: 13,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

class _Paso extends StatelessWidget {
  const _Paso({
    required this.valor,
    required this.alCambiar,
    this.maximo = 999,
  });

  /// De uno para arriba: cero tandas o cero unidades no se anotan.
  final int valor;
  final ValueChanged<int>? alCambiar;
  final int maximo;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filledTonal(
        onPressed: alCambiar == null || valor <= 1
            ? null
            : () => alCambiar!(valor - 1),
        icon: const Icon(Icons.remove_rounded),
      ),
      SizedBox(
        width: 54,
        child: Text(
          '$valor',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ColoresPro.of(context).texto,
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
      IconButton.filledTonal(
        onPressed: alCambiar == null || valor >= maximo
            ? null
            : () => alCambiar!(valor + 1),
        icon: const Icon(Icons.add_rounded),
      ),
    ],
  );
}

class _BotonPrincipal extends StatelessWidget {
  const _BotonPrincipal({required this.texto, required this.alPresionar});

  final String texto;
  final VoidCallback? alPresionar;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 54,
    child: FilledButton(
      onPressed: alPresionar,
      style: FilledButton.styleFrom(
        backgroundColor: ColoresPro.oro,
        foregroundColor: const Color(0xFF3A2500),
        disabledBackgroundColor: ColoresPro.of(context).tarjetaAlta,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
      ),
      child: Text(texto),
    ),
  );
}

// ---------------------------------------------------------------------------
// La receta de un producto
// ---------------------------------------------------------------------------

/// Devuelve `true` si se guardó (o se quitó) la receta.
Future<bool> mostrarEditorRecetaPro(
  BuildContext context,
  FuenteDatosPro fuente,
  String localId,
  ProductoPro producto,
) async =>
    await _hoja<bool>(
      context,
      _EditorReceta(fuente: fuente, localId: localId, producto: producto),
    ) ??
    false;

class _FilaReceta {
  _FilaReceta({required this.insumoId, required double cantidad})
    : cantidad = TextEditingController(
        text: cantidad <= 0 ? '' : formatearCantidad(cantidad),
      );

  String? insumoId;
  final TextEditingController cantidad;
}

class _EditorReceta extends StatefulWidget {
  const _EditorReceta({
    required this.fuente,
    required this.localId,
    required this.producto,
  });

  final FuenteDatosPro fuente;
  final String localId;
  final ProductoPro producto;

  @override
  State<_EditorReceta> createState() => _EditorRecetaState();
}

class _EditorRecetaState extends State<_EditorReceta> {
  late final _rinde = TextEditingController(
    text: widget.producto.rinde?.toString() ?? '',
  );
  late final List<_FilaReceta> _filas = [
    for (final item in widget.producto.receta)
      _FilaReceta(insumoId: item.insumoId, cantidad: item.cantidad),
  ];
  List<InsumoPro>? _insumos;
  bool _cargando = true;
  bool _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargarInsumos();
  }

  @override
  void dispose() {
    _rinde.dispose();
    for (final fila in _filas) {
      fila.cantidad.dispose();
    }
    super.dispose();
  }

  Future<void> _cargarInsumos() async {
    setState(() => _cargando = true);
    try {
      final insumos = await widget.fuente.insumos(widget.localId);
      if (!mounted) return;
      setState(() {
        _insumos = insumos;
        _cargando = false;
        if (_filas.isEmpty && insumos.isNotEmpty) _agregarFila();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = 'No se pudieron cargar tus insumos.';
        });
      }
    }
  }

  void _agregarFila() {
    final usados = _filas.map((fila) => fila.insumoId).toSet();
    final libre = _insumos?.where((insumo) => !usados.contains(insumo.id));
    _filas.add(
      _FilaReceta(
        insumoId: libre == null || libre.isEmpty ? null : libre.first.id,
        cantidad: 0,
      ),
    );
  }

  Future<void> _nuevoInsumo() async {
    final id = await mostrarDialogoInsumoPro(
      context,
      widget.fuente,
      widget.localId,
    );
    if (id == null || !mounted) return;
    await _cargarInsumos();
    if (!mounted) return;
    setState(() {
      final vacia = _filas.where((fila) => fila.cantidad.text.trim().isEmpty);
      if (vacia.isNotEmpty) {
        vacia.first.insumoId = id;
      } else {
        _filas.add(_FilaReceta(insumoId: id, cantidad: 0));
      }
    });
  }

  InsumoPro? _insumo(String? id) =>
      _insumos?.where((insumo) => insumo.id == id).firstOrNull;

  double get _costoTanda => _filas.fold(0, (suma, fila) {
    final insumo = _insumo(fila.insumoId);
    final cantidad = leerNumeroPro(fila.cantidad.text) ?? 0;
    return suma + (insumo == null ? 0 : insumo.costoPorUnidad * cantidad);
  });

  Future<void> _guardar({bool quitar = false}) async {
    final rinde = int.tryParse(_rinde.text.trim());
    final items = <({String insumoId, double cantidad})>[];
    if (!quitar) {
      for (final fila in _filas) {
        final cantidad = leerNumeroPro(fila.cantidad.text);
        if (fila.insumoId == null && (cantidad ?? 0) <= 0) continue;
        if (fila.insumoId == null || cantidad == null || cantidad <= 0) {
          setState(() => _error = 'Cada insumo necesita su cantidad.');
          return;
        }
        items.add((insumoId: fila.insumoId!, cantidad: cantidad));
      }
      if (items.isEmpty) {
        setState(() => _error = 'Agrega al menos un insumo.');
        return;
      }
      if (rinde == null || rinde < 1) {
        setState(() => _error = 'Escribe cuántas unidades salen de una tanda.');
        return;
      }
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.fuente.guardarReceta(
        widget.producto.id,
        rinde: quitar ? null : rinde,
        items: items,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (fallo) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = mensajeDeFallo(
            fallo,
            porDefecto: 'No se pudo guardar la receta.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final producto = widget.producto;
    final insumos = _insumos ?? const <InsumoPro>[];
    final rinde = int.tryParse(_rinde.text.trim());
    final costoUnidad = rinde == null || rinde < 1 ? null : _costoTanda / rinde;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Encabezado(
            titulo: 'Receta de ${producto.nombre}',
            texto:
                'Lo que lleva una tanda y cuántas unidades salen. Con eso '
                'calculo cuánto te cuesta cada una y, al preparar, descuento '
                'tus insumos.',
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Text(
                'Una tanda rinde',
                style: TextStyle(
                  color: colores.texto,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 92,
                child: TextField(
                  controller: _rinde,
                  enabled: !_guardando,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  textAlign: TextAlign.center,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: '40',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text('unidades', style: TextStyle(color: colores.textoSuave)),
            ],
          ),
          const SizedBox(height: 18),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: IndicadorCarga(tamanio: 70)),
            )
          else if (insumos.isEmpty)
            VacioPro(
              icono: Icons.kitchen_rounded,
              titulo: 'Primero, tus insumos',
              texto:
                  'Anota lo que usas (queso, harina, huevos…) y cuánto te '
                  'cuesta. Después armas la receta con ellos.',
              accion: FilledButton.icon(
                onPressed: _nuevoInsumo,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Nuevo insumo'),
              ),
            )
          else ...[
            for (var i = 0; i < _filas.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: DropdownButtonFormField<String>(
                        initialValue: _filas[i].insumoId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        hint: const Text('Insumo'),
                        items: [
                          for (final insumo in insumos)
                            DropdownMenuItem(
                              value: insumo.id,
                              child: Text(
                                insumo.nombre,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _guardando
                            ? null
                            : (id) => setState(() => _filas[i].insumoId = id),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _filas[i].cantidad,
                        enabled: !_guardando,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: '1',
                          suffixText: _insumo(_filas[i].insumoId)?.unidad,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Quitar',
                      onPressed: _guardando
                          ? null
                          : () => setState(() {
                              _filas.removeAt(i).cantidad.dispose();
                            }),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                if (_filas.length < insumos.length)
                  TextButton.icon(
                    onPressed: _guardando ? null : () => setState(_agregarFila),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Otro insumo'),
                  ),
                TextButton.icon(
                  onPressed: _guardando ? null : _nuevoInsumo,
                  icon: const Icon(Icons.kitchen_outlined),
                  label: const Text('Nuevo insumo'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TarjetaPro(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Una tanda cuesta ${bs(_costoTanda)}',
                    style: TextStyle(
                      color: colores.texto,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  if (costoUnidad != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Cada unidad te sale ${bs(costoUnidad)}. La vendes a '
                      '${bs(producto.precio)}: ganas '
                      '${bs(producto.precio - costoUnidad)}'
                      '${producto.precio > 0 ? ' (${porcentaje((producto.precio - costoUnidad) / producto.precio)})' : ''}.',
                      style: TextStyle(
                        color: producto.precio >= costoUnidad
                            ? colores.textoSuave
                            : ColoresPro.baja,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(color: ColoresPro.baja, fontSize: 13),
            ),
          ],
          const SizedBox(height: 18),
          _BotonPrincipal(
            texto: _guardando ? 'Guardando…' : 'Guardar receta',
            alPresionar: _guardando || _cargando || insumos.isEmpty
                ? null
                : _guardar,
          ),
          if (producto.receta.isNotEmpty) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: _guardando ? null : () => _guardar(quitar: true),
              child: const Text('Quitar la receta'),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "Preparé una tanda"
// ---------------------------------------------------------------------------

/// Devuelve lo que sumó, o nulo si se canceló.
Future<ResultadoTandaPro?> mostrarHojaTandaPro(
  BuildContext context,
  FuenteDatosPro fuente,
  ProductoPro producto, {
  int tandas = 1,
}) => _hoja<ResultadoTandaPro>(
  context,
  _HojaTanda(fuente: fuente, producto: producto, tandasIniciales: tandas),
);

class _HojaTanda extends StatefulWidget {
  const _HojaTanda({
    required this.fuente,
    required this.producto,
    required this.tandasIniciales,
  });

  final FuenteDatosPro fuente;
  final ProductoPro producto;
  final int tandasIniciales;

  @override
  State<_HojaTanda> createState() => _HojaTandaState();
}

class _HojaTandaState extends State<_HojaTanda> {
  late int _tandas = widget.tandasIniciales.clamp(1, 99);
  bool _guardando = false;
  String? _error;

  Future<void> _guardar() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final resultado = await widget.fuente.registrarTanda(
        widget.producto.id,
        _tandas,
      );
      if (mounted) Navigator.of(context).pop(resultado);
    } catch (fallo) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = mensajeDeFallo(
            fallo,
            porDefecto: 'No se pudo anotar. Intenta de nuevo.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    final producto = widget.producto;
    final rinde = producto.rinde ?? 0;
    final faltan = producto.receta
        .where((item) => item.cantidad * _tandas > item.disponible + 1e-9)
        .toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Encabezado(
            titulo: 'Preparé ${producto.nombre.toLowerCase()}',
            texto:
                'Suma las unidades a tu stock y descuenta lo que usaste de '
                'tus insumos.',
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  _tandas == 1 ? '1 tanda' : '$_tandas tandas',
                  style: TextStyle(
                    color: colores.texto,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              _Paso(
                valor: _tandas,
                maximo: 99,
                alCambiar: _guardando
                    ? null
                    : (valor) => setState(() => _tandas = valor),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TarjetaPro(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '+${rinde * _tandas} ${producto.nombre.toLowerCase()}',
                  style: TextStyle(
                    color: colores.texto,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  'Stock: ${producto.stock} → ${producto.stock + rinde * _tandas}'
                  '  ·  cuesta ${bs(producto.costoTanda * _tandas)}',
                  style: TextStyle(color: colores.textoSuave, fontSize: 12.5),
                ),
                const SizedBox(height: 12),
                for (final item in producto.receta)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Icon(
                          faltan.contains(item)
                              ? Icons.error_outline_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 18,
                          color: faltan.contains(item)
                              ? ColoresPro.baja
                              : ColoresPro.sube,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${item.nombre}: usa '
                            '${conUnidad(item.cantidad * _tandas, item.unidad)}',
                            style: TextStyle(color: colores.texto),
                          ),
                        ),
                        Text(
                          'tienes ${formatearCantidad(item.disponible)}',
                          style: TextStyle(
                            color: faltan.contains(item)
                                ? ColoresPro.baja
                                : colores.textoSuave,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (faltan.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'No alcanza: te falta ${faltan.map((item) => item.nombre.toLowerCase()).join(', ')}. '
              'Anota la compra en Insumos o prepara menos tandas.',
              style: const TextStyle(color: ColoresPro.baja, fontSize: 13),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(color: ColoresPro.baja, fontSize: 13),
            ),
          ],
          const SizedBox(height: 18),
          _BotonPrincipal(
            texto: _guardando ? 'Anotando…' : 'Anotar tanda',
            alPresionar: _guardando || faltan.isNotEmpty ? null : _guardar,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// "Vendí en mano"
// ---------------------------------------------------------------------------

/// Devuelve lo anotado ("3 × Cuñapé · Bs 9.00"), o nulo si se canceló.
Future<String?> mostrarHojaVentaEnManoPro(
  BuildContext context,
  FuenteDatosPro fuente,
  String localId,
) => _hoja<String>(context, _HojaVentaEnMano(fuente: fuente, localId: localId));

class _HojaVentaEnMano extends StatefulWidget {
  const _HojaVentaEnMano({required this.fuente, required this.localId});

  final FuenteDatosPro fuente;
  final String localId;

  @override
  State<_HojaVentaEnMano> createState() => _HojaVentaEnManoState();
}

class _HojaVentaEnManoState extends State<_HojaVentaEnMano> {
  late final Future<List<ProductoPro>> _productos = widget.fuente
      .productos(widget.localId)
      .then((todos) => todos.where((producto) => producto.stock > 0).toList());
  ProductoPro? _elegido;
  VariantePro? _variante;
  int _cantidad = 1;
  bool _guardando = false;
  String? _error;

  double get _precio => _variante?.precio ?? _elegido?.precio ?? 0;

  void _elegir(ProductoPro producto) => setState(() {
    _elegido = producto;
    _variante = producto.variantes.firstOrNull;
    _cantidad = 1;
    _error = null;
  });

  Future<void> _guardar() async {
    final producto = _elegido;
    if (producto == null) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.fuente.registrarVentaEnMano(
        producto.id,
        _cantidad,
        variante: _variante?.nombre,
      );
      if (mounted) {
        Navigator.of(context).pop(
          '$_cantidad × ${producto.nombre}'
          '${_variante == null ? '' : ' (${_variante!.nombre})'} · '
          '${bs(_precio * _cantidad)}',
        );
      }
    } catch (fallo) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = mensajeDeFallo(
            fallo,
            porDefecto: 'No se pudo anotar la venta. Intenta de nuevo.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return FutureBuilder<List<ProductoPro>>(
      future: _productos,
      builder: (context, estado) {
        final productos = estado.data;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Encabezado(
                titulo: 'Vendí en mano',
                texto:
                    'Lo que vendiste en persona, en la feria o en el pasillo: '
                    'descuenta tu stock y cuenta en tus ganancias.',
              ),
              const SizedBox(height: 18),
              if (estado.connectionState != ConnectionState.done)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: IndicadorCarga(tamanio: 70)),
                )
              else if (estado.hasError)
                const Text('No se pudieron cargar tus productos.')
              else if (productos!.isEmpty)
                const VacioPro(
                  icono: Icons.inventory_2_outlined,
                  titulo: 'Sin stock para vender',
                  texto:
                      'Ningún producto tiene unidades. Repón el stock en Mi '
                      'local o anota una tanda en Inventario.',
                )
              else ...[
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.65,
                  children: [
                    for (final producto in productos)
                      _TarjetaProductoVenta(
                        producto: producto,
                        elegido: producto.id == _elegido?.id,
                        alTocar: _guardando ? null : () => _elegir(producto),
                      ),
                  ],
                ),
                if (_elegido case final producto?) ...[
                  if (producto.variantes.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final variante in producto.variantes)
                          ChoiceChip(
                            label: Text(
                              variante.precio == producto.precio
                                  ? variante.nombre
                                  : '${variante.nombre} · ${bs(variante.precio)}',
                            ),
                            selected: variante.nombre == _variante?.nombre,
                            showCheckmark: false,
                            onSelected: _guardando
                                ? null
                                : (_) => setState(() => _variante = variante),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bs(_precio * _cantidad),
                              style: TextStyle(
                                color: colores.texto,
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              'Quedan ${producto.stock - _cantidad}',
                              style: TextStyle(
                                color: colores.textoSuave,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _Paso(
                        valor: _cantidad,
                        maximo: producto.stock,
                        alCambiar: _guardando
                            ? null
                            : (valor) => setState(() => _cantidad = valor),
                      ),
                    ],
                  ),
                ],
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(color: ColoresPro.baja, fontSize: 13),
                ),
              ],
              const SizedBox(height: 18),
              _BotonPrincipal(
                texto: _guardando ? 'Anotando…' : 'Anotar venta',
                alPresionar: _guardando || _elegido == null ? null : _guardar,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TarjetaProductoVenta extends StatelessWidget {
  const _TarjetaProductoVenta({
    required this.producto,
    required this.elegido,
    required this.alTocar,
  });

  final ProductoPro producto;
  final bool elegido;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: elegido
            ? ColoresPro.oro.withValues(alpha: .16)
            : colores.tarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: elegido ? ColoresPro.oro : colores.borde,
          width: elegido ? 2 : 1,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(
              children: [
                Text(producto.emoji, style: const TextStyle(fontSize: 24)),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        producto.nombre,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colores.texto,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          height: 1.15,
                        ),
                      ),
                      Text(
                        '${bs(producto.precio)} · quedan ${producto.stock}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colores.textoSuave,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
