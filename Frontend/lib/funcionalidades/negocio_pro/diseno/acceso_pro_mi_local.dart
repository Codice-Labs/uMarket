import 'package:flutter/material.dart';

import '../datos/repositorio_pro.dart';
import '../logica/acceso_pro.dart';
import '../pantalla/pantalla_pro.dart';
import 'marca_pro.dart';

/// La entrada a U market Pro en Mi local. Quien no tiene Pro no ve nada: ni
/// un hueco, ni un candado.
class AccesoProMiLocal extends StatefulWidget {
  const AccesoProMiLocal({
    required this.localId,
    required this.nombreLocal,
    this.consultar,
    super.key,
  });

  final String localId;
  final String nombreLocal;

  /// Para las pruebas: si la cuenta tiene Pro.
  final Future<bool> Function()? consultar;

  @override
  State<AccesoProMiLocal> createState() => _AccesoProMiLocalState();
}

class _AccesoProMiLocalState extends State<AccesoProMiLocal> {
  late final Future<bool> _tienePro =
      (widget.consultar ??
      () => AccesoPro.consultar(fuente: const RepositorioPro()))();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _tienePro,
    builder: (context, estado) {
      if (estado.data != true) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: _Tarjeta(
          alTocar: () => Navigator.of(context).push(
            PantallaPro.ruta(
              localId: widget.localId,
              nombreLocal: widget.nombreLocal,
            ),
          ),
        ),
      );
    },
  );
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Material(
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: Ink(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2B2A29), Color(0xFF474646)],
        ),
      ),
      child: InkWell(
        onTap: alTocar,
        child: Stack(
          children: [
            Positioned(
              right: -30,
              top: -40,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      ColoresPro.oro.withValues(alpha: .3),
                      ColoresPro.oro.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 16, 13, 16),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: ColoresPro.oro.withValues(alpha: .18),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: ColoresPro.oro,
                    ),
                  ),
                  const SizedBox(width: 13),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'U market',
                              style: TextStyle(
                                color: ColoresPro.crema,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(width: 7),
                            InsigniaPro(),
                          ],
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Ganancias, inventario e insumos',
                          style: TextStyle(
                            color: Color(0xBFE6E1D5),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xB3E6E1D5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
