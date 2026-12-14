import 'package:image_picker/image_picker.dart';

import '../modelos/modelos_publicidad.dart';

/// De dónde sale la foto o el video del anuncio. Las pruebas usan otro.
abstract interface class SelectorContenido {
  /// null si la persona cerró la galería sin elegir.
  Future<ContenidoAnuncio?> elegir();
}

/// La galería del teléfono; en la web, el selector de archivos del
/// navegador (image_picker ya resuelve los dos).
class SelectorContenidoGaleria implements SelectorContenido {
  const SelectorContenidoGaleria();

  static final _extensionVideo = RegExp(
    r'\.(mp4|mov|m4v|webm|3gp)$',
    caseSensitive: false,
  );

  @override
  Future<ContenidoAnuncio?> elegir() async {
    final archivo = await ImagePicker().pickMedia(
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (archivo == null) return null;
    final esVideo =
        (archivo.mimeType ?? '').startsWith('video') ||
        _extensionVideo.hasMatch(archivo.name);
    return ContenidoAnuncio(
      nombreArchivo: archivo.name,
      esVideo: esVideo,
      // Un video no se carga entero en memoria solo para la vista previa.
      bytes: esVideo ? null : await archivo.readAsBytes(),
    );
  }
}
