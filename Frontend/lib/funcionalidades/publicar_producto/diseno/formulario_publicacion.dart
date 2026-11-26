import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import 'selector_categoria_publicacion.dart';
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
import 'campo_nombre_publicacion.dart';
import 'campo_precio_publicacion.dart';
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

  @override
  void initState() {
    super.initState();
    _galeria = [...widget.imagenesIniciales];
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
        stock: stock.text,
        emoji: widget.controlador.emoji,
        galeria: _galeria,
        variantes: _variantes,
        categoriaId: _categoriaId,
        vigencia: vigenciaATexto(_vigencia),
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
    if (_categoriaId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona una categoría.')),
      );
      return;
    }
    // Un borrador de ayer con "hasta hoy a las 20:00": se avisa aqui en vez
    // de dejar que el servidor lo rechace.
    final venceEn = _vigencia.venceEn(DateTime.now());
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
        cantidad: int.tryParse(stock.text) ?? 1,
        emoji: widget.controlador.emoji,
        descripcion: descripcion.text,
        esServicio: false,
        galeria: _galeria,
        variantes: _variantes,
        categoriaId: _categoriaId!,
        // Se calcula al publicar, no al elegir: "24 horas" cuenta desde
        // que sale, aunque el formulario haya quedado abierto un rato.
        venceEn: _vigencia.venceEn(DateTime.now()),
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
    builder: (_, _) {
      final oscuro = Theme.of(context).brightness == Brightness.dark;
      final pasosObligatorios = [
        nombre.text.trim().length >= 3 && descripcion.text.trim().isNotEmpty,
        double.tryParse(precio.text.replaceAll(',', '.')) != null,
        _categoriaId != null,
      ];
      final pasoActivo = pasosObligatorios.indexWhere((valor) => !valor);
      final formularioCompleto = pasosObligatorios.every((valor) => valor);
      final colorTextoSecundario = oscuro
          ? Color(0xFFE6E1D5)
          : Color(0xFF474646);

      return Form(
        key: llave,
        child: Theme(
          data: Theme.of(context).copyWith(
            textTheme: Theme.of(context).textTheme.apply(
              bodyColor: colorTextoSecundario,
              displayColor: colorTextoSecundario,
            ),
            inputDecorationTheme: Theme.of(context).inputDecorationTheme
                .copyWith(
                  filled: true,
                  // El campo NO puede ser del color de la tarjeta. Antes los
                  // dos eran 0xFFE6E1D5: crema sobre crema y sin borde, asi
                  // que el campo no se veia y la pista parecia un texto
                  // suelto que no se podia tocar. Blanco con un borde fino lo
                  // separa sin salirse de la paleta.
                  fillColor: oscuro
                      ? ConfiguracionTema.superficieOscuraAlta
                      : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: oscuro
                          ? ConfiguracionTema.bordeOscuro
                          : const Color(0xFFD3CDBF),
                    ),
                  ),
                  // La pista explica que va en cada campo, y cortada en "Un
                  // nombre claro para tu p..." no explicaba nada. Dos lineas
                  // alcanzan para todas las del formulario.
                  hintMaxLines: 2,
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: const BorderSide(
                      color: ConfiguracionTema.primario,
                      width: 1.5,
                    ),
                  ),
                  labelStyle: TextStyle(color: colorTextoSecundario),
                  hintStyle: TextStyle(color: colorTextoSecundario),
                  prefixIconColor: colorTextoSecundario,
                  prefixStyle: TextStyle(color: colorTextoSecundario),
                ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PasoPublicacion(
                numero: '01',
                completo: pasosObligatorios[0],
                activo: pasoActivo == 0,
                child: _TarjetaFormulario(
                  titulo: 'Cuéntanos lo esencial',
                  child: Column(
                    children: [
                      CampoNombrePublicacion(controlador: nombre),
                      const SizedBox(height: 13),
                      CampoDescripcionPublicacion(controlador: descripcion),
                    ],
                  ),
                ),
              ),
              _PasoPublicacion(
                numero: '02',
                completo: pasosObligatorios[1],
                activo: pasoActivo == 1,
                child: _TarjetaFormulario(
                  titulo: 'Precio y disponibilidad',
                  child: LayoutBuilder(
                    builder: (context, restricciones) {
                      final precioWidget = CampoPrecioPublicacion(
                        controlador: precio,
                      );
                      final stockWidget = TextFormField(
                        controller: stock,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          hintText: 'Si quieres, indica la cantidad',
                          prefixIcon: Icon(Icons.inventory_2_outlined),
                        ),
                        validator: (valor) {
                          if (valor == null || valor.trim().isEmpty) {
                            return null;
                          }
                          final cantidad = int.tryParse(valor);
                          return cantidad == null || cantidad < 0
                              ? 'Ingresa una cantidad válida.'
                              : null;
                        },
                      );
                      // Hasta cuando se ve: es disponibilidad, como la
                      // cantidad, asi que va en este mismo paso.
                      final vigenciaWidget = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 16),
                          Text(
                            '¿Hasta cuándo se ve?',
                            style: TextStyle(
                              color: colorTextoSecundario,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SelectorVigenciaPublicacion(
                            vigencia: _vigencia,
                            esPersonal: true,
                            alCambiar: (nueva) {
                              setState(() => _vigencia = nueva);
                              _guardarBorrador();
                            },
                          ),
                        ],
                      );
                      if (restricciones.maxWidth < 520) {
                        return Column(
                          children: [
                            precioWidget,
                            const SizedBox(height: 13),
                            stockWidget,
                            vigenciaWidget,
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: precioWidget),
                              const SizedBox(width: 13),
                              Expanded(child: stockWidget),
                            ],
                          ),
                          vigenciaWidget,
                        ],
                      );
                    },
                  ),
                ),
              ),
              _PasoPublicacion(
                numero: '03',
                completo: pasosObligatorios[2],
                activo: pasoActivo == 2,
                child: _TarjetaFormulario(
                  titulo: 'Elige una categoría',
                  child: _SelectorCategoriaObligatoria(
                    categorias: _categorias,
                    seleccionada: _categoriaId,
                    cargando: _cargandoCategorias,
                    conError: _errorCategorias,
                    alReintentar: _cargarCategorias,
                    alSeleccionar: (id) {
                      setState(() => _categoriaId = id);
                      _guardarBorrador();
                    },
                  ),
                ),
              ),
              _PasoPublicacion(
                numero: '04',
                completo: _galeria.isNotEmpty,
                activo: pasoActivo == -1,
                child: _TarjetaFormulario(
                  titulo: 'Fotos opcionales',
                  child: SelectorGaleria(
                    rutas: _galeria,
                    alCambiar: (rutas) {
                      setState(() => _galeria = rutas);
                      _guardarBorrador();
                    },
                  ),
                ),
              ),
              // Va al final y es opcional: la mayoria de lo que se publica no
              // tiene sabores, y quien no los necesita no deberia tropezarse
              // con este paso antes de llegar al boton de publicar.
              _PasoPublicacion(
                numero: '05',
                completo: _variantes.isNotEmpty,
                activo: pasoActivo == -1,
                ultimo: true,
                child: _TarjetaFormulario(
                  titulo: 'Sabores o tamaños',
                  child: EditorVariantes(
                    precioProducto: double.tryParse(
                      precio.text.replaceAll(',', '.'),
                    ),
                    variantes: _variantes,
                    alCambiar: (nombres) {
                      setState(() => _variantes = nombres);
                      _guardarBorrador();
                    },
                  ),
                ),
              ),
              const SizedBox(height: 18),
              BotonConfirmarPublicacion(
                alPresionar: _publicando || !formularioCompleto
                    ? null
                    : publicar,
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

    return SelectorCategoriaPublicacion(
      categorias: categorias,
      seleccionada: seleccionada,
      alSeleccionar: alSeleccionar,
    );
  }
}

class _PasoPublicacion extends StatelessWidget {
  const _PasoPublicacion({
    required this.numero,
    required this.completo,
    required this.activo,
    required this.child,
    this.ultimo = false,
  });

  final String numero;
  final bool completo;
  final bool activo;
  final bool ultimo;
  final Widget child;

  static const _verdeCompleto = Color(0xFF2E7D32);

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Padding(
        padding: EdgeInsets.only(left: 54, bottom: ultimo ? 0 : 16),
        child: child,
      ),
      if (!ultimo)
        Positioned(
          left: 21.5,
          top: 38,
          bottom: 0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 420),
            width: 5,
            decoration: BoxDecoration(
              color: completo ? _verdeCompleto : const Color(0xFFE6E1D5),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      Positioned(
        left: 3,
        top: 0,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              width: activo ? 38 : 32,
              height: activo ? 38 : 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: completo
                    ? _verdeCompleto
                    : activo
                    ? Color(0xFFE6E1D5)
                    : const Color(0xFFE6E1D5),
                shape: BoxShape.circle,
                border: activo
                    ? Border.all(color: ConfiguracionTema.primario, width: 4)
                    : null,
                boxShadow: activo
                    ? const [
                        BoxShadow(color: Color(0x44474646), blurRadius: 12),
                      ]
                    : null,
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: completo
                    ? const Icon(
                        Icons.check_rounded,
                        key: ValueKey('completo'),
                        color: Color(0xFFE6E1D5),
                        size: 18,
                      )
                    : Text(
                        numero,
                        key: ValueKey(numero),
                        // El circulo es crema en los dos temas: el
                        // numero va siempre en grafito.
                        style: const TextStyle(
                          color: ConfiguracionTema.grafito,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class _TarjetaFormulario extends StatelessWidget {
  const _TarjetaFormulario({required this.titulo, required this.child});

  final String titulo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(2, 4, 2, 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: oscuro ? ConfiguracionTema.superficieOscura : Color(0xFFE6E1D5),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: TextStyle(
              color: oscuro ? Color(0xFFE6E1D5) : Color(0xFF474646),
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
