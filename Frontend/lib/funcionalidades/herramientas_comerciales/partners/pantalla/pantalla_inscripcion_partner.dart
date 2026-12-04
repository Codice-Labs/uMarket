import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../../../elementos_compartidos/sesion/sesion_usuario.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_partners.dart';
import '../logica/errores_partners.dart';
import '../modelos/modelos_partners.dart';
import 'acciones_partners.dart';
import 'piezas_partners.dart';

/// Abre la galería y devuelve la foto, o null si se cancela.
typedef ElegirFoto = Future<Uint8List?> Function();

Future<Uint8List?> elegirFotoDeGaleria() async {
  final archivo = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 800,
    imageQuality: 85,
  );
  return archivo?.readAsBytes();
}

/// La inscripción a Partners: un currículum comercial breve.
///
/// Nombre y carrera salen del perfil; el resto lo escribe el estudiante.
/// La foto no se analiza: nada se deduce de ella.
///
/// Con [soloDisponibilidad] sirve para cambiar días y horas después. Con
/// [editar] se cambia el perfil completo: llega con lo ya escrito y, si no se
/// elige otra foto, se queda la que estaba.
class PantallaInscripcionPartner extends StatefulWidget {
  const PantallaInscripcionPartner({
    required this.registro,
    this.elegirFoto = elegirFotoDeGaleria,
    this.soloDisponibilidad = false,
    this.editar = false,
    super.key,
  });

  final FuentePartners registro;
  final ElegirFoto elegirFoto;
  final bool soloDisponibilidad;
  final bool editar;

  static Route<void> ruta(
    FuentePartners registro, {
    bool soloDisponibilidad = false,
    bool editar = false,
  }) => MaterialPageRoute<void>(
    builder: (_) => PantallaInscripcionPartner(
      registro: registro,
      soloDisponibilidad: soloDisponibilidad,
      editar: editar,
    ),
  );

  @override
  State<PantallaInscripcionPartner> createState() =>
      _PantallaInscripcionPartnerState();
}

class _PantallaInscripcionPartnerState
    extends State<PantallaInscripcionPartner> {
  FuentePartners get _r => widget.registro;

  Uint8List? _foto;
  late DisponibilidadSemanal _disponibilidad = {
    ...?_r.miPerfil?.disponibilidad,
  };
  final _pago = TextEditingController();
  final _presentacion = TextEditingController();
  final _experiencia = TextEditingController();
  final _otras = TextEditingController();
  final _habilidades = <Habilidad>{};

  /// Editando: la foto que ya tenía (si no se elige otra, se conserva).
  FotoPartner? _fotoActual;
  var _guardando = false;

  @override
  void initState() {
    super.initState();
    final yo = _r.miPerfil;
    if (widget.editar && yo != null) {
      _fotoActual = yo.foto;
      _pago.text = yo.pagoDiarioBs == yo.pagoDiarioBs.roundToDouble()
          ? '${yo.pagoDiarioBs.round()}'
          : '${yo.pagoDiarioBs}';
      _presentacion.text = yo.presentacion;
      _experiencia.text = yo.experiencia;
      _otras.text = yo.otrasHabilidades;
      _habilidades.addAll(yo.habilidades);
    }
  }

  String get _nombre {
    final n = SesionUsuario.instancia.perfil?.nombre.trim() ?? '';
    if (n.isNotEmpty) return n;
    final yo = widget.editar ? _r.miPerfil?.nombre : null;
    return yo == null || yo.isEmpty ? 'Tu nombre' : yo;
  }

  String get _carrera {
    final c = SesionUsuario.instancia.perfil?.carrera.trim() ?? '';
    if (c.isNotEmpty) return c;
    final yo = widget.editar ? _r.miPerfil?.carrera : null;
    return yo == null || yo.isEmpty ? 'Tu carrera' : yo;
  }

  @override
  void dispose() {
    for (final c in [_pago, _presentacion, _experiencia, _otras]) {
      c.dispose();
    }
    super.dispose();
  }

  double? get _pagoBs {
    final v = double.tryParse(_pago.text.trim().replaceAll(',', '.'));
    return v == null || v <= 0 ? null : v;
  }

  bool get _hayDias => _disponibilidad.values.any((l) => l.isNotEmpty);

  /// Lo que falta, en el orden del formulario.
  String? get _falta {
    if (_foto == null && _fotoActual == null) return 'Falta tu foto.';
    if (!_hayDias) return 'Elige al menos un día.';
    if (_pagoBs == null) return 'Escribe cuánto esperas ganar por día.';
    if (_presentacion.text.trim().isEmpty) return 'Preséntate en una línea.';
    if (_habilidades.isEmpty) return 'Elige al menos una habilidad.';
    return null;
  }

  Future<void> _elegirFoto() async {
    final bytes = await widget.elegirFoto();
    if (bytes != null && mounted) setState(() => _foto = bytes);
  }

  Future<void> _inscribir() async {
    final nueva = _foto;
    final pago = _pagoBs;
    final foto = nueva != null ? FotoPartner.real(nueva) : _fotoActual;
    if (_falta != null || foto == null || pago == null || _guardando) return;
    setState(() => _guardando = true);
    final ok = await accionPartners(
      context,
      () => _r.inscribir(
        PerfilPartner(
          id: _r.miId,
          nombre: _nombre,
          carrera: _carrera,
          foto: foto,
          presentacion: _presentacion.text.trim(),
          experiencia: _experiencia.text.trim(),
          habilidades: {..._habilidades},
          otrasHabilidades: _otras.text.trim(),
          disponibilidad: _disponibilidad,
          pagoDiarioBs: pago,
        ),
      ),
      exito: widget.editar ? 'Perfil guardado.' : null,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _guardando = false);
      return;
    }
    RetroalimentacionHaptica.exito();
    Navigator.of(context).pop();
  }

  Future<void> _guardarDisponibilidad() async {
    if (_guardando) return;
    setState(() => _guardando = true);
    final List<Acuerdo> afuera;
    try {
      afuera = await _r.cambiarDisponibilidad(_disponibilidad);
    } catch (error) {
      if (!mounted) return;
      setState(() => _guardando = false);
      mostrarAviso(context, traducirErrorPartners(error).texto);
      return;
    }
    if (!mounted) return;
    setState(() => _guardando = false);
    if (afuera.isNotEmpty) {
      final a = afuera.first;
      mostrarAviso(
        context,
        'Tienes una colaboración con ${a.local.nombre} (${a.resumen}). '
        'Cancélala antes de quitar esas horas.',
      );
      return;
    }
    RetroalimentacionHaptica.exito();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final solo = widget.soloDisponibilidad;
    final falta = solo ? null : _falta;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          solo
              ? 'Mi disponibilidad'
              : widget.editar
              ? 'Editar mi perfil'
              : 'Inscripción a Partners',
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          4,
          18,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ContenidoCentrado(
            anchoMaximo: 620,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!solo) ...[
                  _Encabezado(
                    foto: _foto,
                    fotoActual: _fotoActual,
                    fuente: _r,
                    nombre: _nombre,
                    carrera: _carrera,
                    alElegir: _elegirFoto,
                  ),
                  const SubtituloComercial('Cuánto esperas por día'),
                  TextField(
                    controller: _pago,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: const InputDecoration(
                      prefixText: 'Bs ',
                      hintText: '60',
                      helperText: 'Lo ven los locales antes de escribirte.',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                SubtituloComercial(
                  solo ? 'Días y horas que puedes' : 'Cuándo puedes',
                  arriba: solo ? 8 : 22,
                ),
                PanelComercial(
                  padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                  child: EditorDisponibilidad(
                    valor: _disponibilidad,
                    alCambiar: (v) => setState(() => _disponibilidad = v),
                  ),
                ),
                if (!solo) ...[
                  const SubtituloComercial('Preséntate'),
                  TextField(
                    controller: _presentacion,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 240,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText: 'Quién eres y qué te gustaría hacer.',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SubtituloComercial('Experiencia comercial', arriba: 12),
                  TextField(
                    controller: _experiencia,
                    minLines: 2,
                    maxLines: 4,
                    maxLength: 240,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      hintText:
                          'Ferias, ventas, atención. Si no tienes, '
                          'déjalo vacío.',
                    ),
                  ),
                  const SubtituloComercial('Habilidades', arriba: 12),
                  ChipsHabilidades(
                    elegidas: _habilidades,
                    alAlternar: (h) => setState(() {
                      if (!_habilidades.remove(h)) _habilidades.add(h);
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _otras,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Otras habilidades (opcional)',
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Text(
                    falta ?? '',
                    key: ValueKey(falta),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                BotonPrincipalAncho(
                  texto: _guardando
                      ? 'Guardando…'
                      : solo
                      ? 'Guardar'
                      : widget.editar
                      ? 'Guardar cambios'
                      : 'Inscribirme',
                  icono: solo || widget.editar
                      ? Icons.check_rounded
                      : Icons.handshake_rounded,
                  alTocar: _guardando
                      ? null
                      : solo
                      ? _guardarDisponibilidad
                      : (falta == null ? _inscribir : null),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Encabezado extends StatelessWidget {
  const _Encabezado({
    required this.foto,
    required this.fotoActual,
    required this.fuente,
    required this.nombre,
    required this.carrera,
    required this.alElegir,
  });

  /// La que acaba de elegir, o null.
  final Uint8List? foto;

  /// La que ya tenía al editar, o null.
  final FotoPartner? fotoActual;
  final FuentePartners fuente;
  final String nombre;
  final String carrera;
  final VoidCallback alElegir;

  @override
  Widget build(BuildContext context) => PanelComercial(
    child: Row(
      children: [
        Semantics(
          button: true,
          label: foto == null && fotoActual == null
              ? 'Elegir foto'
              : 'Cambiar foto',
          child: GestureDetector(
            onTap: alElegir,
            child: foto == null && fotoActual != null
                ? FotoCarnet(foto: fotoActual!, ancho: 84, fuente: fuente)
                : foto == null
                ? Container(
                    width: 84,
                    height: 102,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(
                        color: context.colorTexto.withValues(alpha: .18),
                      ),
                    ),
                    child: const Icon(
                      Icons.add_a_photo_outlined,
                      color: ConfiguracionTema.grafito,
                    ),
                  )
                : FotoCarnet(foto: FotoPartner.real(foto!), ancho: 84),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nombre,
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                carrera,
                style: TextStyle(color: context.colorTextoSuave, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Text(
                'Foto tipo carnet: de frente, con fondo blanco y buena luz.',
                style: TextStyle(
                  color: context.colorTextoSuave,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              TextButton(
                onPressed: alElegir,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  foregroundColor: context.colorTexto,
                ),
                child: Text(
                  foto == null && fotoActual == null
                      ? 'Elegir foto'
                      : 'Cambiar foto',
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
