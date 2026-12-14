import '../modelos/modelos_publicidad.dart';

/// Clasifica lo que se anuncia y sugiere qué escribir. El servidor no
/// clasifica: solo valida que la categoría y la subcategoría existan en su
/// catálogo. La tabla de palabras es la misma de la versión de ejemplo.
abstract final class ClasificadorAnuncios {
  /// Palabra -> clasificación. Lo primero que coincide gana.
  static const _palabras = <(String, Clasificacion)>[
    ('brownie', Clasificacion('postres', 'Repostería')),
    ('galleta', Clasificacion('postres', 'Repostería')),
    ('torta', Clasificacion('postres', 'Repostería')),
    ('helado', Clasificacion('postres', 'Helados')),
    ('salteña', Clasificacion('comida', 'Snacks')),
    ('empanada', Clasificacion('comida', 'Snacks')),
    ('hamburguesa', Clasificacion('comida', 'Almuerzo')),
    ('almuerzo', Clasificacion('comida', 'Almuerzo')),
    ('menú', Clasificacion('comida', 'Almuerzo')),
    ('desayuno', Clasificacion('comida', 'Desayuno')),
    ('café', Clasificacion('bebidas', 'Café')),
    ('cafe', Clasificacion('bebidas', 'Café')),
    ('jugo', Clasificacion('bebidas', 'Jugos')),
    ('refresco', Clasificacion('bebidas', 'Refrescos')),
    ('celular', Clasificacion('tecnologia', 'Celulares')),
    ('audífono', Clasificacion('tecnologia', 'Accesorios')),
    ('cargador', Clasificacion('tecnologia', 'Accesorios')),
    ('tutoría', Clasificacion('servicios', 'Tutorías')),
    ('tutoria', Clasificacion('servicios', 'Tutorías')),
    ('clase', Clasificacion('servicios', 'Tutorías')),
    ('impresi', Clasificacion('servicios', 'Impresiones')),
    ('polera', Clasificacion('ropa', 'Ropa')),
    ('ropa', Clasificacion('ropa', 'Ropa')),
  ];

  static const _porDefecto = Clasificacion('comida', 'Snacks');

  /// Las sugerencias fijas, después de los nombres del inventario.
  static const sugerenciasFijas = [
    'Brownies',
    'Galletas',
    'Salteñas de pollo',
    'Empanadas de queso',
    'Hamburguesas',
    'Almuerzo del día',
    'Café americano',
    'Jugo de naranja',
    'Helados',
    'Celulares',
    'Cargadores y audífonos',
    'Tutorías de Cálculo',
    'Impresiones',
    'Poleras',
  ];

  /// La clasificación de un texto, comprobada contra el catálogo del
  /// servidor: si la subcategoría ya no existe se usa la primera de su
  /// categoría y, si tampoco existe la categoría, la primera del catálogo.
  /// Con el catálogo vacío devuelve la clasificación tal cual.
  static Clasificacion clasificar(
    String texto,
    List<CategoriaAnuncio> categorias,
  ) {
    final t = texto.toLowerCase();
    var elegida = _porDefecto;
    for (final (palabra, c) in _palabras) {
      if (t.contains(palabra)) {
        elegida = c;
        break;
      }
    }
    return validar(elegida, categorias);
  }

  /// Ajusta [c] a lo que existe en [categorias].
  static Clasificacion validar(
    Clasificacion c,
    List<CategoriaAnuncio> categorias,
  ) {
    if (categorias.isEmpty) return c;
    for (final cat in categorias) {
      if (cat.id != c.categoriaId) continue;
      if (cat.subcategorias.contains(c.subcategoria)) return c;
      if (cat.subcategorias.isNotEmpty) {
        return Clasificacion(cat.id, cat.subcategorias.first);
      }
    }
    for (final cat in categorias) {
      if (cat.subcategorias.isNotEmpty) {
        return Clasificacion(cat.id, cat.subcategorias.first);
      }
    }
    return c;
  }

  /// Hasta cinco sugerencias que contienen el texto: primero los productos
  /// del local, después la lista fija. Sin repetir.
  static List<String> sugerencias(
    String texto, {
    Iterable<String> inventario = const [],
  }) {
    final t = texto.trim().toLowerCase();
    if (t.isEmpty) return const [];
    final vistas = <String>{};
    final salida = <String>[];
    for (final s in [...inventario, ...sugerenciasFijas]) {
      final clave = s.toLowerCase();
      if (clave.contains(t) && vistas.add(clave)) salida.add(s);
    }
    return salida.take(5).toList();
  }
}
