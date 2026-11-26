import 'package:flutter/material.dart';

import '../datos/repositorio_pro.dart';
import '../diseno/hojas_pro.dart';
import '../diseno/marca_pro.dart';
import 'pestana_ganancias_pro.dart';
import 'pestana_insumos_pro.dart';
import 'pestana_inventario_pro.dart';

/// U market Pro: ganancias, inventario e insumos de un local.
///
/// Hoy solo la ven los creadores (ver AccesoPro). Igual, cada dato pasa por
/// funciones de la base que exigen Pro y ser dueño del local: esta pantalla no
/// decide nada sola.
class PantallaPro extends StatefulWidget {
  const PantallaPro({
    required this.localId,
    required this.nombreLocal,
    this.fuente = const RepositorioPro(),
    this.pestanaInicial = 0,
    super.key,
  });

  final String localId;
  final String nombreLocal;
  final FuenteDatosPro fuente;
  final int pestanaInicial;

  static Route<void> ruta({
    required String localId,
    required String nombreLocal,
  }) => MaterialPageRoute<void>(
    builder: (_) => PantallaPro(localId: localId, nombreLocal: nombreLocal),
  );

  @override
  State<PantallaPro> createState() => _PantallaProState();
}

class _PantallaProState extends State<PantallaPro> {
  /// Sube cada vez que algo cambia: las tres pestañas se recargan.
  final _version = ValueNotifier<int>(0);

  @override
  void dispose() {
    _version.dispose();
    super.dispose();
  }

  void _algoCambio() => _version.value++;

  Future<void> _venderEnMano(BuildContext context) async {
    final mensajero = ScaffoldMessenger.of(context);
    final anotado = await mostrarHojaVentaEnManoPro(
      context,
      widget.fuente,
      widget.localId,
    );
    if (anotado == null) return;
    mensajero.showSnackBar(SnackBar(content: Text('Anotado: $anotado')));
    _algoCambio();
  }

  @override
  Widget build(BuildContext context) {
    final colores = ColoresPro.of(context);
    return DefaultTabController(
      length: 3,
      initialIndex: widget.pestanaInicial,
      child: Scaffold(
        appBar: AppBar(
          surfaceTintColor: Colors.transparent,
          toolbarHeight: 64,
          title: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Lo unico que distingue a Pro: la pastilla junto al titulo.
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Mis finanzas',
                    style: TextStyle(
                      color: colores.texto,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const InsigniaPro(compacta: true),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                widget.nombreLocal,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colores.textoSuave,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          // Las mismas pestañas en pildora de Mis pedidos.
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(60),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicator: BoxDecoration(
                    color: colores.tarjetaAlta,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 18),
                  labelColor: colores.texto,
                  unselectedLabelColor: colores.texto,
                  labelStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                  tabs: const [
                    Tab(height: 44, text: 'Ganancias'),
                    Tab(height: 44, text: 'Inventario'),
                    Tab(height: 44, text: 'Insumos'),
                  ],
                ),
              ),
            ),
          ),
        ),
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton.extended(
            onPressed: () => _venderEnMano(context),
            backgroundColor: colores.principal,
            foregroundColor: colores.sobrePrincipal,
            elevation: 3,
            // El tema de la app hace redondos los botones flotantes; este
            // lleva texto y tiene que ser una pastilla.
            shape: const StadiumBorder(),
            icon: const Icon(Icons.point_of_sale_rounded),
            label: const Text(
              'Vendí en mano',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ),
        body: TabBarView(
          children: [
            PestanaGananciasPro(
              fuente: widget.fuente,
              localId: widget.localId,
              nombreLocal: widget.nombreLocal,
              version: _version,
            ),
            PestanaInventarioPro(
              fuente: widget.fuente,
              localId: widget.localId,
              version: _version,
              alCambiar: _algoCambio,
            ),
            PestanaInsumosPro(
              fuente: widget.fuente,
              localId: widget.localId,
              version: _version,
              alCambiar: _algoCambio,
            ),
          ],
        ),
      ),
    );
  }
}
