/// Descarga un archivo de texto. En la web lo baja el navegador; en el
/// teléfono devuelve `false` y la pantalla lo copia al portapapeles.
library;

export 'descargar_archivo_stub.dart'
    if (dart.library.js_interop) 'descargar_archivo_web.dart';
