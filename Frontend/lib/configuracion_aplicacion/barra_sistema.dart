/// Pinta lo que rodea a la app con el color del tema activo.
///
/// En la web es la barra de la PWA y el fondo del HTML; en el telefono, la
/// barra de navegacion del sistema. Cada plataforma en su archivo: la web
/// necesita `package:web`, que no existe fuera del navegador.
library;

export 'barra_sistema_nativa.dart'
    if (dart.library.js_interop) 'barra_sistema_web.dart';
