/// Fuera de la web no hay "descargar": quien llama hace otra cosa.
Future<bool> descargarArchivoTexto(
  String nombre,
  String contenido, {
  String tipo = 'text/csv;charset=utf-8',
}) async => false;
