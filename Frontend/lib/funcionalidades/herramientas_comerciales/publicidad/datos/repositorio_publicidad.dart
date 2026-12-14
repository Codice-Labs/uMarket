import '../modelos/modelos_publicidad.dart';

/// Lo que Publicidad le pide a los datos. Hoy solo existe la versión de
/// ejemplo; con backend, otra implementación la reemplaza sin tocar las
/// pantallas.
abstract interface class RepositorioPublicidad {
  bool get esSimulado;
  DateTime ahora();

  Future<EstadoPublicidad> cargar();
  List<PaqueteCreditos> paquetes();
  List<CategoriaAnuncio> categorias();

  /// El inventario del local, para "Ver un producto".
  List<ProductoInventario> inventario();

  /// Sugerencias para "¿Qué quieres anunciar?".
  List<String> sugerencias(String texto);

  /// Una primera clasificación del texto, que el local puede corregir.
  Clasificacion clasificar(String texto);

  /// Las horas de hoy que todavía se pueden contratar: dentro del horario
  /// del local (y del producto, si lo hay), después de la hora actual y
  /// con espacio publicitario libre.
  List<int> horasLibresHoy({ProductoInventario? producto});

  /// Smart Timing: las [cantidad] mejores horas de [libres] para lo
  /// anunciado, ordenadas por hora. Si no alcanzan, devuelve menos.
  List<FranjaHoraria> mejoresHoras({
    required Clasificacion clasificacion,
    required List<int> libres,
    required int cantidad,
  });
}
