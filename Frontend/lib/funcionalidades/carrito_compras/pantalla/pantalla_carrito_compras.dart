import 'package:flutter/material.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

import '../../pedidos/datos/repositorio_pedidos.dart';
import '../diseno/lista_productos_carrito.dart';
import '../logica/controlador_carrito_compras.dart';
import 'pantalla_contactando_vendedor.dart';

/// Carrito del usuario y punto de partida del pedido.
class PantallaCarritoCompras extends StatefulWidget {
  const PantallaCarritoCompras({super.key});
  @override
  State<PantallaCarritoCompras> createState() => _PantallaCarritoComprasState();
}

class _PantallaCarritoComprasState extends State<PantallaCarritoCompras> {
  static const _naranja = ConfiguracionTema.naranjaCoral;
  // Singleton: el carrito se llena desde el catalogo, en otra pantalla.
  final controlador = ControladorCarritoCompras.instancia;
  bool _enviando = false;
  bool _buscandoSolicitud = true;

  @override
  void initState() {
    super.initState();
    _recuperarSolicitudPendiente();
  }

  /// Si el usuario salió de la espera para explorar, entrar al carrito debe
  /// devolverlo a la misma solicitud y no mostrarle un carrito vacío.
  Future<void> _recuperarSolicitudPendiente() async {
    try {
      final pedido = await const RepositorioPedidos()
          .solicitudPendienteComprador();
      if (!mounted) return;
      if (pedido != null) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PantallaContactandoVendedor(pedidoId: pedido.id),
          ),
        );
        return;
      }
    } catch (_) {
      // Si la consulta falla, el carrito sigue siendo util y se muestra.
    }
    if (mounted) setState(() => _buscandoSolicitud = false);
  }

  Future<void> _confirmarPedido() async {
    setState(() => _enviando = true);
    try {
      final pedidoId = await const RepositorioPedidos().crear(
        items: controlador.aItemsDePedido(),
      );

      // El carrito ya cumplio su papel: a partir de aqui manda el pedido.
      controlador.vaciar();
      if (!mounted) return;

      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PantallaContactandoVendedor(pedidoId: pedidoId),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(_mensajeDeError(error)),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Traduce los codigos que lanza `crear_pedido` a algo legible.
  String _mensajeDeError(Object error) {
    final texto = error.toString();
    if (texto.contains('ONBOARDING_INCOMPLETO')) {
      return 'Completa tu perfil antes de pedir.';
    }
    if (texto.contains('STOCK_INSUFICIENTE')) {
      return 'Uno de los productos ya no tiene stock suficiente.';
    }
    if (texto.contains('LOCAL_CERRADO')) {
      return 'El local no está disponible en este momento.';
    }
    if (texto.contains('AUTOCOMPRA_NO_PERMITIDA')) {
      return 'No puedes pedirte productos a ti mismo.';
    }
    if (texto.contains('CARRITO_MULTIPLE_LOCAL')) {
      return 'Haz un pedido por cada local.';
    }
    return 'No se pudo enviar el pedido. Intenta de nuevo.';
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controlador,
    builder: (context, _) => Scaffold(
      backgroundColor: ConfiguracionTema.azulNoche,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                Expanded(
                  flex: 4,
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(108),
                      ),
                    ),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
                          child: Row(
                            children: [
                              Material(
                                color: ConfiguracionTema.azulNoche,
                                shape: const CircleBorder(),
                                child: IconButton(
                                  tooltip: 'Volver',
                                  onPressed: () => Navigator.maybePop(context),
                                  icon: const Icon(
                                    Icons.chevron_left_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const Expanded(
                                child: Text(
                                  'Mi pedido',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 48),
                            ],
                          ),
                        ),
                        Expanded(
                          child: _buscandoSolicitud
                              ? const Center(child: CircularProgressIndicator())
                              : SingleChildScrollView(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    28,
                                    20,
                                    24,
                                  ),
                                  child: ListaProductosCarrito(
                                    controlador: controlador,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                if (!_buscandoSolicitud && !controlador.estaVacio)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Bs ${controlador.total.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                controlador.costoEntrega > 0
                                    ? 'Total · incluye envío'
                                    : 'Total',
                                style: const TextStyle(
                                  color: Color(0xFF999999),
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton(
                          onPressed: _enviando ? null : _confirmarPedido,
                          style: FilledButton.styleFrom(
                            backgroundColor: _naranja,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: const Color(0xFF9B784F),
                            minimumSize: const Size(150, 62),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            _enviando ? 'Enviando...' : 'Contactar vendedor',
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
    ),
  );
}
