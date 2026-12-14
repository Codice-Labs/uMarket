import 'package:flutter/material.dart';

import '../../configuracion_aplicacion/configuracion_tema.dart';
import 'comun/componentes_comerciales.dart';
import 'partners/modelos/modelos_partners.dart';
import 'partners/pantalla/pantalla_partners_local.dart';
import 'publicidad/pantalla/pantalla_publicidad.dart';

/// Las dos entradas comerciales de Mi local, debajo de Mis finanzas:
/// Publicidad y Umarket Partners. Nada más: el detalle vive dentro.
class AccesosComercialesMiLocal extends StatelessWidget {
  const AccesosComercialesMiLocal({
    required this.localId,
    required this.nombreLocal,
    super.key,
  });

  final String localId;
  final String nombreLocal;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _Acceso(
          icono: Icons.campaign_rounded,
          titulo: 'Publicidad',
          detalle: 'Tus campañas',
          alTocar: () => Navigator.of(
            context,
          ).push(PantallaPublicidad.ruta(localId: localId)),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: _Acceso(
          icono: Icons.handshake_rounded,
          titulo: 'Partners',
          detalle: 'Contrata estudiantes',
          alTocar: () => Navigator.of(context).push(
            PantallaPartnersLocal.ruta(LocalContratante(localId, nombreLocal)),
          ),
        ),
      ),
    ],
  );
}

class _Acceso extends StatelessWidget {
  const _Acceso({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.alTocar,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => PanelTocable(
    alTocar: alTocar,
    padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
    child: Row(
      children: [
        Icon(icono, color: context.colorTexto, size: 24),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.colorTexto,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                detalle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.colorTextoSuave, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
