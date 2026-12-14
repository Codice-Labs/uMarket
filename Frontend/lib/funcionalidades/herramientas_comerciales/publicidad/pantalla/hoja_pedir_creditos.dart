import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../comun/componentes_comerciales.dart';
import '../datos/fuente_publicidad.dart';
import '../logica/errores_publicidad.dart';
import '../modelos/catalogo_publicidad.dart';

/// "Pedir créditos": MacIAs regala créditos virtuales de Publicidad a quien
/// se quedó con pocos. No se cobra nada ni se compra nada, y no tiene que ver
/// con las fichas del casino.
///
/// Es una hoja sencilla: explica la regla, deja pedir con un toque, dice qué
/// pasó (con el saldo nuevo) y, si no se puede pedir ahora, por qué y
/// cuándo vuelve a poderse.
Future<void> mostrarHojaPedirCreditos(
  BuildContext context,
  FuentePublicidad fuente,
) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: context.colorTarjeta(ConfiguracionTema.fondo),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
  ),
  builder: (_) => HojaPedirCreditos(fuente: fuente),
);

enum _Fase { inicio, pidiendo, listo, fallo }

class HojaPedirCreditos extends StatefulWidget {
  const HojaPedirCreditos({required this.fuente, super.key});

  final FuentePublicidad fuente;

  @override
  State<HojaPedirCreditos> createState() => _HojaPedirCreditosState();
}

class _HojaPedirCreditosState extends State<HojaPedirCreditos> {
  var _fase = _Fase.inicio;
  ResultadoRegalo? _resultado;
  FalloPublicidad? _fallo;

  FuentePublicidad get _f => widget.fuente;

  Future<void> _pedir() async {
    if (_fase == _Fase.pidiendo) return;
    setState(() {
      _fase = _Fase.pidiendo;
      _fallo = null;
    });
    try {
      final r = await _f.pedirCreditos();
      if (!mounted) return;
      RetroalimentacionHaptica.exito();
      setState(() {
        _resultado = r;
        _fase = _Fase.listo;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fallo = e is FalloPublicidad
            ? e
            : FalloPublicidad(traducirErrorPublicidad(e));
        _fase = _Fase.fallo;
      });
    }
  }

  /// Por qué no se puede pedir ahora, en una frase.
  String get _motivoNo {
    if (_f.proximoPedido != null) {
      return ProblemaPublicidad.yaPedidoHoy.texto;
    }
    if (_f.saldo >= _f.regaloSaldoMaximo) {
      return 'Todavía tienes créditos para anunciar. Cuando te queden menos '
          'de ${_f.regaloSaldoMaximo}, podrás pedir más.';
    }
    return 'Ahora no se pueden pedir créditos. Intenta más tarde.';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _f,
    builder: (context, _) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.paddingOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.card_giftcard_rounded, color: context.colorTexto),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pedir créditos',
                    style: TextStyle(
                      color: context.colorTexto,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ..._cuerpo(context),
          ],
        ),
      ),
    ),
  );

  List<Widget> _cuerpo(BuildContext context) => switch (_fase) {
    _Fase.listo => _listo(context),
    _Fase.fallo => _fallido(context),
    _ => _inicio(context),
  };

  Widget _texto(BuildContext context, String texto, {bool suave = true}) =>
      Text(
        texto,
        style: TextStyle(
          color: suave ? context.colorTextoSuave : context.colorTexto,
          fontSize: 14,
          height: 1.4,
        ),
      );

  List<Widget> _inicio(BuildContext context) {
    final puede = _f.puedePedirCreditos;
    final pidiendo = _fase == _Fase.pidiendo;
    return [
      _texto(
        context,
        'MacIAs te regala ${_f.regaloCreditos} créditos para que sigas '
        'anunciando. Puedes pedirlos una vez al día, cuando tengas menos de '
        '${_f.regaloSaldoMaximo}.',
      ),
      const SizedBox(height: 6),
      _texto(
        context,
        'Son créditos virtuales de Publicidad: no se cobra nada.',
      ),
      const SizedBox(height: 14),
      PanelComercial(
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Tus créditos ahora',
                style: TextStyle(
                  color: context.colorTextoSuave,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              formatoMiles(_f.saldo),
              style: TextStyle(
                color: context.colorTexto,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (puede)
        BotonPrincipalAncho(
          texto: pidiendo ? 'Pidiendo…' : 'Pedir ${_f.regaloCreditos} créditos',
          icono: pidiendo ? null : Icons.card_giftcard_rounded,
          alTocar: pidiendo ? null : _pedir,
        )
      else ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.schedule_rounded,
              size: 18,
              color: context.colorTextoSuave,
            ),
            const SizedBox(width: 8),
            Expanded(child: _texto(context, _motivoNo, suave: false)),
          ],
        ),
        const SizedBox(height: 14),
        BotonPrincipalAncho(
          texto: 'Entendido',
          alTocar: () => Navigator.of(context).pop(),
        ),
      ],
    ];
  }

  List<Widget> _listo(BuildContext context) {
    final r = _resultado!;
    return [
      Center(
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: colorExito(context).withValues(alpha: .15),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.check_rounded,
            size: 36,
            color: colorExito(context),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        r.repetida
            ? 'Esos créditos ya estaban en tu cuenta.'
            : 'MacIAs te regaló ${r.regalo} créditos.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: context.colorTexto,
          fontSize: 16,
          fontWeight: FontWeight.w900,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Ahora tienes ${formatoMiles(r.saldo)} créditos.'
        '${r.repetida ? ' No se regalaron de nuevo.' : ''}',
        textAlign: TextAlign.center,
        style: TextStyle(color: context.colorTextoSuave, height: 1.4),
      ),
      const SizedBox(height: 4),
      Text(
        'Si los necesitas, vuelve mañana.',
        textAlign: TextAlign.center,
        style: TextStyle(color: context.colorTextoSuave, height: 1.4),
      ),
      const SizedBox(height: 16),
      BotonPrincipalAncho(
        texto: 'Listo',
        alTocar: () => Navigator.of(context).pop(),
      ),
    ];
  }

  List<Widget> _fallido(BuildContext context) {
    final fallo = _fallo!;
    final reintentar = fallo.error.esDeConexion;
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 20,
            color: colorAlerta(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              fallo.mensaje,
              style: TextStyle(
                color: colorAlerta(context),
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (reintentar) ...[
        BotonPrincipalAncho(texto: 'Reintentar', alTocar: _pedir),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ] else
        BotonPrincipalAncho(
          texto: 'Entendido',
          alTocar: () => Navigator.of(context).pop(),
        ),
    ];
  }
}
