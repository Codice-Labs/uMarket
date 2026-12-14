import 'package:image_picker/image_picker.dart';

import '../logica/errores_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import 'selector_contenido.dart';

/// La galería, solo fotos: con el backend real todavía no se suben videos.
///
/// Reemplaza al selector de fotos y videos del modo de ejemplo (que no se
/// toca): se le pasa al flujo desde la ruta cuando la fuente es el servidor.
class SelectorFotoAnuncio implements SelectorContenido {
  const SelectorFotoAnuncio();

  static final _extensionVideo = RegExp(
    r'\.(mp4|mov|m4v|webm|3gp)$',
    caseSensitive: false,
  );

  /// null si la persona cerró la galería sin elegir. Si llega un video (en
  /// la web el selector de archivos deja escribirlo), lanza [FalloPublicidad]
  /// con "Por ahora solo fotos."
  @override
  Future<ContenidoAnuncio?> elegir() async {
    final archivo = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (archivo == null) return null;
    if ((archivo.mimeType ?? '').startsWith('video') ||
        _extensionVideo.hasMatch(archivo.name)) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.soloFotos),
      );
    }
    return ContenidoAnuncio(
      nombreArchivo: archivo.name,
      bytes: await archivo.readAsBytes(),
    );
  }
}
