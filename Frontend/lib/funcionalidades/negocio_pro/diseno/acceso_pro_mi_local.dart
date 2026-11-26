import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/insignias/insignia_pro.dart';
import '../datos/repositorio_pro.dart';
import '../logica/acceso_pro.dart';
import '../pantalla/pantalla_pro.dart';

/// La entrada a las finanzas en Mi local: quien tiene Pro ve "Mis finanzas
/// PRO", con la marca; quien no, ve [sinPro] (la tarjeta de siempre).
class AccesoProMiLocal extends StatefulWidget {
  const AccesoProMiLocal({
    required this.localId,
    required this.nombreLocal,
    this.sinPro = const SizedBox.shrink(),
    this.consultar,
    super.key,
  });

  final String localId;
  final String nombreLocal;

  /// Lo que se muestra a quien no tiene Pro.
  final Widget sinPro;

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
    // Lo último que se supo: así quien tiene Pro no ve primero la otra
    // tarjeta y después el cambio.
    initialData: widget.consultar == null ? AccesoPro.ultimo : null,
    builder: (context, estado) {
      if (estado.data != true) return widget.sinPro;
      return _Tarjeta(
        alTocar: () => Navigator.of(context).push(
          PantallaPro.ruta(
            localId: widget.localId,
            nombreLocal: widget.nombreLocal,
          ),
        ),
      );
    },
  );
}

/// La misma tarjeta grafito de "Mis finanzas" de Mi local, con la pastilla
/// PRO junto al titulo: eso es lo unico que la distingue.
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Material(
    color: context.segunTema(
      ConfiguracionTema.grafito,
      ConfiguracionTema.superficieOscura,
    ),
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(17, 16, 13, 16),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: ConfiguracionTema.crema.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(
                Icons.insights_rounded,
                color: ConfiguracionTema.salviaClara,
              ),
            ),
            const SizedBox(width: 13),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Mis finanzas',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ConfiguracionTema.crema,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      SizedBox(width: 8),
                      PastillaPro(alto: 17),
                    ],
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Ganancias, inventario e insumos',
                    style: TextStyle(color: Color(0xBFE6E1D5), fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xB3E6E1D5)),
          ],
        ),
      ),
    ),
  );
}
