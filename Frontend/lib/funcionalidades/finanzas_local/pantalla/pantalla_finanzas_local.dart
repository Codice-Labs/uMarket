import 'package:flutter/material.dart';

import '../../../elementos_compartidos/estados_aplicacion/indicador_carga.dart';
import '../../../elementos_compartidos/interaccion/retroalimentacion_haptica.dart';
import '../../herramientas_comerciales/finanzas/pestanas_finanzas.dart';
import '../../../elementos_compartidos/estructuras_aplicacion/contenido_centrado.dart';
import '../datos/repositorio_finanzas_local.dart';
import '../modelos/resumen_finanzas.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

class PantallaFinanzasLocal extends StatefulWidget {
  const PantallaFinanzasLocal({required this.localId, super.key});

  final String localId;

  @override
  State<PantallaFinanzasLocal> createState() => _PantallaFinanzasLocalState();
}

class _PantallaFinanzasLocalState extends State<PantallaFinanzasLocal> {
  static const _repositorio = RepositorioFinanzasLocal();
  late Future<ResumenFinanzas> _resumen = _cargar();

  Future<ResumenFinanzas> _cargar() => _repositorio.cargar(widget.localId);

  Future<void> _actualizar() async {
    final nueva = _cargar();
    setState(() => _resumen = nueva);
    await nueva;
  }

  /// Tres pestañas: Resumen (las ventas reales de siempre), Estadísticas e
  /// Inventario (por ahora con datos de ejemplo, y así lo dicen).
  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      backgroundColor: _fondo(context),
      appBar: AppBar(
        backgroundColor: _fondo(context),
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Mis finanzas',
          style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: -.5),
        ),
        bottom: TabBar(
          labelColor: context.colorTexto,
          unselectedLabelColor: context.colorTextoSuave,
          indicatorColor: ConfiguracionTema.naranjaCoral,
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: Colors.transparent,
          labelStyle: const TextStyle(
            fontFamily: 'Nunito',
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
          ),
          tabs: const [
            Tab(text: 'Resumen'),
            Tab(text: 'Estadísticas'),
            Tab(text: 'Inventario'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          _resumenReal(),
          const PestanaEstadisticas(),
          const PestanaInventario(),
        ],
      ),
    ),
  );

  Widget _resumenReal() => FutureBuilder<ResumenFinanzas>(
    future: _resumen,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting &&
          !snapshot.hasData) {
        return const Center(child: IndicadorCarga());
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return _ErrorFinanzas(alReintentar: _actualizar);
      }
      return RefreshIndicator.adaptive(
        onRefresh: _actualizar,
        color: context.colorTexto,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            ContenidoCentrado(
              anchoMaximo: 760,
              child: _ContenidoFinanzas(resumen: snapshot.data!),
            ),
          ],
        ),
      );
    },
  );
}

/// Crema en claro, como siempre; en oscuro, el grafito del tema.
Color _fondo(BuildContext context) =>
    context.segunTema(ConfiguracionTema.crema, ConfiguracionTema.fondoOscuro);

/// Las tarjetas: crema sobre crema en claro (con su borde apenas), y en
/// oscuro un paso mas claras que el fondo.
Color _tarjeta(BuildContext context) => context.segunTema(
  ConfiguracionTema.crema,
  ConfiguracionTema.superficieOscura,
);

/// La tarjeta grafito de arriba y la de visitas; en oscuro, la superficie.
Color _grafito(BuildContext context) => context.segunTema(
  ConfiguracionTema.grafito,
  ConfiguracionTema.superficieOscura,
);

class _ContenidoFinanzas extends StatelessWidget {
  const _ContenidoFinanzas({required this.resumen});

  final ResumenFinanzas resumen;

  String _dinero(double valor) => 'Bs ${valor.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _TarjetaBalance(resumen: resumen),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: _MetricaCompacta(
              icono: Icons.today_rounded,
              etiqueta: 'Ventas de hoy',
              valor: _dinero(resumen.ingresosHoy),
              color: context.colorTexto,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _MetricaCompacta(
              icono: Icons.receipt_long_rounded,
              etiqueta: 'Registradas',
              valor: '${resumen.pedidosCompletados}',
              color: context.colorTextoSuave,
            ),
          ),
        ],
      ),
      const SizedBox(height: 26),
      const _TituloSeccion(
        titulo: 'Lo que mejor funciona',
        subtitulo: 'Productos y momentos destacados',
      ),
      const SizedBox(height: 12),
      _TarjetaProducto(
        emoji: resumen.emojiProductoMasVendido,
        etiqueta: 'Más vendido',
        nombre: resumen.nombreProductoMasVendido,
        detalle: '${resumen.unidadesProductoMasVendido} unidades',
        color: context.colorTexto,
      ),
      const SizedBox(height: 10),
      _TarjetaProducto(
        emoji: resumen.emojiProductoMasVisto,
        etiqueta: 'Más visto',
        nombre: resumen.nombreProductoMasVisto,
        detalle: '${resumen.vistasProductoMasVisto} vistas',
        color: context.colorTextoSuave,
      ),
      const SizedBox(height: 18),
      // Lo secundario espera aquí: el resumen se lee de un vistazo.
      _MasDetalles(
        children: [
          const _TituloSeccion(
            titulo: 'Últimos 7 días',
            subtitulo: 'Pedidos y ventas rápidas',
          ),
          const SizedBox(height: 12),
          _GraficoSemanal(datos: resumen.ventasSemana),
          const SizedBox(height: 22),
          _CuadriculaRendimiento(resumen: resumen),
          const SizedBox(height: 26),
          const _TituloSeccion(
            titulo: 'Visibilidad',
            subtitulo: 'Cómo están descubriendo tu local',
          ),
          const SizedBox(height: 12),
          _TarjetaVisitas(resumen: resumen),
        ],
      ),
    ],
  );
}

/// "Ver más de tus ventas": se abre hacia abajo con el detalle.
class _MasDetalles extends StatefulWidget {
  const _MasDetalles({required this.children});

  final List<Widget> children;

  @override
  State<_MasDetalles> createState() => _MasDetallesState();
}

class _MasDetallesState extends State<_MasDetalles> {
  bool _abierto = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextButton.icon(
        onPressed: () {
          RetroalimentacionHaptica.seleccion();
          setState(() => _abierto = !_abierto);
        },
        style: TextButton.styleFrom(foregroundColor: context.colorTexto),
        icon: AnimatedRotation(
          turns: _abierto ? .5 : 0,
          duration: const Duration(milliseconds: 220),
          child: const Icon(Icons.expand_more_rounded),
        ),
        label: Text(
          _abierto ? 'Ver menos' : 'Ver más de tus ventas',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _abierto
            ? Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.children,
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
    ],
  );
}

class _TarjetaBalance extends StatelessWidget {
  const _TarjetaBalance({required this.resumen});

  final ResumenFinanzas resumen;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: _grafito(context),
      borderRadius: BorderRadius.circular(28),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33474646),
          blurRadius: 24,
          offset: Offset(0, 12),
        ),
      ],
    ),
    child: Stack(
      children: [
        const Positioned(
          right: -28,
          top: -42,
          child: _CirculoDecorativo(tamanio: 126, color: Color(0x22969A82)),
        ),
        const Positioned(
          right: 30,
          bottom: -46,
          child: _CirculoDecorativo(tamanio: 92, color: Color(0x22E6E1D5)),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'INGRESOS TOTALES',
                    style: TextStyle(
                      color: Color(0xBFE6E1D5),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Color(0xFFE6E1D5).withValues(alpha: .14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.trending_up_rounded,
                    color: Color(0xFFE6E1D5),
                    size: 22,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'Bs ${resumen.ingresosTotales.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: Color(0xFFE6E1D5),
                  fontSize: 38,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.5,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Pedidos y ventas rápidas · ${resumen.pedidosCompletados} ventas',
              style: const TextStyle(color: Color(0xBFE6E1D5), fontSize: 12.5),
            ),
          ],
        ),
      ],
    ),
  );
}

class _CirculoDecorativo extends StatelessWidget {
  const _CirculoDecorativo({required this.tamanio, required this.color});
  final double tamanio;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: tamanio,
    height: tamanio,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _MetricaCompacta extends StatelessWidget {
  const _MetricaCompacta({
    required this.icono,
    required this.etiqueta,
    required this.valor,
    required this.color,
  });

  final IconData icono;
  final String etiqueta;
  final String valor;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _tarjeta(context),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0x0D474646)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, color: color, size: 23),
        const SizedBox(height: 14),
        Text(
          valor,
          maxLines: 1,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
        ),
        const SizedBox(height: 3),
        Text(
          etiqueta,
          style: TextStyle(color: context.colorTextoSuave, fontSize: 11.5),
        ),
      ],
    ),
  );
}

class _TituloSeccion extends StatelessWidget {
  const _TituloSeccion({required this.titulo, required this.subtitulo});
  final String titulo;
  final String subtitulo;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        titulo,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w900,
          letterSpacing: -.5,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        subtitulo,
        style: TextStyle(color: context.colorTextoSuave, fontSize: 12.5),
      ),
    ],
  );
}

class _GraficoSemanal extends StatelessWidget {
  const _GraficoSemanal({required this.datos});
  final List<PuntoVentaDiaria> datos;

  static const _dias = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context) {
    final maximo = datos.fold<double>(
      0,
      (m, d) => d.ingresos > m ? d.ingresos : m,
    );
    return Container(
      height: 210,
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 14),
      decoration: BoxDecoration(
        color: _tarjeta(context),
        borderRadius: BorderRadius.circular(24),
      ),
      child: datos.isEmpty
          ? const Center(child: Text('Aún no hay ventas para mostrar'))
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final punto in datos)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (punto.ingresos > 0)
                            Text(
                              punto.ingresos.toStringAsFixed(0),
                              style: TextStyle(
                                color: context.colorTexto,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          const SizedBox(height: 5),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 500),
                            height: maximo == 0
                                ? 8
                                : 112 * (punto.ingresos / maximo).clamp(.07, 1),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  context.colorTexto,
                                  context.segunTema(
                                    ConfiguracionTema.salviaClara,
                                    const Color(0xFF6B70A8),
                                  ),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          const SizedBox(height: 9),
                          Text(
                            _dias[punto.fecha.weekday - 1],
                            style: TextStyle(
                              color: context.colorTextoSuave,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _TarjetaProducto extends StatelessWidget {
  const _TarjetaProducto({
    required this.emoji,
    required this.etiqueta,
    required this.nombre,
    required this.detalle,
    required this.color,
  });
  final String emoji;
  final String etiqueta;
  final String nombre;
  final String detalle;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: _tarjeta(context),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Row(
      children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .11),
            borderRadius: BorderRadius.circular(17),
          ),
          child: Text(emoji, style: const TextStyle(fontSize: 25)),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etiqueta.toUpperCase(),
                style: TextStyle(
                  color: color,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .8,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                nombre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          detalle,
          style: TextStyle(
            color: context.colorTextoSuave,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _CuadriculaRendimiento extends StatelessWidget {
  const _CuadriculaRendimiento({required this.resumen});
  final ResumenFinanzas resumen;

  String _fecha(DateTime? fecha) => fecha == null
      ? 'Sin datos'
      : '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}';

  String _mes(String? valor) {
    if (valor == null) return 'Sin datos';
    const meses = [
      'Enero',
      'Febrero',
      'Marzo',
      'Abril',
      'Mayo',
      'Junio',
      'Julio',
      'Agosto',
      'Septiembre',
      'Octubre',
      'Noviembre',
      'Diciembre',
    ];
    final partes = valor.split('-');
    final numero = int.tryParse(partes.last) ?? 0;
    return numero > 0 && numero <= 12 ? meses[numero - 1] : valor;
  }

  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: 2,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 10,
    crossAxisSpacing: 10,
    childAspectRatio: 1.42,
    children: [
      _DatoRendimiento(
        icono: Icons.calendar_month_rounded,
        etiqueta: 'Mejor día',
        valor: _fecha(resumen.mejorDia),
        detalle: 'Bs ${resumen.ingresosMejorDia.toStringAsFixed(0)}',
      ),
      _DatoRendimiento(
        icono: Icons.schedule_rounded,
        etiqueta: 'Mejor hora',
        valor: resumen.mejorHora == null
            ? 'Sin datos'
            : '${resumen.mejorHora.toString().padLeft(2, '0')}:00',
        detalle: 'Mayor ingreso',
      ),
      _DatoRendimiento(
        icono: Icons.date_range_rounded,
        etiqueta: 'Mejor mes',
        valor: _mes(resumen.mejorMes),
        detalle: 'Récord mensual',
      ),
      _DatoRendimiento(
        icono: Icons.south_east_rounded,
        etiqueta: 'Día más bajo',
        valor: _fecha(resumen.diaMasBajo),
        detalle: 'Bs ${resumen.ingresosDiaMasBajo.toStringAsFixed(0)}',
      ),
    ],
  );
}

class _DatoRendimiento extends StatelessWidget {
  const _DatoRendimiento({
    required this.icono,
    required this.etiqueta,
    required this.valor,
    required this.detalle,
  });
  final IconData icono;
  final String etiqueta;
  final String valor;
  final String detalle;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: _tarjeta(context),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(icono, color: context.colorTexto, size: 18),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                etiqueta,
                maxLines: 1,
                style: TextStyle(
                  color: context.colorTextoSuave,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        Text(
          valor,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
        ),
        Text(
          detalle,
          style: TextStyle(
            color: context.segunTema(
              ConfiguracionTema.salvia,
              ConfiguracionTema.textoSecundarioOscuro,
            ),
            fontSize: 10,
          ),
        ),
      ],
    ),
  );
}

class _TarjetaVisitas extends StatelessWidget {
  const _TarjetaVisitas({required this.resumen});
  final ResumenFinanzas resumen;

  @override
  Widget build(BuildContext context) {
    final fecha = resumen.diaMasVisitas;
    final fechaTexto = fecha == null
        ? 'Todavía sin historial diario'
        : '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')} · ${resumen.visitasMejorDia} visitas';
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _grafito(context),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              color: Color(0x22848381),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.visibility_rounded,
              color: Color(0xFFBBBCA7),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${resumen.visitasTotales} visitas totales',
                  style: const TextStyle(
                    color: Color(0xFFE6E1D5),
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Mejor día: $fechaTexto',
                  style: const TextStyle(
                    color: Color(0xAFE6E1D5),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorFinanzas extends StatelessWidget {
  const _ErrorFinanzas({required this.alReintentar});
  final Future<void> Function() alReintentar;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.query_stats_rounded, size: 48, color: context.colorTexto),
          const SizedBox(height: 14),
          const Text('No pudimos cargar tus finanzas.'),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: alReintentar,
            child: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );
}
