import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../elementos_compartidos/imagenes/codificar_jpeg.dart';
import '../logica/errores_publicidad.dart';

/// Las fotos de los anuncios, en el bucket público `anuncios`.
///
/// SUBIR: la foto se reencoda a JPEG (eso le quita el EXIF y el GPS de la
/// cámara), no puede pasar de 5 MB y va a `<uid>/anuncio_<millis>.jpg`, sin
/// reemplazar nunca un archivo (`upsert` en falso). La carpeta es el id de la
/// cuenta: la política del bucket y `publicidad_programar` lo exigen.
///
/// VER: el bucket es público, así que la dirección sale de la ruta sin pedir
/// nada a la red ([urlPublica]).
///
/// Por ahora solo fotos: el video queda para después.
class MediosPublicidad {
  MediosPublicidad({
    SupabaseClient? cliente,
    Future<Uint8List> Function(Uint8List bytes)? reencodar,
    DateTime Function()? reloj,
    this.idDeUsuario,
  }) : _clienteDado = cliente,
       _reencodar = reencodar ?? bytesComoJpeg,
       _reloj = reloj ?? DateTime.now;

  static const bucket = 'anuncios';
  static const maximoBytes = 5 * 1024 * 1024;

  /// El servidor acepta de 1 a 100 letras en el nombre del archivo.
  static const maximoNombre = 100;

  final SupabaseClient? _clienteDado;
  final Future<Uint8List> Function(Uint8List bytes) _reencodar;
  final DateTime Function() _reloj;

  /// El id de la cuenta; sin él se lee de la sesión.
  final String? Function()? idDeUsuario;

  SupabaseClient get _cliente => _clienteDado ?? Supabase.instance.client;

  StorageFileApi get _archivos => _cliente.storage.from(bucket);

  /// Sube la foto y devuelve su ruta en el bucket.
  ///
  /// Lanza [FalloPublicidad] con "Elige una foto JPG o PNG." si no se puede
  /// leer como imagen y con "La foto pesa demasiado." si, ya reencodada,
  /// pasa de 5 MB. Los errores de la subida (red, permisos) salen tal cual:
  /// los traduce quien llama con [traducirErrorPublicidad].
  Future<String> subir(Uint8List bytes) async {
    final uid = idDeUsuario?.call() ?? _cliente.auth.currentUser?.id;
    if (uid == null) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.sesionVencida),
      );
    }
    final Uint8List jpeg;
    try {
      jpeg = await _reencodar(bytes);
    } catch (_) {
      throw const FalloPublicidad(ErrorPublicidad(ProblemaPublicidad.fotoTipo));
    }
    if (jpeg.isEmpty) {
      throw const FalloPublicidad(ErrorPublicidad(ProblemaPublicidad.fotoTipo));
    }
    if (jpeg.lengthInBytes > maximoBytes) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.fotoPesada),
      );
    }
    final marca = _reloj().millisecondsSinceEpoch;
    final ruta = '$uid/anuncio_$marca.jpg';
    await _archivos.uploadBinary(
      ruta,
      jpeg,
      fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
    );
    return ruta;
  }

  /// Borra una foto. Si falla no importa: es limpieza, y la foto queda en la
  /// carpeta de su dueño.
  Future<void> borrar(String? ruta) async {
    if (ruta == null || ruta.isEmpty) return;
    try {
      await _archivos.remove([ruta]);
    } catch (_) {
      // Limpieza: no se avisa.
    }
  }

  /// La dirección pública de una ruta. No usa la red.
  String urlPublica(String ruta) => _archivos.getPublicUrl(ruta);

  /// El nombre que se manda al servidor (`p_medio_nombre`): lo que la
  /// persona eligió, sin carpetas y con extensión `.jpg` (la foto se subió
  /// como JPEG). Vacío da "anuncio.jpg"; nunca pasa de 100 letras.
  static String nombreParaServidor(String? nombre) {
    var base = (nombre ?? '').trim();
    final corte = base.lastIndexOf(RegExp(r'[/\\]'));
    if (corte >= 0) base = base.substring(corte + 1);
    final punto = base.lastIndexOf('.');
    if (punto >= 0) base = base.substring(0, punto);
    base = base.trim();
    if (base.isEmpty) return 'anuncio.jpg';
    const extension = '.jpg';
    if (base.length + extension.length > maximoNombre) {
      base = base.substring(0, maximoNombre - extension.length);
    }
    return '$base$extension';
  }
}
