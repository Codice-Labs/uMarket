/// Lo que muestra U market Pro: ganancias, productos con su costo, insumos y
/// sugerencias de cuánto preparar. Se arman desde el JSON de las funciones
/// `pro_*` de la base (ver 20261125120100_u_market_pro.sql).
library;

double _numero(Object? valor) => (valor as num?)?.toDouble() ?? 0;

double? _numeroONulo(Object? valor) => (valor as num?)?.toDouble();

int _entero(Object? valor) => (valor as num?)?.toInt() ?? 0;

int? _enteroONulo(Object? valor) => (valor as num?)?.toInt();

List<Map<String, dynamic>> _lista(Object? valor) =>
    ((valor as List?) ?? const [])
        .map((fila) => (fila as Map).cast<String, dynamic>())
        .toList();

/// Bs con dos decimales, como en el resto de la app.
String bs(double valor) => 'Bs ${valor.toStringAsFixed(2)}';

/// Una cantidad sin ceros de más: 2 → "2", 0.5 → "0.5", 1.25 → "1.25".
String formatearCantidad(double valor) {
  final texto = valor.toStringAsFixed(3);
  final sinCeros = texto.replaceFirst(RegExp(r'0+$'), '');
  return sinCeros.endsWith('.')
      ? sinCeros.substring(0, sinCeros.length - 1)
      : sinCeros;
}

/// "2 kg", "1 unidad", "24 unidades".
String conUnidad(double cantidad, String unidad) =>
    '${formatearCantidad(cantidad)} '
    '${unidad == 'unidad' && cantidad != 1 ? 'unidades' : unidad}';

/// Un porcentaje entero: 0.4231 → "42 %".
String porcentaje(double fraccion) => '${(fraccion * 100).round()} %';

const nombresDias = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

const iniciales = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

/// De cuándo a cuándo mira el resumen.
enum PeriodoPro {
  hoy('Hoy'),
  semana('7 días'),
  mes('30 días'),
  seisMeses('6 meses'),
  todo('Todo');

  const PeriodoPro(this.etiqueta);

  final String etiqueta;

  /// Desde el inicio del primer día hasta un minuto después de ahora (lo
  /// que se vendió recién también cuenta).
  ({DateTime desde, DateTime hasta}) rango(DateTime ahora) {
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final desde = switch (this) {
      PeriodoPro.hoy => hoy,
      PeriodoPro.semana => hoy.subtract(const Duration(days: 6)),
      PeriodoPro.mes => hoy.subtract(const Duration(days: 29)),
      PeriodoPro.seisMeses => DateTime(ahora.year, ahora.month - 6, ahora.day),
      PeriodoPro.todo => DateTime(2025),
    };
    return (desde: desde, hasta: ahora.add(const Duration(minutes: 1)));
  }

  /// Contra el periodo anterior del mismo largo; "Todo" no tiene anterior.
  bool get comparaConAnterior => this != PeriodoPro.todo;
}

class TotalesPro {
  const TotalesPro({
    required this.ingresos,
    required this.ingresosSinCosto,
    required this.costo,
    required this.ganancia,
    required this.ventas,
    required this.unidades,
    required this.costosEstimados,
  });

  factory TotalesPro.desdeJson(Map<String, dynamic> json) => TotalesPro(
    ingresos: _numero(json['ingresos']),
    ingresosSinCosto: _numero(json['ingresos_sin_costo']),
    costo: _numero(json['costo']),
    ganancia: _numero(json['ganancia']),
    ventas: _entero(json['ventas']),
    unidades: _entero(json['unidades']),
    costosEstimados: json['costos_estimados'] == true,
  );

  final double ingresos;

  /// Lo vendido de productos sin costo anotado: no entra en la ganancia.
  final double ingresosSinCosto;
  final double costo;
  final double ganancia;
  final int ventas;
  final int unidades;

  /// Hay ventas de antes de anotar el costo, calculadas con el costo de hoy.
  final bool costosEstimados;

  double get ingresosConCosto => ingresos - ingresosSinCosto;

  double? get margen =>
      ingresosConCosto > 0 ? ganancia / ingresosConCosto : null;

  double get ticketPromedio => ventas > 0 ? ingresos / ventas : 0;
}

class AnteriorPro {
  const AnteriorPro({
    required this.ingresos,
    required this.ganancia,
    required this.ventas,
  });

  factory AnteriorPro.desdeJson(Map<String, dynamic> json) => AnteriorPro(
    ingresos: _numero(json['ingresos']),
    ganancia: _numero(json['ganancia']),
    ventas: _entero(json['ventas']),
  );

  final double ingresos;
  final double ganancia;
  final int ventas;
}

class DiaPro {
  const DiaPro({
    required this.fecha,
    required this.ingresos,
    required this.ganancia,
  });

  final DateTime fecha;
  final double ingresos;
  final double ganancia;
}

/// Lo vendido un día de la semana (1 = lunes) a una hora.
class CeldaHoraPro {
  const CeldaHoraPro({
    required this.dia,
    required this.hora,
    required this.ingresos,
    required this.ventas,
  });

  final int dia;
  final int hora;
  final double ingresos;
  final int ventas;
}

class ProductoGananciaPro {
  const ProductoGananciaPro({
    required this.id,
    required this.nombre,
    required this.emoji,
    required this.unidades,
    required this.ingresos,
    required this.costo,
    required this.ganancia,
    required this.conCosto,
  });

  factory ProductoGananciaPro.desdeJson(Map<String, dynamic> json) =>
      ProductoGananciaPro(
        id: json['id'] as String?,
        nombre: (json['nombre'] as String?) ?? 'Producto',
        emoji: (json['emoji'] as String?) ?? '🛍️',
        unidades: _entero(json['unidades']),
        ingresos: _numero(json['ingresos']),
        costo: _numeroONulo(json['costo']),
        ganancia: _numeroONulo(json['ganancia']),
        conCosto: json['con_costo'] == true,
      );

  final String? id;
  final String nombre;
  final String emoji;
  final int unidades;
  final double ingresos;
  final double? costo;

  /// Nula si alguna venta no tenía costo: no se inventa.
  final double? ganancia;
  final bool conCosto;

  double? get margen =>
      ganancia != null && ingresos > 0 ? ganancia! / ingresos : null;
}

class ResumenPro {
  const ResumenPro({
    required this.totales,
    required this.anterior,
    required this.dias,
    required this.celdas,
    required this.productos,
    required this.ingresosPedidos,
    required this.ingresosEnMano,
  });

  factory ResumenPro.desdeJson(Map<String, dynamic> json) {
    final canal = ((json['por_canal'] as Map?) ?? const {})
        .cast<String, dynamic>();
    return ResumenPro(
      totales: TotalesPro.desdeJson(
        ((json['totales'] as Map?) ?? const {}).cast<String, dynamic>(),
      ),
      anterior: AnteriorPro.desdeJson(
        ((json['anterior'] as Map?) ?? const {}).cast<String, dynamic>(),
      ),
      dias: [
        for (final fila in _lista(json['por_dia']))
          DiaPro(
            fecha: DateTime.parse(fila['fecha'] as String),
            ingresos: _numero(fila['ingresos']),
            ganancia: _numero(fila['ganancia']),
          ),
      ],
      celdas: [
        for (final fila in _lista(json['por_hora']))
          CeldaHoraPro(
            dia: _entero(fila['dia']),
            hora: _entero(fila['hora']),
            ingresos: _numero(fila['ingresos']),
            ventas: _entero(fila['ventas']),
          ),
      ],
      productos: [
        for (final fila in _lista(json['por_producto']))
          ProductoGananciaPro.desdeJson(fila),
      ],
      ingresosPedidos: _numero(canal['pedidos']),
      ingresosEnMano: _numero(canal['en_mano']),
    );
  }

  final TotalesPro totales;
  final AnteriorPro anterior;

  /// Solo los días con ventas; [diasCompletos] rellena los demás.
  final List<DiaPro> dias;
  final List<CeldaHoraPro> celdas;
  final List<ProductoGananciaPro> productos;
  final double ingresosPedidos;
  final double ingresosEnMano;

  bool get vacio => totales.ventas == 0 && totales.ingresos == 0;

  /// Un día por fecha entre [desde] y [hasta], con cero donde no se vendió.
  List<DiaPro> diasCompletos(DateTime desde, DateTime hasta) {
    final porFecha = {for (final dia in dias) _clave(dia.fecha): dia};
    final resultado = <DiaPro>[];
    var cursor = DateTime(desde.year, desde.month, desde.day);
    final fin = DateTime(hasta.year, hasta.month, hasta.day);
    while (!cursor.isAfter(fin)) {
      resultado.add(
        porFecha[_clave(cursor)] ??
            DiaPro(fecha: cursor, ingresos: 0, ganancia: 0),
      );
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
    }
    return resultado;
  }

  /// El día de la semana y la hora en que más se vende.
  CeldaHoraPro? get mejorMomento {
    if (celdas.isEmpty) return null;
    return celdas.reduce((a, b) => b.ingresos > a.ingresos ? b : a);
  }

  static String _clave(DateTime fecha) =>
      '${fecha.year}-${fecha.month}-${fecha.day}';
}

class ItemRecetaPro {
  const ItemRecetaPro({
    required this.insumoId,
    required this.nombre,
    required this.unidad,
    required this.cantidad,
    required this.disponible,
    required this.costoPorUnidad,
  });

  factory ItemRecetaPro.desdeJson(Map<String, dynamic> json) => ItemRecetaPro(
    insumoId: json['insumo_id'] as String,
    nombre: (json['nombre'] as String?) ?? 'Insumo',
    unidad: (json['unidad'] as String?) ?? 'unidad',
    cantidad: _numero(json['cantidad']),
    disponible: _numero(json['disponible']),
    costoPorUnidad: _numero(json['costo_por_unidad']),
  );

  final String insumoId;
  final String nombre;
  final String unidad;

  /// Lo que lleva una tanda.
  final double cantidad;
  final double disponible;
  final double costoPorUnidad;

  double get costo => cantidad * costoPorUnidad;
}

class VariantePro {
  const VariantePro({required this.nombre, required this.precio});

  final String nombre;
  final double precio;
}

class ProductoPro {
  const ProductoPro({
    required this.id,
    required this.nombre,
    required this.emoji,
    required this.precio,
    required this.stock,
    required this.visible,
    required this.costoManual,
    required this.costo,
    required this.minimo,
    required this.rinde,
    required this.receta,
    required this.tandasPosibles,
    required this.variantes,
  });

  factory ProductoPro.desdeJson(Map<String, dynamic> json) => ProductoPro(
    id: json['id'] as String,
    nombre: (json['nombre'] as String?) ?? 'Producto',
    emoji: (json['emoji'] as String?) ?? '🛍️',
    precio: _numero(json['precio']),
    stock: _entero(json['stock']),
    visible: json['visible'] != false,
    costoManual: _numeroONulo(json['costo_manual']),
    costo: _numeroONulo(json['costo']),
    minimo: _enteroONulo(json['minimo']),
    rinde: _enteroONulo(json['rinde']),
    receta: [
      for (final fila in _lista(json['receta'])) ItemRecetaPro.desdeJson(fila),
    ],
    tandasPosibles: _enteroONulo(json['tandas_posibles']),
    variantes: [
      for (final fila in _lista(json['variantes']))
        VariantePro(
          nombre: (fila['nombre'] as String?) ?? '',
          precio: _numero(fila['precio']),
        ),
    ],
  );

  final String id;
  final String nombre;
  final String emoji;
  final double precio;
  final int stock;
  final bool visible;

  /// Lo anotado a mano. Si hay receta, el costo sale de la receta.
  final double? costoManual;

  /// El que vale: el de la receta si hay, si no el manual.
  final double? costo;
  final int? minimo;

  /// Cuántas unidades rinde una tanda de la receta.
  final int? rinde;
  final List<ItemRecetaPro> receta;
  final int? tandasPosibles;
  final List<VariantePro> variantes;

  bool get tieneReceta => receta.isNotEmpty && rinde != null;

  bool get stockBajo => minimo != null && stock <= minimo!;

  double? get ganancia => costo == null ? null : precio - costo!;

  double? get margen =>
      costo != null && precio > 0 ? (precio - costo!) / precio : null;

  double get costoTanda => receta.fold(0, (suma, item) => suma + item.costo);
}

class InsumoPro {
  const InsumoPro({
    required this.id,
    required this.nombre,
    required this.unidad,
    required this.cantidad,
    required this.costoPorUnidad,
    required this.minimo,
    required this.usadoEn,
  });

  factory InsumoPro.desdeJson(Map<String, dynamic> json) => InsumoPro(
    id: json['id'] as String,
    nombre: (json['nombre'] as String?) ?? 'Insumo',
    unidad: (json['unidad'] as String?) ?? 'unidad',
    cantidad: _numero(json['cantidad']),
    costoPorUnidad: _numero(json['costo_por_unidad']),
    minimo: _numeroONulo(json['minimo']),
    usadoEn: [
      for (final nombre in (json['usado_en'] as List?) ?? const []) '$nombre',
    ],
  );

  final String id;
  final String nombre;

  /// kg, g, l, ml o unidad.
  final String unidad;
  final double cantidad;
  final double costoPorUnidad;
  final double? minimo;
  final List<String> usadoEn;

  bool get bajo => minimo != null && cantidad <= minimo!;

  /// Lo que vale lo que hay guardado.
  double get valor => cantidad * costoPorUnidad;

  String get cantidadConUnidad => conUnidad(cantidad, unidad);
}

/// Las unidades que se ofrecen al crear un insumo, en el orden en que más se
/// usan en una cocina chica.
const unidadesInsumo = ['kg', 'g', 'unidad', 'l', 'ml'];

class SugerenciaPro {
  const SugerenciaPro({
    required this.id,
    required this.nombre,
    required this.emoji,
    required this.stock,
    required this.minimo,
    required this.promedio,
    required this.preparar,
    required this.rinde,
    required this.tandasPosibles,
  });

  factory SugerenciaPro.desdeJson(Map<String, dynamic> json) => SugerenciaPro(
    id: json['id'] as String,
    nombre: (json['nombre'] as String?) ?? 'Producto',
    emoji: (json['emoji'] as String?) ?? '🛍️',
    stock: _entero(json['stock']),
    minimo: _enteroONulo(json['minimo']),
    promedio: _numero(json['promedio']),
    preparar: _entero(json['preparar']),
    rinde: _enteroONulo(json['rinde']),
    tandasPosibles: _enteroONulo(json['tandas_posibles']),
  );

  final String id;
  final String nombre;
  final String emoji;
  final int stock;
  final int? minimo;

  /// Lo que suele salir ese día de la semana.
  final double promedio;
  final int preparar;
  final int? rinde;
  final int? tandasPosibles;

  bool get stockBajo => minimo != null && stock <= minimo!;

  /// Cuántas tandas hacen falta para llegar a [preparar].
  int? get tandasSugeridas =>
      rinde != null && preparar > 0 ? (preparar / rinde!).ceil() : null;
}

class SugerenciasPro {
  const SugerenciasPro({
    required this.dia,
    required this.productos,
    required this.insumosBajos,
  });

  factory SugerenciasPro.desdeJson(Map<String, dynamic> json) => SugerenciasPro(
    dia: _entero(json['dia']).clamp(1, 7),
    productos: [
      for (final fila in _lista(json['productos']))
        SugerenciaPro.desdeJson(fila),
    ],
    insumosBajos: [
      for (final fila in _lista(json['insumos_bajos']))
        InsumoPro.desdeJson({...fila, 'costo_por_unidad': 0}),
    ],
  );

  /// El día de la semana de mañana (1 = lunes).
  final int dia;
  final List<SugerenciaPro> productos;
  final List<InsumoPro> insumosBajos;

  String get nombreDia => nombresDias[dia - 1];
}

class ResultadoTandaPro {
  const ResultadoTandaPro({
    required this.unidades,
    required this.costo,
    required this.stock,
  });

  factory ResultadoTandaPro.desdeJson(Map<String, dynamic> json) =>
      ResultadoTandaPro(
        unidades: _entero(json['unidades']),
        costo: _numero(json['costo']),
        stock: _entero(json['stock']),
      );

  final int unidades;
  final double costo;
  final int stock;
}

/// Una línea de venta, para exportar a una planilla.
class LineaVentaPro {
  const LineaVentaPro({
    required this.fecha,
    required this.canal,
    required this.producto,
    required this.variante,
    required this.cantidad,
    required this.precio,
    required this.ingresos,
    required this.costo,
    required this.ganancia,
  });

  factory LineaVentaPro.desdeJson(Map<String, dynamic> json) => LineaVentaPro(
    fecha: (json['fecha'] as String?) ?? '',
    canal: (json['canal'] as String?) ?? '',
    producto: (json['producto'] as String?) ?? '',
    variante: json['variante'] as String?,
    cantidad: _entero(json['cantidad']),
    precio: _numero(json['precio']),
    ingresos: _numero(json['ingresos']),
    costo: _numeroONulo(json['costo']),
    ganancia: _numeroONulo(json['ganancia']),
  );

  /// "AAAA-MM-DD HH:MM", hora de Bolivia.
  final String fecha;

  /// pedido, en_mano o envio.
  final String canal;
  final String producto;
  final String? variante;
  final int cantidad;
  final double precio;
  final double ingresos;
  final double? costo;
  final double? ganancia;
}
