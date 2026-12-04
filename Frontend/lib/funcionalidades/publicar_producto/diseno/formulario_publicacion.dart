import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../inicio_marketplace/modelos/categoria_marketplace.dart';
import '../../inicio_marketplace/datos/repositorio_inicio_marketplace.dart';
import '../../../elementos_compartidos/campos_aplicacion/editor_variantes.dart';
import '../../../elementos_compartidos/imagenes/selector_galeria.dart';
import '../../locales_universitarios/pantalla/pantalla_detalle_producto.dart';
import '../../inicio_marketplace/modelos/variante_producto.dart';
import '../../mi_local/logica/controlador_mi_local.dart';
import '../datos/borrador_publicacion.dart';
import '../logica/controlador_publicacion.dart';
import '../logica/vigencia_publicacion.dart';
import 'boton_confirmar_publicacion.dart';
import 'selector_vigencia_publicacion.dart';
import 'campo_descripcion_publicacion.dart';
import '../../../elementos_compartidos/estados_aplicacion/mensaje_fallo.dart';

/// Publica un producto. No exige local: si el estudiante no tiene, el
/// controlador crea su espacio personal por detrás.
class FormularioPublicacion extends StatefulWidget {
  const FormularioPublicacion({
    required this.controlador,
    required this.miLocal,
    required this.imagenesIniciales,
    required this.loteImagenes,
    super.key,
  });

  final ControladorPublicacion controlador;
  final ControladorMiLocal miLocal;
  final List<String> imagenesIniciales;
  final int loteImagenes;

  @override
  State<FormularioPublicacion> createState() => _FormularioPublicacionState();
}

class _FormularioPublicacionState extends State<FormularioPublicacion> {
  final llave = GlobalKey<FormState>();
  final nombre = TextEditingController();
  final descripcion = TextEditingController();
  final precio = TextEditingController();
  final stock = TextEditingController();

  late List<String> _galeria;
  List<VarianteEditable> _variantes = const [];
  List<CategoriaMarketplace> _categorias = const [];
  String? _categoriaId;
  VigenciaPublicacion _vigencia = VigenciaPublicacion.inicial;
  bool _publicando = false;
  bool _revisandoBorrador = true;
  bool _limpiandoFormulario = false;
  bool _cargandoCategorias = true;
  bool _errorCategorias = false;
  // Un hot reload puede conservar un State anterior sin los campos nuevos.
  bool? _agregarCantidadValor;
  bool get _agregarCantidad => _agregarCantidadValor ?? false;
  set _agregarCantidad(bool valor) => _agregarCantidadValor = valor;
  bool? _agregarVigenciaValor;
  bool get _agregarVigencia => _agregarVigenciaValor ?? false;
  set _agregarVigencia(bool valor) => _agregarVigenciaValor = valor;
  bool? _agregarFotosValor;
  bool get _agregarFotos => _agregarFotosValor ?? false;
  set _agregarFotos(bool valor) => _agregarFotosValor = valor;
  bool? _agregarVariantesValor;
  bool get _agregarVariantes => _agregarVariantesValor ?? false;
  set _agregarVariantes(bool valor) => _agregarVariantesValor = valor;
  bool? _mostrarDescripcionValor;
  bool get _mostrarDescripcion => _mostrarDescripcionValor ?? false;
  set _mostrarDescripcion(bool valor) => _mostrarDescripcionValor = valor;
  bool? _mostrarCategoriaValor;
  bool get _mostrarCategoria => _mostrarCategoriaValor ?? false;
  set _mostrarCategoria(bool valor) => _mostrarCategoriaValor = valor;
  bool? _mostrarVigenciaValor;
  bool get _mostrarVigencia => _mostrarVigenciaValor ?? false;
  set _mostrarVigencia(bool valor) => _mostrarVigenciaValor = valor;
  bool? _mostrarFotosValor;
  bool get _mostrarFotos => _mostrarFotosValor ?? false;
  set _mostrarFotos(bool valor) => _mostrarFotosValor = valor;
  bool? _mostrarVariantesValor;
  bool get _mostrarVariantes => _mostrarVariantesValor ?? false;
  set _mostrarVariantes(bool valor) => _mostrarVariantesValor = valor;

  @override
  void initState() {
    super.initState();
    _galeria = [...widget.imagenesIniciales];
    _agregarFotos = _galeria.isNotEmpty;
    // El formulario simplificado publica productos; ya no pide elegir entre
    // producto y servicio como un paso separado.
    widget.controlador.seleccionarTipo('Producto');
    _cargarCategorias();
    _ofrecerBorrador();
    // Cada cambio se guarda: si el usuario sale a sacar una foto o se le
    // cierra la pestana, al volver encuentra lo que habia escrito.
    for (final campo in [nombre, descripcion, precio, stock]) {
      campo.addListener(_alCambiarCampo);
    }
  }

  @override
  void didUpdateWidget(covariant FormularioPublicacion anterior) {
    super.didUpdateWidget(anterior);
    if (widget.loteImagenes == anterior.loteImagenes ||
        widget.imagenesIniciales.isEmpty) {
      return;
    }

    // Cada lote de la cámara inicia la parte visual de una publicación nueva.
    // Reemplazar, en vez de mezclar, evita que reaparezcan fotos de un borrador
    // anterior junto a las que la persona acaba de tomar.
    _galeria = [...widget.imagenesIniciales];
    _agregarFotos = true;
    _revisandoBorrador = false;
    AlmacenBorrador.borrar().then((_) {
      if (mounted) _guardarBorrador();
    });
  }

  @override
  void dispose() {
    for (final campo in [nombre, descripcion, precio, stock]) {
      campo.removeListener(_alCambiarCampo);
      campo.dispose();
    }
    super.dispose();
  }

  void _alCambiarCampo() {
    if (_limpiandoFormulario) return;
    _guardarBorrador();
    if (mounted) setState(() {});
  }

  Future<void> _ofrecerBorrador() async {
    if (_galeria.isNotEmpty) {
      await AlmacenBorrador.borrar();
      if (!mounted) return;
      setState(() => _revisandoBorrador = false);
      _guardarBorrador();
      return;
    }

    final borrador = await AlmacenBorrador.cargar();
    if (!mounted) return;

    if (borrador == null) {
      setState(() => _revisandoBorrador = false);
      return;
    }

    // Al abrir el formulario en una hoja, espera a que termine la animación
    // de entrada antes de presentar un segundo diálogo encima.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    final retomar = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Publicación sin terminar'),
        content: Text(
          'Dejaste "${borrador.resumen}" a medias. ¿Quieres continuarla?',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Descartar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: context.colorPrincipal,
            ),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );

    if (!mounted) return;

    if (retomar == true) {
      nombre.text = borrador.nombre;
      descripcion.text = borrador.descripcion;
      precio.text = borrador.precio;
      stock.text = borrador.stock;
      widget.controlador.seleccionarEmoji(borrador.emoji);
      setState(() {
        _galeria = borrador.galeria;
        _variantes = borrador.variantes;
        _categoriaId = borrador.categoriaId;
        _vigencia = vigenciaDesdeTexto(borrador.vigencia);
        _agregarCantidad = stock.text.isNotEmpty;
        _agregarVigencia = _vigencia != VigenciaPublicacion.inicial;
        _agregarFotos = _galeria.isNotEmpty;
        _agregarVariantes = _variantes.isNotEmpty;
      });
    } else {
      await AlmacenBorrador.borrar();
    }
    if (mounted) setState(() => _revisandoBorrador = false);
  }

  void _guardarBorrador() {
    if (_revisandoBorrador || _limpiandoFormulario) return;
    AlmacenBorrador.guardar(
      BorradorPublicacion(
        tipo: widget.controlador.tipo,
        nombre: nombre.text,
        descripcion: descripcion.text,
        precio: precio.text,
        stock: _agregarCantidad ? stock.text : '',
        emoji: widget.controlador.emoji,
        galeria: _agregarFotos ? _galeria : const [],
        variantes: _agregarVariantes ? _variantes : const [],
        categoriaId: _categoriaId,
        vigencia: vigenciaATexto(
          _agregarVigencia ? _vigencia : VigenciaPublicacion.inicial,
        ),
      ),
    );
  }

  /// Las mismas que filtran el inicio: si aqui hubiera otra lista, algo
  /// publicado podria caer en una categoria que la barra no ofrece.
  Future<void> _cargarCategorias() async {
    if (mounted) {
      setState(() {
        _cargandoCategorias = true;
        _errorCategorias = false;
      });
    }
    try {
      final lista = await const RepositorioInicioMarketplace()
          .obtenerCategorias();
      if (!mounted) return;
      setState(() {
        _categorias = lista;
        _cargandoCategorias = false;
        final ids = lista.map((categoria) => categoria.id);
        if (_categoriaId != null && !ids.contains(_categoriaId)) {
          _categoriaId = null;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _cargandoCategorias = false;
          _errorCategorias = true;
        });
      }
    }
  }

  Future<void> publicar() async {
    if (!(llave.currentState?.validate() ?? false)) return;
    if (nombre.text.trim().length < 3 ||
        descripcion.text.trim().isEmpty ||
        double.tryParse(precio.text.replaceAll(',', '.')) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Completa nombre, descripción y precio.')),
      );
      return;
    }
    if (_agregarCantidad &&
        stock.text.trim().isNotEmpty &&
        (int.tryParse(stock.text) == null || int.parse(stock.text) < 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ingresa una cantidad válida.')),
      );
      return;
    }
    if (_categoriaId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona una categoría.')),
      );
      return;
    }
    // Un borrador de ayer con "hasta hoy a las 20:00": se avisa aqui en vez
    // de dejar que el servidor lo rechace.
    final venceEn = _agregarVigencia ? _vigencia.venceEn(DateTime.now()) : null;
    if (venceEn != null && !venceEn.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Esa fecha ya pasó: elige hasta cuándo se ve.'),
        ),
      );
      return;
    }

    RetroalimentacionHaptica.accion();
    setState(() => _publicando = true);
    try {
      final creada = await widget.miLocal.agregarProducto(
        nombre: nombre.text,
        precio: double.parse(precio.text.replaceAll(',', '.')),
        // La cantidad es opcional. Una publicación nueva conserva una unidad
        // disponible cuando el usuario deja el campo vacío.
        cantidad: _agregarCantidad ? (int.tryParse(stock.text) ?? 1) : 1,
        emoji: widget.controlador.emoji,
        descripcion: descripcion.text,
        esServicio: false,
        galeria: _agregarFotos ? _galeria : const [],
        variantes: _agregarVariantes ? _variantes : const [],
        categoriaId: _categoriaId!,
        // Se calcula al publicar, no al elegir: "24 horas" cuenta desde
        // que sale, aunque el formulario haya quedado abierto un rato.
        venceEn: _agregarVigencia ? _vigencia.venceEn(DateTime.now()) : null,
      );

      if (!mounted) return;
      // Mientras se vacian los controladores no se autoguarda cada estado
      // intermedio; de lo contrario el ultimo campo vuelve a crear el
      // borrador que acabamos de borrar.
      _limpiandoFormulario = true;
      try {
        nombre.clear();
        descripcion.clear();
        precio.clear();
        stock.clear();
        widget.controlador.seleccionarTipo('Producto');
        widget.controlador.seleccionarEmoji('🛍️');
        setState(() {
          _galeria = const [];
          _variantes = const [];
          _categoriaId = null;
          _vigencia = VigenciaPublicacion.inicial;
          _agregarCantidad = false;
          _agregarVigencia = false;
          _agregarFotos = false;
          _agregarVariantes = false;
        });
        await AlmacenBorrador.borrar();
      } finally {
        _limpiandoFormulario = false;
      }

      if (!mounted) return;
      RetroalimentacionHaptica.exito();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            // Este formulario nunca publica en el negocio (eso solo pasa
            // desde "Mi Local", que llama a agregarProducto con
            // alLocal: true): el mensaje no puede nombrar el negocio aunque
            // el estudiante tenga uno.
            content: Text('Publicación creada.'),
            behavior: SnackBarBehavior.floating,
          ),
        );

      // Se abre lo que se acaba de publicar. Antes el formulario se vaciaba y
      // ya esta: quien publicaba no veia como le habia quedado, y para
      // comprobarlo tenia que ir a buscarse a si mismo en el catalogo. Ver el
      // resultado es parte de publicar.
      if (creada?.local != null) {
        // Antes de navegar: si no, el boton se queda en "publicando" todo el
        // rato que la publicacion este abierta encima.
        setState(() => _publicando = false);
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PantallaDetalleProducto(
              producto: creada!,
              local: creada.local!,
              // Se llega desde el propio formulario: el enlace al vendedor
              // lleva al perfil de quien acaba de publicar, o sea a uno mismo.
              vendedorNavegable: false,
            ),
          ),
        );
      }
    } catch (fallo) {
      if (!mounted) return;
      RetroalimentacionHaptica.advertencia();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              mensajeDeFallo(
                fallo,
                porDefecto: 'No se pudo publicar. Intenta de nuevo.',
              ),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } finally {
      if (mounted) setState(() => _publicando = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controlador,
    builder: (context, _) {
      final completo =
          nombre.text.trim().length >= 3 &&
          descripcion.text.trim().isNotEmpty &&
          double.tryParse(precio.text.replaceAll(',', '.')) != null &&
          _categoriaId != null;
      final oscuro = Theme.of(context).brightness == Brightness.dark;
      final color = oscuro
          ? ConfiguracionTema.textoOscuro
          : const Color(0xFF171717);
      final colorPista = oscuro
          ? ConfiguracionTema.textoSecundarioOscuro
          : ConfiguracionTema.grafito;
      return Form(
        key: llave,
        child: Theme(
          data: Theme.of(context).copyWith(
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: oscuro
                  ? ConfiguracionTema.superficieOscuraAlta
                  : Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
              hintStyle: TextStyle(color: colorPista),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 30),
                child: Center(
                  child: Column(
                    children: [
                      Text(
                        'Crear publicación',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: color,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Detalles',
                        style: TextStyle(
                          color: oscuro
                              ? ConfiguracionTema.textoSecundarioOscuro
                              : const Color(0xFF888888),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _GrupoPublicacion(
                children: [
                  _FilaPublicacion(
                    icono: Icons.sell_outlined,
                    titulo: '',
                    campoEnLinea: TextField(
                      controller: nombre,
                      textCapitalization: TextCapitalization.sentences,
                      style: TextStyle(color: color, fontSize: 17),
                      decoration: InputDecoration.collapsed(
                        hintText: 'Nombre de la publicación',
                        hintStyle: TextStyle(color: colorPista),
                      ),
                    ),
                  ),
                  const Divider(height: 1, indent: 24, endIndent: 24),
                  _FilaPublicacion(
                    icono: Icons.subject_rounded,
                    titulo: descripcion.text.trim().isEmpty
                        ? 'Agregar descripción'
                        : 'Descripción agregada',
                    abierta: _mostrarDescripcion,
                    alPresionar: () => setState(
                      () => _mostrarDescripcion = !_mostrarDescripcion,
                    ),
                    child: CampoDescripcionPublicacion(
                      controlador: descripcion,
                    ),
                  ),
                  const Divider(height: 1, indent: 24, endIndent: 24),
                  _FilaPublicacion(
                    icono: Icons.payments_outlined,
                    titulo: '',
                    campoEnLinea: TextField(
                      controller: precio,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: TextStyle(color: color, fontSize: 17),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      decoration: InputDecoration.collapsed(
                        hintText: 'Precio en Bs',
                        hintStyle: TextStyle(color: colorPista),
                      ),
                    ),
                  ),
                  const Divider(height: 1, indent: 24, endIndent: 24),
                  _FilaPublicacion(
                    icono: Icons.category_outlined,
                    titulo: _categoriaId == null
                        ? 'Elegir categoría'
                        : _categorias
                                  .where((c) => c.id == _categoriaId)
                                  .map((c) => c.nombreCirculo)
                                  .firstOrNull ??
                              'Categoría elegida',
                    abierta: _mostrarCategoria,
                    alPresionar: () =>
                        setState(() => _mostrarCategoria = !_mostrarCategoria),
                    child: _SelectorCategoriaObligatoria(
                      categorias: _categorias,
                      seleccionada: _categoriaId,
                      cargando: _cargandoCategorias,
                      conError: _errorCategorias,
                      alReintentar: _cargarCategorias,
                      alSeleccionar: (id) {
                        setState(() {
                          _categoriaId = id;
                          _mostrarCategoria = false;
                        });
                        _guardarBorrador();
                      },
                    ),
                  ),
                  if (_agregarCantidad) ...[
                    const Divider(height: 1, indent: 24, endIndent: 24),
                    _FilaPublicacion(
                      icono: Icons.inventory_2_outlined,
                      titulo: '',
                      campoEnLinea: TextField(
                        controller: stock,
                        keyboardType: TextInputType.number,
                        style: TextStyle(color: color, fontSize: 17),
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: InputDecoration.collapsed(
                          hintText: 'Cantidad disponible',
                          hintStyle: TextStyle(color: colorPista),
                        ),
                      ),
                    ),
                  ],
                  if (_agregarVigencia) ...[
                    const Divider(height: 1, indent: 24, endIndent: 24),
                    _FilaPublicacion(
                      icono: Icons.event_outlined,
                      titulo: 'Vigencia',
                      abierta: _mostrarVigencia,
                      alPresionar: () =>
                          setState(() => _mostrarVigencia = !_mostrarVigencia),
                      child: SelectorVigenciaPublicacion(
                        vigencia: _vigencia,
                        esPersonal: true,
                        alCambiar: (v) {
                          setState(() => _vigencia = v);
                          _guardarBorrador();
                        },
                      ),
                    ),
                  ],
                  if (_agregarFotos) ...[
                    const Divider(height: 1, indent: 24, endIndent: 24),
                    _FilaPublicacion(
                      icono: Icons.photo_library_outlined,
                      titulo: _galeria.isEmpty
                          ? 'Agregar fotos'
                          : 'Fotos: ${_galeria.length}',
                      abierta: _mostrarFotos,
                      alPresionar: () =>
                          setState(() => _mostrarFotos = !_mostrarFotos),
                      child: SelectorGaleria(
                        rutas: _galeria,
                        alCambiar: (rutas) {
                          setState(() => _galeria = rutas);
                          _guardarBorrador();
                        },
                      ),
                    ),
                  ],
                  if (_agregarVariantes) ...[
                    const Divider(height: 1, indent: 24, endIndent: 24),
                    _FilaPublicacion(
                      icono: Icons.tune_rounded,
                      titulo: 'Sabores o tamaños',
                      abierta: _mostrarVariantes,
                      alPresionar: () => setState(
                        () => _mostrarVariantes = !_mostrarVariantes,
                      ),
                      child: EditorVariantes(
                        precioProducto: double.tryParse(
                          precio.text.replaceAll(',', '.'),
                        ),
                        variantes: _variantes,
                        alCambiar: (v) {
                          setState(() => _variantes = v);
                          _guardarBorrador();
                        },
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 30),
              const Padding(
                padding: EdgeInsets.only(left: 8, bottom: 12),
                child: Text(
                  'Opciones',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  final ancho = (constraints.maxWidth * .44).clamp(
                    150.0,
                    220.0,
                  );
                  return SizedBox(
                    height: 154,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      children: [
                        const SizedBox(width: 12),
                        _TarjetaOpcion(
                          ancho: ancho,
                          titulo: 'Cantidad',
                          icono: Icons.inventory_2_outlined,
                          activa: _agregarCantidad,
                          alCambiar: (v) {
                            setState(() => _agregarCantidad = v);
                            _guardarBorrador();
                          },
                        ),
                        const SizedBox(width: 12),
                        _TarjetaOpcion(
                          ancho: ancho,
                          titulo: 'Fotos',
                          icono: Icons.photo_library_outlined,
                          activa: _agregarFotos,
                          alCambiar: (v) {
                            setState(() => _agregarFotos = v);
                            _guardarBorrador();
                          },
                        ),
                        const SizedBox(width: 12),
                        _TarjetaOpcion(
                          ancho: ancho,
                          titulo: 'Vigencia',
                          icono: Icons.event_outlined,
                          activa: _agregarVigencia,
                          alCambiar: (v) {
                            setState(() => _agregarVigencia = v);
                            _guardarBorrador();
                          },
                        ),
                        _TarjetaOpcion(
                          ancho: ancho,
                          titulo: 'Sabores o tamaños',
                          icono: Icons.tune_rounded,
                          activa: _agregarVariantes,
                          alCambiar: (v) {
                            setState(() => _agregarVariantes = v);
                            _guardarBorrador();
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 28),
              BotonConfirmarPublicacion(
                alPresionar: _publicando || !completo ? null : publicar,
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SelectorCategoriaObligatoria extends StatelessWidget {
  const _SelectorCategoriaObligatoria({
    required this.categorias,
    required this.seleccionada,
    required this.cargando,
    required this.conError,
    required this.alReintentar,
    required this.alSeleccionar,
  });

  final List<CategoriaMarketplace> categorias;
  final String? seleccionada;
  final bool cargando;
  final bool conError;
  final VoidCallback alReintentar;
  final ValueChanged<String> alSeleccionar;

  @override
  Widget build(BuildContext context) {
    if (cargando) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final hayOpciones = categorias.any(
      (categoria) => categoria.id != CategoriaMarketplace.todas.id,
    );
    if (conError || !hayOpciones) {
      return Row(
        children: [
          const Expanded(child: Text('No pudimos cargar las categorías.')),
          TextButton(onPressed: alReintentar, child: const Text('Reintentar')),
        ],
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final categoria in categorias.where(
          (c) => c.id != CategoriaMarketplace.todas.id,
        ))
          ChoiceChip(
            label: Text(categoria.nombre),
            selected: categoria.id == seleccionada,
            onSelected: (_) => alSeleccionar(categoria.id),
          ),
      ],
    );
  }
}

class _GrupoPublicacion extends StatelessWidget {
  const _GrupoPublicacion({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Theme.of(context).brightness == Brightness.dark
          ? ConfiguracionTema.superficieOscura
          : const Color(0xFFF3F3F3),
      borderRadius: BorderRadius.circular(42),
    ),
    child: Column(children: children),
  );
}

class _FilaPublicacion extends StatelessWidget {
  const _FilaPublicacion({
    required this.icono,
    required this.titulo,
    this.abierta = false,
    this.alPresionar,
    this.child,
    this.campoEnLinea,
  });
  final IconData icono;
  final String titulo;
  final bool abierta;
  final VoidCallback? alPresionar;
  final Widget? child;
  final Widget? campoEnLinea;
  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final color = oscuro
        ? ConfiguracionTema.textoOscuro
        : ConfiguracionTema.grafito;
    return Column(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(36),
          onTap: alPresionar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 19),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: ConfiguracionTema.azulNoche,
                  child: Icon(icono, color: Colors.white, size: 23),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child:
                      campoEnLinea ??
                      Text(
                        titulo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                ),
                if (campoEnLinea == null)
                  Icon(abierta ? Icons.remove : Icons.add, color: color),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 280),
          alignment: Alignment.topCenter,
          child: abierta && child != null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  child: child!,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _TarjetaOpcion extends StatelessWidget {
  const _TarjetaOpcion({
    required this.ancho,
    required this.titulo,
    required this.icono,
    required this.activa,
    required this.alCambiar,
  });
  final double ancho;
  final String titulo;
  final IconData icono;
  final bool activa;
  final ValueChanged<bool> alCambiar;
  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final color = oscuro ? ConfiguracionTema.textoOscuro : Colors.black;
    return Container(
      width: ancho,
      height: 154,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: oscuro
            ? ConfiguracionTema.superficieOscura
            : const Color(0xFFF3F3F3),
        borderRadius: BorderRadius.circular(38),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, color: color, size: 31),
          const Spacer(),
          Text(
            titulo,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Switch.adaptive(
              value: activa,
              onChanged: alCambiar,
              activeThumbColor: Colors.white,
              activeTrackColor: ConfiguracionTema.azulNoche,
            ),
          ),
        ],
      ),
    );
  }
}
