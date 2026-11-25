import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Baja el archivo con un enlace temporal, como cualquier descarga del
/// navegador (también en la PWA instalada).
Future<bool> descargarArchivoTexto(
  String nombre,
  String contenido, {
  String tipo = 'text/csv;charset=utf-8',
}) async {
  try {
    final archivo = web.Blob(
      [contenido.toJS].toJS,
      web.BlobPropertyBag(type: tipo),
    );
    final direccion = web.URL.createObjectURL(archivo);
    final enlace = web.HTMLAnchorElement()
      ..href = direccion
      ..download = nombre
      ..style.display = 'none';
    web.document.body?.append(enlace);
    enlace.click();
    enlace.remove();
    // El navegador ya tomó el archivo; liberarlo enseguida a veces corta la
    // descarga en Safari, así que se espera un momento.
    Future<void>.delayed(
      const Duration(seconds: 5),
      () => web.URL.revokeObjectURL(direccion),
    );
    return true;
  } catch (_) {
    return false;
  }
}
