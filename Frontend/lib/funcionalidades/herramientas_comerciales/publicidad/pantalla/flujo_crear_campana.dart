import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/selector_contenido.dart';
import '../diseno/piezas_publicidad.dart';
import '../logica/controlador_publicidad_servidor.dart';
import '../logica/errores_publicidad.dart';
import '../datos/fuente_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import 'hoja_pedir_creditos.dart';

/// Crear una publicidad, un paso por pantalla:
///
/// contenido → qué se anuncia → a dónde lleva → cuántas horas → horas de
/// Smart Timing → confirmar.
///
/// Todo dentro del mismo día. Smart Timing elige las horas solo; el local
/// no marca nada.
class FlujoCrearCampana extends StatefulWidget {
  const FlujoCrearCampana({
    required this.controlador,
    required this.contenido,
    this.selector = const SelectorContenidoGaleria(),
    super.key,
  });

  final FuentePublicidad controlador;

  /// Lo que se eligió en la galería antes de abrir el flujo.
  final ContenidoAnuncio contenido;
  final SelectorContenido selector;

  static Route<Campana> ruta({
    required FuentePublicidad controlador,
    required ContenidoAnuncio contenido,
    SelectorContenido selector = const SelectorContenidoGaleria(),
  }) => MaterialPageRoute<Campana>(
    fullscreenDialog: true,
    builder: (_) => FlujoCrearCampana(
      controlador: controlador,
      contenido: contenido,
      selector: selector,
    ),
  );

  @override
  State<FlujoCrearCampana> createState() => _FlujoCrearCampanaState();
}

enum _Paso {
  contenido('Contenido'),
  anuncio('Qué anuncias'),
  destino('A dónde lleva'),
  duracion('Horas y créditos'),
  horario('Smart Timing'),
  confirmar('Confirmar');

  const _Paso(this.titulo);
  final String titulo;
}

class _FlujoCrearCampanaState extends State<FlujoCrearCampana> {
  late final _borrador = BorradorCampana()..contenido = widget.contenido;
  final _nombre = TextEditingController();
  final _enlace = TextEditingController(text: 'https://');
  var _paso = _Paso.contenido;
  var _haciaAdelante = true;
  Campana? _creada;

  FuentePublicidad get _c => widget.controlador;
  int get _costo => _c.costoDe(_borrador.horas);
  List<int> get _libres => _c.horasLibres(_borrador);

  @override
  void dispose() {
    // Se cierra sin campaña: la foto subida en un intento rechazado se borra
    // (si quedó en duda por la red, no: pudo haberse programado).
    if (_creada == null && _c is ControladorPublicidadServidor) {
      unawaited((_c as ControladorPublicidadServidor).descartarMedioSubido());
    }
    _nombre.dispose();
    _enlace.dispose();
    super.dispose();
  }

  bool get _valido => switch (_paso) {
    _Paso.contenido => _borrador.contenido != null,
    _Paso.anuncio =>
      _borrador.anunciado.trim().length >= 2 && _borrador.clasificacion != null,
    _Paso.destino => _borrador.destino.completo,
    _Paso.duracion =>
      _borrador.horas > 0 &&
          _borrador.horas <= _libres.length &&
          _costo <= _c.saldo,
    _Paso.horario =>
      _borrador.franjas.isNotEmpty &&
          _borrador.franjas.length == _borrador.horas,
    _Paso.confirmar => _nombre.text.trim().isNotEmpty && !_programando,
  };

  void _ir(_Paso paso) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _haciaAdelante = paso.index > _paso.index;
      _paso = paso;
    });
  }

  void _siguiente() {
    if (!_valido) return;
    RetroalimentacionHaptica.seleccion();
    switch (_paso) {
      case _Paso.destino:
        // De noche hoy ya no tiene horas: se entra sugiriendo mañana en vez
        // de dejar a la persona en un callejón sin salida.
        if (_borrador.dia == DiaCampana.hoy &&
            _libresDe(DiaCampana.hoy).isEmpty &&
            _c.permiteManana &&
            _libresDe(DiaCampana.manana).isNotEmpty) {
          _borrador.dia = DiaCampana.manana;
        }
        // Si el producto vende menos horas, la duración se ajusta.
        _ajustarHoras();
      case _Paso.duracion:
        final pedidas = _borrador.horas;
        _c.asignarHoras(_borrador);
        if (_borrador.horas < pedidas) {
          final dia = _borrador.dia == DiaCampana.hoy ? 'Hoy' : 'Mañana';
          mostrarAviso(
            context,
            '$dia solo quedan ${_borrador.horas} horas buenas. Ajustamos la '
            'duración y el costo.',
          );
        }
      case _Paso.horario:
        if (_nombre.text.isEmpty) {
          _nombre.text = 'Anuncio de ${_borrador.anunciado.trim()}';
        }
      case _Paso.confirmar:
        unawaited(_programar());
        return;
      case _Paso.contenido || _Paso.anuncio:
        break;
    }
    _ir(_Paso.values[_paso.index + 1]);
  }

  /// Las horas libres de un día, sin cambiar el día elegido del borrador.
  List<int> _libresDe(DiaCampana dia) {
    final elegido = _borrador.dia;
    _borrador.dia = dia;
    try {
      return _c.horasLibres(_borrador);
    } finally {
      _borrador.dia = elegido;
    }
  }

  /// La duración nunca pasa de las horas libres del día elegido.
  void _ajustarHoras() {
    final libres = _libres.length;
    if (_borrador.horas > libres) _borrador.horas = libres;
    if (_borrador.horas == 0 && libres > 0) _borrador.horas = 1;
  }

  /// Cambia entre hoy y mañana: ajusta la duración y vuelve a elegir las
  /// horas de Smart Timing para el día nuevo.
  void _cambiarDia(DiaCampana dia) {
    if (_borrador.dia == dia) return;
    setState(() {
      _borrador.dia = dia;
      _ajustarHoras();
      _borrador.franjas = const [];
      if (_borrador.horas > 0) _c.asignarHoras(_borrador);
    });
  }

  var _programando = false;

  /// Programa la campaña. Con el servidor un rechazo (hora llena, precio
  /// cambiado, sin saldo) lanza [FalloPublicidad]: se dice por qué y se lleva
  /// al paso que hay que corregir. La misma clave se reusa en los reintentos,
  /// así que tocar de nuevo nunca cobra dos veces.
  Future<void> _programar() async {
    if (_programando) return;
    setState(() => _programando = true);
    final Campana? creada;
    try {
      creada = await _c.programar(_borrador, nombre: _nombre.text.trim());
    } on FalloPublicidad catch (e) {
      if (!mounted) return;
      setState(() => _programando = false);
      _alRechazar(e);
      return;
    }
    if (!mounted) return;
    setState(() => _programando = false);
    if (creada == null) {
      mostrarAviso(
        context,
        'Alguna hora ya no está libre o no alcanza el saldo. Revisa la '
        'duración.',
      );
      return;
    }
    RetroalimentacionHaptica.exito();
    setState(() => _creada = creada);
    if (_c case final ControladorPublicidadServidor s
        when s.avisoDeProgramar != null) {
      mostrarAviso(context, s.avisoDeProgramar!);
    }
  }

  /// El paso al que lleva cada rechazo del servidor (null: se queda).
  static _Paso? _pasoPara(ProblemaPublicidad p) => switch (p) {
    ProblemaPublicidad.horaLlena ||
    ProblemaPublicidad.horaYaContratada ||
    ProblemaPublicidad.horaPasada ||
    ProblemaPublicidad.fueraDeHorario => _Paso.horario,
    ProblemaPublicidad.enlaceInvalido ||
    ProblemaPublicidad.productoNoDisponible => _Paso.destino,
    ProblemaPublicidad.categoriaInvalida ||
    ProblemaPublicidad.contenidoNoPermitido ||
    ProblemaPublicidad.anunciadoInvalido => _Paso.anuncio,
    ProblemaPublicidad.saldoInsuficiente ||
    ProblemaPublicidad.diaInvalido => _Paso.duracion,
    ProblemaPublicidad.medioInvalido ||
    ProblemaPublicidad.fotoPesada ||
    ProblemaPublicidad.fotoTipo => _Paso.contenido,
    _ => null,
  };

  void _alRechazar(FalloPublicidad e) {
    mostrarAviso(context, e.mensaje);
    // Las horas se reasignaron: si ya no queda ninguna, la duración se ajustó.
    final paso = _pasoPara(e.problema);
    if (paso != null && paso != _paso) _ir(paso);
  }

  void _atras() {
    if (_paso == _Paso.contenido) {
      Navigator.of(context).maybePop();
    } else {
      _ir(_Paso.values[_paso.index - 1]);
    }
  }

  Future<void> _cambiarContenido() async {
    final nuevo = await widget.selector.elegir();
    if (nuevo == null || !mounted) return;
    setState(() => _borrador.contenido = nuevo);
  }

  @override
  Widget build(BuildContext context) {
    if (_creada case final creada?) {
      return _Listo(
        campana: creada,
        esManana: creada.esDeManana(_c.repositorio.ahora()),
      );
    }
    return PopScope(
      canPop: _paso == _Paso.contenido,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) _atras();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Cerrar',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: const Text('Crear publicidad'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(34),
            child: _Progreso(paso: _paso),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (hijo, animacion) {
                    final entra = hijo.key == ValueKey(_paso);
                    final desde = (entra == _haciaAdelante) ? .12 : -.12;
                    return FadeTransition(
                      opacity: animacion,
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(desde, 0),
                          end: Offset.zero,
                        ).animate(animacion),
                        child: hijo,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(_paso),
                    child: _cuerpo(context),
                  ),
                ),
              ),
              _Botonera(
                puedeVolver: _paso != _Paso.contenido,
                valido: _valido,
                ultimo: _paso == _Paso.confirmar,
                alVolver: _atras,
                alSeguir: _siguiente,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cuerpo(BuildContext context) => switch (_paso) {
    _Paso.contenido => _PasoContenido(
      contenido: _borrador.contenido!,
      alCambiar: _cambiarContenido,
      conProporcionBanner: !_c.repositorio.esSimulado,
    ),
    _Paso.anuncio => _PasoAnuncio(
      borrador: _borrador,
      controlador: _c,
      alCambiar: () => setState(() {}),
    ),
    _Paso.destino => _PasoDestino(
      borrador: _borrador,
      enlace: _enlace,
      inventario: _c.repositorio.inventario(),
      conHorario: _c.repositorio.esSimulado,
      alCambiar: () => setState(() {}),
    ),
    _Paso.duracion => _PasoDuracion(
      dia: _borrador.dia,
      alCambiarDia: _cambiarDia,
      ofreceManana: _c.permiteManana,
      libresHoy: _libresDe(DiaCampana.hoy),
      libresManana: _libresDe(DiaCampana.manana),
      horas: _borrador.horas,
      maximo: _libres.length,
      saldo: _c.saldo,
      costoDe: _c.costoDe,
      alCambiar: (h) => setState(() => _borrador.horas = h),
      esSimulado: _c.repositorio.esSimulado,
      alPedirCreditos: () async {
        await mostrarHojaPedirCreditos(context, _c);
        if (mounted) setState(() {});
      },
    ),
    _Paso.horario => _PasoHorario(borrador: _borrador),
    _Paso.confirmar => _PasoConfirmar(
      borrador: _borrador,
      manana: _c.manana,
      nombre: _nombre,
      costo: _costo,
      saldo: _c.saldo,
      alCambiarNombre: () => setState(() {}),
    ),
  };
}

/// El tope de letras se aplica, pero sin el contador de abajo.
Widget? _sinContador(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) => null;

// ------------------------------------------------------------ Marco

class _Progreso extends StatelessWidget {
  const _Progreso({required this.paso});

  final _Paso paso;

  @override
  Widget build(BuildContext context) {
    final total = _Paso.values.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Paso ${paso.index + 1} de $total: ${paso.titulo}',
            style: TextStyle(
              color: context.colorTextoSuave,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < total; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= paso.index
                          ? ConfiguracionTema.naranjaCoral
                          : context.colorTexto.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Botonera extends StatelessWidget {
  const _Botonera({
    required this.puedeVolver,
    required this.valido,
    required this.ultimo,
    required this.alVolver,
    required this.alSeguir,
  });

  final bool puedeVolver;
  final bool valido;
  final bool ultimo;
  final VoidCallback alVolver;
  final VoidCallback alSeguir;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
    child: ContenidoCentrado(
      anchoMaximo: 560,
      child: Row(
        children: [
          if (puedeVolver) ...[
            OutlinedButton(
              onPressed: alVolver,
              style: OutlinedButton.styleFrom(minimumSize: const Size(96, 54)),
              child: const Text('Atrás'),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: BotonPrincipalAncho(
              texto: ultimo ? 'Programar campaña' : 'Continuar',
              alTocar: valido ? alSeguir : null,
            ),
          ),
        ],
      ),
    ),
  );
}

/// El contenido de un paso: título, una línea de ayuda y lo propio.
class _MarcoPaso extends StatelessWidget {
  const _MarcoPaso({
    required this.titulo,
    required this.ayuda,
    required this.children,
  });

  final String titulo;
  final String ayuda;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
    children: [
      ContenidoCentrado(
        anchoMaximo: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              titulo,
              style: TextStyle(
                color: context.colorTexto,
                fontSize: 22,
                fontWeight: FontWeight.w900,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              ayuda,
              style: TextStyle(
                color: context.colorTextoSuave,
                fontSize: 14,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 18),
            ...children,
          ],
        ),
      ),
    ],
  );
}

/// Una opción que se elige tocando: borde marcado y un check.
class _Opcion extends StatelessWidget {
  const _Opcion({
    required this.elegida,
    required this.alTocar,
    required this.child,
  });

  final bool elegida;
  final VoidCallback alTocar;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: elegida,
    button: true,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: context.colorTarjeta(),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: elegida ? context.colorTexto : Colors.transparent,
          width: 2,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            RetroalimentacionHaptica.seleccion();
            alTocar();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(child: child),
                AnimatedScale(
                  scale: elegida ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  child: Icon(
                    Icons.check_circle_rounded,
                    color: context.colorTexto,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------ 1 · Contenido

class _PasoContenido extends StatelessWidget {
  const _PasoContenido({
    required this.contenido,
    required this.alCambiar,
    required this.conProporcionBanner,
  });

  final ContenidoAnuncio contenido;

  /// Con el servidor la vista previa tiene la forma del banner de Inicio.
  final bool conProporcionBanner;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) => _MarcoPaso(
    titulo: 'Tu anuncio',
    ayuda: 'Así se verá en Umarket. Puedes cambiarlo por otra foto o video.',
    children: [
      LayoutBuilder(
        builder: (context, limites) => VistaContenido(
          contenido: contenido,
          tamano: limites.maxWidth,
          alto: conProporcionBanner
              ? limites.maxWidth / 1.68
              : (limites.maxWidth * .8).clamp(200, 360).toDouble(),
          radio: 26,
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Icon(
            contenido.esVideo ? Icons.videocam_outlined : Icons.photo_outlined,
            size: 18,
            color: context.colorTextoSuave,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              contenido.nombreArchivo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
            ),
          ),
          TextButton.icon(
            onPressed: alCambiar,
            style: TextButton.styleFrom(foregroundColor: context.colorTexto),
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('Cambiar'),
          ),
        ],
      ),
    ],
  );
}

// ------------------------------------------------------------ 2 · Anuncio

class _PasoAnuncio extends StatefulWidget {
  const _PasoAnuncio({
    required this.borrador,
    required this.controlador,
    required this.alCambiar,
  });

  final BorradorCampana borrador;
  final FuentePublicidad controlador;
  final VoidCallback alCambiar;

  @override
  State<_PasoAnuncio> createState() => _PasoAnuncioState();
}

class _PasoAnuncioState extends State<_PasoAnuncio> {
  late final _texto = TextEditingController(text: widget.borrador.anunciado);
  final _foco = FocusNode();
  var _corrigiendo = false;

  BorradorCampana get _b => widget.borrador;

  @override
  void dispose() {
    _texto.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _escribir(String texto) {
    _b.anunciado = texto;
    // Mientras no la corrija, la sugerencia sigue a lo que escribe.
    if (!_b.clasificacionManual) {
      _b.clasificacion = texto.trim().length < 2
          ? null
          : widget.controlador.repositorio.clasificar(texto);
    }
    widget.alCambiar();
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.controlador.repositorio;
    final categorias = repo.categorias();
    final c = _b.clasificacion;
    final categoria = c == null
        ? null
        : categorias.firstWhere((x) => x.id == c.categoriaId);
    return _MarcoPaso(
      titulo: '¿Qué quieres anunciar?',
      ayuda: 'Escríbelo como lo dirías. Con eso elegimos las mejores horas.',
      children: [
        RawAutocomplete<String>(
          textEditingController: _texto,
          focusNode: _foco,
          optionsBuilder: (valor) => repo.sugerencias(valor.text),
          onSelected: _escribir,
          fieldViewBuilder: (context, controlador, foco, alEnviar) => TextField(
            controller: controlador,
            focusNode: foco,
            autofocus: _b.anunciado.isEmpty,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 80,
            buildCounter: _sinContador,
            onChanged: _escribir,
            onSubmitted: (_) => alEnviar(),
            decoration: const InputDecoration(
              hintText: 'Brownies, salteñas, tutorías…',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          optionsViewBuilder: (context, alElegir, opciones) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              color: context.colorTarjeta(ConfiguracionTema.fondo),
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxHeight: 240,
                  maxWidth: 520,
                ),
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shrinkWrap: true,
                  children: [
                    for (final o in opciones)
                      ListTile(
                        dense: true,
                        title: Text(o),
                        onTap: () => alElegir(o),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: categoria == null
              ? const SizedBox(width: double.infinity)
              : PanelComercial(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 18,
                            color: context.colorTextoSuave,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Lo tomamos como ${categoria.nombre}: '
                              '${c!.subcategoria}',
                              style: TextStyle(
                                color: context.colorTexto,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () =>
                                setState(() => _corrigiendo = !_corrigiendo),
                            style: TextButton.styleFrom(
                              foregroundColor: context.colorTexto,
                            ),
                            child: Text(_corrigiendo ? 'Listo' : 'Corregir'),
                          ),
                        ],
                      ),
                      if (_corrigiendo) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final cat in categorias)
                              for (final sub in cat.subcategorias)
                                ChoiceChip(
                                  label: Text('${cat.nombre}: $sub'),
                                  selected: c == Clasificacion(cat.id, sub),
                                  onSelected: (_) {
                                    _b
                                      ..clasificacion = Clasificacion(
                                        cat.id,
                                        sub,
                                      )
                                      ..clasificacionManual = true;
                                    setState(() => _corrigiendo = false);
                                    widget.alCambiar();
                                  },
                                ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ 3 · Destino

class _PasoDestino extends StatelessWidget {
  const _PasoDestino({
    required this.borrador,
    required this.enlace,
    required this.inventario,
    required this.alCambiar,
    required this.conHorario,
  });

  final BorradorCampana borrador;
  final TextEditingController enlace;
  final List<ProductoInventario> inventario;

  /// Solo la simulación sabe a qué horas se vende cada producto.
  final bool conHorario;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) {
    final destino = borrador.destino;
    return _MarcoPaso(
      titulo: '¿A dónde lleva el anuncio?',
      ayuda: 'Lo que se abre cuando alguien lo toca.',
      children: [
        for (final tipo in TipoDestino.values) ...[
          _Opcion(
            elegida: destino.tipo == tipo,
            alTocar: () {
              borrador.destino = switch (tipo) {
                TipoDestino.enlace => DestinoAnuncio(
                  tipo,
                  enlace: enlace.text.trim(),
                ),
                _ => DestinoAnuncio(tipo),
              };
              alCambiar();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tipo.titulo,
                  style: TextStyle(
                    color: context.colorTexto,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  tipo.detalle,
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: switch (destino.tipo) {
            TipoDestino.local => const SizedBox(width: double.infinity),
            TipoDestino.producto => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SubtituloComercial('¿Cuál producto?', arriba: 10),
                for (final p in inventario) ...[
                  _Opcion(
                    elegida: destino.producto?.id == p.id,
                    alTocar: () {
                      borrador.destino = DestinoAnuncio(
                        TipoDestino.producto,
                        producto: p,
                      );
                      alCambiar();
                    },
                    child: Row(
                      children: [
                        Text(p.emoji, style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.nombre,
                                style: TextStyle(
                                  color: context.colorTexto,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (conHorario)
                                Text(
                                  'Se vende de ${horaTexto(p.horaApertura)} a '
                                  '${horaTexto(p.horaCierre)}',
                                  style: TextStyle(
                                    color: context.colorTextoSuave,
                                    fontSize: 12.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
            TipoDestino.enlace => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextField(
                controller: enlace,
                autofocus: true,
                keyboardType: TextInputType.url,
                autocorrect: false,
                onChanged: (texto) {
                  borrador.destino = DestinoAnuncio(
                    TipoDestino.enlace,
                    enlace: texto.trim(),
                  );
                  alCambiar();
                },
                decoration: InputDecoration(
                  hintText: 'https://instagram.com/tu_local',
                  prefixIcon: const Icon(Icons.link_rounded),
                  errorText:
                      enlace.text.trim().length > 8 &&
                          !DestinoAnuncio.enlaceValido(enlace.text)
                      ? 'Tiene que empezar con https:// y ser una dirección'
                      : null,
                ),
              ),
            ),
          },
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ 4 · Duración

class _PasoDuracion extends StatelessWidget {
  const _PasoDuracion({
    required this.dia,
    required this.alCambiarDia,
    required this.ofreceManana,
    required this.libresHoy,
    required this.libresManana,
    required this.horas,
    required this.maximo,
    required this.saldo,
    required this.costoDe,
    required this.alCambiar,
    required this.alPedirCreditos,
    required this.esSimulado,
  });

  /// El día elegido y cómo cambiarlo. [ofreceManana] es falso si el servidor
  /// todavía no sabe programar para mañana: entonces solo hay hoy.
  final DiaCampana dia;
  final ValueChanged<DiaCampana> alCambiarDia;
  final bool ofreceManana;

  /// Las horas libres de cada día, para decir cuántas quedan.
  final List<int> libresHoy;
  final List<int> libresManana;

  final int horas;

  /// Las horas que todavía se pueden contratar en el día elegido.
  final int maximo;
  final int saldo;
  final int Function(int) costoDe;
  final ValueChanged<int> alCambiar;
  final VoidCallback alPedirCreditos;

  /// Los precios de la simulación no son los reales: solo ahí se avisa.
  final bool esSimulado;

  @override
  Widget build(BuildContext context) {
    final esHoy = dia == DiaCampana.hoy;
    final palabraDia = esHoy ? 'hoy' : 'mañana';
    // Hoy sin horas pero mañana sí: se dice y se deja elegir mañana.
    final sugerirManana =
        ofreceManana && libresHoy.isEmpty && libresManana.isNotEmpty;
    final selector = ofreceManana
        ? _SelectorDia(
            dia: dia,
            libresHoy: libresHoy.length,
            libresManana: libresManana.length,
            alCambiar: (d) {
              RetroalimentacionHaptica.seleccion();
              alCambiarDia(d);
            },
          )
        : null;
    if (maximo == 0) {
      return _MarcoPaso(
        titulo: esHoy ? 'Hoy ya no quedan horas' : 'Mañana ya no quedan horas',
        ayuda: sugerirManana
            ? 'Hoy ya no quedan horas. Programa para mañana desde las '
                  '${libresManana.first}:00.'
            : esHoy
            ? ofreceManana
                  ? 'Las horas de hoy ya pasaron o están ocupadas, y las de '
                        'mañana también.'
                  : 'La publicidad se contrata por horas del mismo día y las '
                        'de hoy ya pasaron o están ocupadas. Vuelve mañana '
                        'temprano.'
            : 'Las horas de mañana ya están ocupadas. Prueba con otro día.',
        children: [?selector],
      );
    }
    final costo = costoDe(horas);
    final alcanza = costo <= saldo;
    void cambiar(int h) {
      RetroalimentacionHaptica.seleccion();
      alCambiar(h);
    }

    return _MarcoPaso(
      titulo: '¿Cuántas horas $palabraDia?',
      ayuda: esHoy
          ? 'Hoy puedes contratar hasta $maximo '
                '${maximo == 1 ? 'hora' : 'horas'}. Lo que no circule hoy no '
                'pasa a mañana.'
          : 'Mañana puedes contratar hasta $maximo '
                '${maximo == 1 ? 'hora' : 'horas'}, desde las '
                '${libresManana.first}:00. Los créditos se cobran al '
                'programar.',
      children: [
        ?selector,
        if (sugerirManana) ...[
          const SizedBox(height: 8),
          Text(
            'Hoy ya no quedan horas. Programa para mañana desde las '
            '${libresManana.first}:00.',
            style: TextStyle(
              color: context.colorTextoSuave,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ],
        if (selector != null) const SizedBox(height: 12),
        PanelComercial(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 18),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Una hora menos',
                    onPressed: horas > 1 ? () => cambiar(horas - 1) : null,
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  SizedBox(
                    width: 120,
                    child: Column(
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          transitionBuilder: (hijo, a) => ScaleTransition(
                            scale: Tween(begin: .7, end: 1.0).animate(a),
                            child: FadeTransition(opacity: a, child: hijo),
                          ),
                          child: Text(
                            '$horas',
                            key: ValueKey(horas),
                            style: TextStyle(
                              color: context.colorTexto,
                              fontSize: 48,
                              fontWeight: FontWeight.w900,
                              height: 1,
                            ),
                          ),
                        ),
                        Text(
                          horas == 1 ? 'hora' : 'horas',
                          style: TextStyle(
                            color: context.colorTextoSuave,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Una hora más',
                    onPressed: horas < maximo ? () => cambiar(horas + 1) : null,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Una pastilla por hora posible: se llenan al subir.
              Row(
                children: [
                  for (var i = 1; i <= maximo; i++) ...[
                    if (i > 1) const SizedBox(width: 4),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => cambiar(i),
                        child: AnimatedContainer(
                          duration: Duration(milliseconds: 160 + i * 25),
                          curve: Curves.easeOutCubic,
                          height: 10,
                          decoration: BoxDecoration(
                            color: i <= horas
                                ? ConfiguracionTema.naranjaCoral
                                : context.colorTexto.withValues(alpha: .08),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        PanelComercial(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ContadorAnimado(
                    valor: costo,
                    estilo: TextStyle(
                      color: context.colorTexto,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      'créditos',
                      style: TextStyle(
                        color: context.colorTextoSuave,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                alcanza
                    ? 'Tienes ${formatoMiles(saldo)}. Te quedan '
                          '${formatoMiles(saldo - costo)}.'
                    : 'Tienes ${formatoMiles(saldo)}. Te faltan '
                          '${formatoMiles(costo - saldo)}.',
                style: TextStyle(
                  color: alcanza
                      ? context.colorTextoSuave
                      : colorAlerta(context),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!alcanza) ...[
                const SizedBox(height: 10),
                FilledButton.tonal(
                  onPressed: alPedirCreditos,
                  child: const Text('Pedir créditos'),
                ),
              ],
            ],
          ),
        ),
        if (esSimulado) ...[
          const SizedBox(height: 8),
          Text(
            'Precios de prueba: todavía no son las tarifas reales.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colorTextoSuave, fontSize: 12),
          ),
        ],
      ],
    );
  }
}

/// "Hoy / Mañana": para qué día se programa. Cada opción dice cuántas horas
/// quedan.
class _SelectorDia extends StatelessWidget {
  const _SelectorDia({
    required this.dia,
    required this.libresHoy,
    required this.libresManana,
    required this.alCambiar,
  });

  final DiaCampana dia;
  final int libresHoy;
  final int libresManana;
  final ValueChanged<DiaCampana> alCambiar;

  static String _libres(int n) => switch (n) {
    0 => 'Sin horas',
    1 => '1 hora libre',
    _ => '$n horas libres',
  };

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, d) in DiaCampana.values.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(
          child: _Opcion(
            elegida: dia == d,
            alTocar: () => alCambiar(d),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.etiqueta,
                  style: TextStyle(
                    color: context.colorTexto,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  _libres(d == DiaCampana.hoy ? libresHoy : libresManana),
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
        ),
      ],
    ],
  );
}

// ------------------------------------------------------------ 5 · Horario

class _PasoHorario extends StatelessWidget {
  const _PasoHorario({required this.borrador});

  final BorradorCampana borrador;

  @override
  Widget build(BuildContext context) {
    final franjas = borrador.franjas;
    final motivos = {for (final f in franjas) f.motivo}.toList();
    return _MarcoPaso(
      titulo: borrador.dia == DiaCampana.hoy
          ? 'Tus horas de hoy'
          : 'Tus horas de mañana',
      ayuda:
          'Smart Timing eligió las horas en que más gente busca '
          '${borrador.anunciado.trim().toLowerCase()}. No tienes que marcar '
          'nada.',
      children: [
        for (final (i, f) in franjas.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AparicionEscalonada(
              orden: i,
              child: PanelComercial(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      color: context.colorTexto,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        franjaTexto(f.hora),
                        style: TextStyle(
                          color: context.colorTexto,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        f.motivo,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          color: context.colorTextoSuave,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          motivos.length == 1
              ? 'Elegidas por ${motivos.first}.'
              : 'Elegidas por ${motivos.take(motivos.length - 1).join(', ')} '
                    'y ${motivos.last}.',
          style: TextStyle(
            color: context.colorTextoSuave,
            fontSize: 13,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ 6 · Confirmar

class _PasoConfirmar extends StatelessWidget {
  const _PasoConfirmar({
    required this.borrador,
    required this.manana,
    required this.nombre,
    required this.costo,
    required this.saldo,
    required this.alCambiarNombre,
  });

  final BorradorCampana borrador;

  /// El día de mañana, para escribirlo cuando se programa para mañana.
  final DateTime manana;
  final TextEditingController nombre;
  final int costo;
  final int saldo;
  final VoidCallback alCambiarNombre;

  @override
  Widget build(BuildContext context) {
    final franjas = borrador.franjas;
    final esManana = borrador.dia == DiaCampana.manana;
    final horasTexto = franjas.map((f) => franjaTexto(f.hora)).join(', ');
    return _MarcoPaso(
      titulo: 'Revisa y confirma',
      ayuda: 'Te avisaremos cuando empiece y cuando tenga resultados.',
      children: [
        Row(
          children: [
            VistaContenido(
              contenido: borrador.contenido!,
              tamano: 76,
              radio: 20,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: nombre,
                onChanged: (_) => alCambiarNombre(),
                textCapitalization: TextCapitalization.sentences,
                maxLength: 60,
                buildCounter: _sinContador,
                decoration: const InputDecoration(
                  labelText: 'Nombre del anuncio',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        PanelComercial(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              _Resumen('Anuncia', borrador.anunciado.trim()),
              _Resumen('Al tocarlo', borrador.destino.texto),
              if (esManana)
                _Resumen(
                  'Día',
                  'Mañana, ${diasLargos[manana.weekday - 1]} ${manana.day}',
                ),
              _Resumen(
                'Horas',
                '${franjas.length} ${esManana ? 'mañana' : 'hoy'}',
              ),
              _Resumen(
                'Circula',
                esManana ? 'Mañana, $horasTexto' : horasTexto,
              ),
              _Resumen('Cuesta', '${formatoMiles(costo)} créditos'),
              _Resumen('Te quedan', '${formatoMiles(saldo - costo)} créditos'),
            ],
          ),
        ),
        if (esManana) ...[
          const SizedBox(height: 10),
          Text(
            'Los créditos se cobran ahora, al programar, aunque el anuncio '
            'empiece mañana.',
            style: TextStyle(
              color: context.colorTextoSuave,
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ],
      ],
    );
  }
}

class _Resumen extends StatelessWidget {
  const _Resumen(this.titulo, this.valor);

  final String titulo;
  final String valor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Text(
          titulo,
          style: TextStyle(color: context.colorTextoSuave, fontSize: 13.5),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            valor,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: context.colorTexto,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Campaña programada: un check que aparece y volver.
class _Listo extends StatelessWidget {
  const _Listo({required this.campana, required this.esManana});

  final Campana campana;

  /// Si la campaña es de mañana, se dice.
  final bool esManana;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (salio, _) {
      if (!salio) Navigator.of(context).pop(campana);
    },
    child: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 520),
                curve: Curves.easeOutBack,
                builder: (context, t, hijo) =>
                    Transform.scale(scale: t, child: hijo),
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: colorExito(context).withValues(alpha: .15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 52,
                    color: colorExito(context),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'Campaña programada',
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '«${campana.nombre}» circula ${campana.horasContratadas} '
                'horas${esManana ? ' mañana' : ''}. Te avisaremos antes de que '
                'empiece.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.colorTextoSuave, height: 1.4),
              ),
              const Spacer(),
              ContenidoCentrado(
                anchoMaximo: 560,
                child: BotonPrincipalAncho(
                  texto: 'Listo',
                  alTocar: () => Navigator.of(context).pop(campana),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
