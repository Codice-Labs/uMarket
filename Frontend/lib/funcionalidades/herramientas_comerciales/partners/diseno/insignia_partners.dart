import 'package:flutter/material.dart';

import '../../../../configuracion_aplicacion/configuracion_tema.dart';
import '../datos/registro_partners.dart';
import '../partners_compartido.dart';

/// La marca de un local que trabaja con un Partner. No dibuja nada si no
/// tiene una colaboración vigente.
///
/// Compacta (un ícono) en tarjetas y productos; con texto en el perfil del
/// local. Al tocarla explica qué significa, en dos líneas.
class InsigniaPartners extends StatelessWidget {
  const InsigniaPartners({
    required this.localId,
    this.compacta = true,
    this.sobreFoto = false,
    this.registro,
    super.key,
  });

  final String? localId;
  final bool compacta;

  /// Encima de una imagen: fondo oscuro translúcido.
  final bool sobreFoto;
  final RegistroPartners? registro;

  @override
  Widget build(BuildContext context) {
    final id = localId;
    if (id == null) return const SizedBox.shrink();
    final r = registro ?? PartnersCompartido.registro;
    return ListenableBuilder(
      listenable: r,
      builder: (context, _) {
        if (!r.tienePartner(id)) return const SizedBox.shrink();
        final oscuro = Theme.of(context).brightness == Brightness.dark;
        final tinta = sobreFoto
            ? Colors.white
            : (oscuro
                  ? ConfiguracionTema.salviaClara
                  : ConfiguracionTema.azulNoche);
        final fondo = sobreFoto
            ? ConfiguracionTema.grafito.withValues(alpha: .62)
            : tinta.withValues(alpha: .1);
        return Semantics(
          button: true,
          label: 'Trabaja con Umarket Partners',
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _explicar(context),
            child: Padding(
              // Área táctil cómoda sin agrandar el dibujo.
              padding: const EdgeInsets.all(4),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compacta ? 5 : 9,
                  vertical: compacta ? 5 : 4,
                ),
                decoration: BoxDecoration(
                  color: fondo,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.handshake_rounded, size: 13, color: tinta),
                    if (!compacta) ...[
                      const SizedBox(width: 5),
                      Text(
                        'Partners',
                        style: TextStyle(
                          color: tinta,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static Future<void> _explicar(BuildContext context) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.handshake_rounded,
                      color: context.colorTexto,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Umarket Partners',
                      style: TextStyle(
                        color: context.colorTexto,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Este negocio cuenta con un estudiante que le ayuda a '
                  'vender. La marca, los productos, las ventas y los '
                  'seguidores siguen siendo del negocio.',
                  style: TextStyle(
                    color: context.colorTextoSuave,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
