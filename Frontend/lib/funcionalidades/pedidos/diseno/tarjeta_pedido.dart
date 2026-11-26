import 'package:flutter/material.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/insignias/insignia_egresado.dart';
import '../../../elementos_compartidos/imagenes/foto_red.dart';
import '../../../elementos_compartidos/imagenes/foto_producto.dart';

import '../modelos/pedido.dart';
import 'colores_pedidos.dart';

/// Pedido presentado como historial visual: marca, estado, productos y total.
class TarjetaPedido extends StatelessWidget {
  const TarjetaPedido({
    required this.pedido,
    required this.soyVendedor,
    required this.alAbrir,
    this.alRepetir,
    this.repitiendo = false,
    this.mensajesSinLeer = 0,
    super.key,
  });

  final Pedido pedido;
  final bool soyVendedor;
  final VoidCallback alAbrir;
  final VoidCallback? alRepetir;
  final bool repitiendo;
  final int mensajesSinLeer;

  String get _fecha {
    const dias = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
    const meses = [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ];
    final fecha = pedido.resueltoEn?.toLocal() ?? pedido.creadoEn.toLocal();
    return '${dias[fecha.weekday - 1]} ${fecha.day} de ${meses[fecha.month - 1]}';
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: 'Abrir pedido de ${pedido.nombreLocal}',
          child: InkWell(
            onTap: alAbrir,
            borderRadius: BorderRadius.circular(22),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _ImagenPedido(
                        url: pedido.localLogoUrl,
                        emoji: pedido.emojiLocal,
                        tamanio: 72,
                        radio: 18,
                        esLogo: true,
                      ),
                      if (mensajesSinLeer > 0)
                        Positioned(
                          right: -6,
                          top: -6,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 24),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE93636),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: context.colorFondo,
                                width: 2,
                              ),
                            ),
                            child: Text(
                              '$mensajesSinLeer',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 5,
                          children: [
                            Text(
                              pedido.etiquetaPara(soyVendedor: soyVendedor),
                              style: TextStyle(
                                color: context.colorEstadoPedido(pedido.estado),
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              _fecha,
                              style: TextStyle(
                                color: context.fechaPedidos,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        NombreConInsignia(
                          soyVendedor
                              ? pedido.nombreComprador
                              : pedido.nombreLocal,
                          egresado: soyVendedor && pedido.compradorEgresado,
                          maxLines: soyVendedor ? null : 2,
                          estilo: TextStyle(
                            color: context.tintaPedidos,
                            fontSize: 18,
                            height: 1.14,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          pedido.items
                              .map(
                                (item) => item.cantidad > 1
                                    ? '${item.cantidad}× ${item.nombreConVariante}'
                                    : item.nombreConVariante,
                              )
                              .join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.tintaSuavePedidos,
                            fontSize: 13,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Bs ${pedido.total.toStringAsFixed(0)}',
                    style: TextStyle(
                      color: context.tintaPedidos,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (pedido.items.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            // El alto sale del ancho de cada miniatura y su proporcion.
            height: 70 / proporcionFotoProducto,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: pedido.items.length.clamp(0, 4),
              separatorBuilder: (_, _) => const SizedBox(width: 9),
              itemBuilder: (context, indice) {
                final item = pedido.items[indice];
                return _ImagenPedido(
                  url: item.imagenUrl,
                  emoji: item.emoji,
                  tamanio: 70,
                  radio: 17,
                );
              },
            ),
          ),
        ],
        if (alRepetir != null) ...[
          const SizedBox(height: 16),
          SizedBox(
            height: 58,
            child: FilledButton.icon(
              onPressed: repitiendo ? null : alRepetir,
              style: FilledButton.styleFrom(
                elevation: 0,
                backgroundColor: context.botonPedidos,
                disabledBackgroundColor: context.botonPedidos,
                foregroundColor: context.tintaPedidos,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
              ),
              icon: repitiendo
                  ? SizedBox(
                      width: 19,
                      height: 19,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.tintaPedidos,
                      ),
                    )
                  : const Icon(Icons.replay_rounded, size: 24),
              label: Text(
                repitiendo ? 'Preparando pedido…' : 'Repetir',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 22),
        Divider(height: 1, color: context.lineaPedidos),
      ],
    ),
  );
}

class _ImagenPedido extends StatelessWidget {
  const _ImagenPedido({
    required this.url,
    required this.emoji,
    required this.tamanio,
    required this.radio,
    this.esLogo = false,
  });

  final String? url;
  final String emoji;
  final double tamanio;
  final double radio;

  /// El logotipo del local si es cuadrado; una foto de producto, no.
  final bool esLogo;

  @override
  Widget build(BuildContext context) {
    final reemplazo = ColoredBox(
      color: context.rellenoPedidos,
      child: Center(
        child: Text(emoji, style: TextStyle(fontSize: tamanio * .42)),
      ),
    );
    return Container(
      width: tamanio,
      // Cuadrada recortaba los lados de una foto apaisada: el producto del
      // pedido no se parecia al que se habia visto en el catalogo.
      height: esLogo ? tamanio : null,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.rellenoPedidos,
        borderRadius: BorderRadius.circular(radio),
        border: Border.all(color: context.bordePedidos),
      ),
      child: esLogo
          ? (url == null
                ? reemplazo
                : FotoRed(
                    url: url!,
                    anchoVisible: tamanio,
                    alFallar: reemplazo,
                  ))
          : FotoProducto(url: url, anchoVisible: tamanio, alFallar: reemplazo),
    );
  }
}
