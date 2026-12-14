import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:ui';

import '../../configuracion_aplicacion/configuracion_tema.dart';

/// Buscador visual compartido por inicio y locales.
class CampoBusqueda extends StatefulWidget {
  const CampoBusqueda({
    required this.alCambiar,
    this.texto = 'Buscar en U market',
    this.compactProgress = 0,
    this.altura,
    this.iconoIzquierda = false,
    this.colorFondo,
    this.sugerenciasAnimadas = false,
    this.trailing,
    super.key,
  });
  final ValueChanged<String> alCambiar;
  final String texto;
  final double compactProgress;
  final double? altura;
  final bool iconoIzquierda;
  final Color? colorFondo;
  final bool sugerenciasAnimadas;
  final Widget? trailing;

  @override
  State<CampoBusqueda> createState() => _CampoBusquedaState();
}

class _CampoBusquedaState extends State<CampoBusqueda> {
  final TextEditingController _controladorTexto = TextEditingController();
  final FocusNode _foco = FocusNode();
  Timer? _rotacion;
  int _fraseActual = 0;

  static const _frases = [
    'Pide y disfruta',
    'Cualquier antojo',
    '¿Algo dulce?',
    '¿O salado?',
    'Ordena fácil',
    'Todo aquí',
    'Pídele a MacIA',
  ];

  @override
  void initState() {
    super.initState();
    _foco.addListener(_actualizarFoco);
    _iniciarRotacion();
  }

  @override
  void didUpdateWidget(covariant CampoBusqueda anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.sugerenciasAnimadas != widget.sugerenciasAnimadas) {
      _rotacion?.cancel();
      _iniciarRotacion();
    }
  }

  void _iniciarRotacion() {
    if (!widget.sugerenciasAnimadas) return;
    _rotacion = Timer.periodic(const Duration(milliseconds: 2500), (_) {
      if (mounted && !_foco.hasFocus && _controladorTexto.text.isEmpty) {
        setState(() => _fraseActual = (_fraseActual + 1) % _frases.length);
      }
    });
  }

  void _actualizarFoco() => setState(() {});

  @override
  void dispose() {
    _rotacion?.cancel();
    _foco.removeListener(_actualizarFoco);
    _foco.dispose();
    _controladorTexto.dispose();
    super.dispose();
  }

  void _alCambiar(String valor) {
    setState(() {});
    widget.alCambiar(valor);
  }

  void _limpiar() {
    _controladorTexto.clear();
    setState(() {});
    widget.alCambiar('');
  }

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final sobreFondoPersonalizado = widget.colorFondo != null;
    final colorTexto = oscuro && !sobreFondoPersonalizado
        ? Color(0xFFE6E1D5)
        : ConfiguracionTema.grafito;
    final radio = widget.altura == null
        ? lerpDouble(28, 22, widget.compactProgress)!
        : widget.altura! / 2;
    final borde = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radio),
      borderSide: BorderSide.none,
    );
    return SizedBox(
      height: widget.altura ?? lerpDouble(54, 44, widget.compactProgress),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          TextField(
            controller: _controladorTexto,
            focusNode: _foco,
            onTapOutside: (_) => _foco.unfocus(),
            onChanged: _alCambiar,
            style: TextStyle(
              color: colorTexto,
              fontSize: lerpDouble(15, 14, widget.compactProgress),
            ),
            decoration: InputDecoration(
              hintText: widget.sugerenciasAnimadas
                  ? (_foco.hasFocus ? '¿De qué tienes deseo hoy?' : null)
                  : widget.texto,
              hintStyle: TextStyle(
                color: oscuro && !sobreFondoPersonalizado
                    ? Color(0xFFE6E1D5).withValues(alpha: .55)
                    : const Color(0xFF969A82),
              ),
              filled: true,
              fillColor:
                  widget.colorFondo ??
                  (oscuro
                      ? ConfiguracionTema.superficieOscuraAlta
                      : ConfiguracionTema.cremaSuperficie),
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: lerpDouble(16, 13, widget.compactProgress)!,
                vertical: widget.altura == null
                    ? lerpDouble(13, 10, widget.compactProgress)!
                    : (widget.altura! - 18) / 2,
              ),
              prefixIcon: widget.iconoIzquierda
                  ? const Icon(
                      Icons.search_rounded,
                      color: ConfiguracionTema.grafito,
                      size: 27,
                    )
                  : null,
              suffixIcon: widget.trailing != null
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_controladorTexto.text.isNotEmpty)
                          IconButton(
                            tooltip: 'Borrar búsqueda',
                            onPressed: _limpiar,
                            icon: const Icon(Icons.close_rounded),
                          ),
                        widget.trailing!,
                      ],
                    )
                  : widget.iconoIzquierda && _controladorTexto.text.isEmpty
                  ? null
                  : _controladorTexto.text.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(5),
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: ConfiguracionTema.primario,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.search_rounded,
                          color: Color(0xFFE6E1D5),
                        ),
                      ),
                    )
                  : IconButton(
                      tooltip: 'Borrar búsqueda',
                      onPressed: _limpiar,
                      icon: Icon(
                        Icons.close_rounded,
                        color: oscuro && !sobreFondoPersonalizado
                            ? const Color(0xFFBBBCA7)
                            : ConfiguracionTema.primario,
                      ),
                    ),
              border: borde,
              enabledBorder: borde,
              focusedBorder: borde,
              disabledBorder: borde,
            ),
          ),
          if (widget.sugerenciasAnimadas &&
              !_foco.hasFocus &&
              _controladorTexto.text.isEmpty)
            Positioned(
              left: widget.iconoIzquierda ? 54 : 16,
              right: widget.trailing == null ? 16 : 76,
              child: IgnorePointer(
                child: ClipRect(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 550),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (actual, anteriores) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [...anteriores, ?actual],
                    ),
                    transitionBuilder: (child, animacion) => AnimatedBuilder(
                      animation: animacion,
                      child: child,
                      builder: (context, child) => ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: 5 * (1 - animacion.value),
                          sigmaY: 5 * (1 - animacion.value),
                        ),
                        child: FadeTransition(
                          opacity: animacion,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, .45),
                              end: Offset.zero,
                            ).animate(animacion),
                            child: child,
                          ),
                        ),
                      ),
                    ),
                    child: Text(
                      _frases[_fraseActual],
                      key: ValueKey(_fraseActual),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF969A82),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
