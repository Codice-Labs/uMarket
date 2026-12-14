import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../elementos_compartidos/imagenes/codificar_jpeg.dart';
import '../logica/errores_partners.dart';
import '../modelos/problema_partners.dart';

/// Las fotos tipo carnet, en el bucket privado `partners`.
///
/// SUBIR: la foto se reencoda a JPEG (eso le quita el EXIF y el GPS de la
/// cámara), no puede pasar de 5 MB y va a `<uid>/carnet_<millis>.jpg`, sin
/// reemplazar nunca un archivo (`upsert` en falso). La carpeta es el id de la
/// cuenta: la política del bucket y la función de inscripción lo exigen.
///
/// VER: el bucket es privado, así que cada ruta se firma (`createSignedUrls`,
/// en lote) por una hora y se guarda por ruta; se renueva cuando faltan menos
/// de cinco minutos. Si no se puede firmar, esa ruta no aparece y la pantalla
/// dibuja una silueta, sin marca de "Foto demo". Las URLs no se escriben en
/// ningún registro.
class FotosPartners {
  FotosPartners({
    SupabaseClient? cliente,
    Future<Uint8List> Function(Uint8List bytes)? reencodar,
    DateTime Function()? reloj,
    this.idDeUsuario,
  }) : _clienteDado = cliente,
       _reencodar = reencodar ?? bytesComoJpeg,
       _reloj = reloj ?? DateTime.now;

  static const bucket = 'partners';
  static const maximoBytes = 5 * 1024 * 1024;
  static const _vigenciaSegundos = 3600;
  static const _renovarAntes = Duration(minutes: 5);

  final SupabaseClient? _clienteDado;
  final Future<Uint8List> Function(Uint8List bytes) _reencodar;
  final DateTime Function() _reloj;

  /// El id de la cuenta; sin él se lee de la sesión.
  final String? Function()? idDeUsuario;

  final _firmadas = <String, ({String url, DateTime vence})>{};

  SupabaseClient get _cliente => _clienteDado ?? Supabase.instance.client;

  StorageFileApi get _archivos => _cliente.storage.from(bucket);

  /// Sube la foto y devuelve su ruta en el bucket.
  ///
  /// Lanza [FalloPartners] con "Vuelve a elegir la foto." si no se puede
  /// leer como imagen o pesa más de 5 MB.
  Future<String> subir(Uint8List bytes) async {
    final uid = idDeUsuario?.call() ?? _cliente.auth.currentUser?.id;
    if (uid == null) {
      throw const FalloPartners(ErrorPartners(ProblemaAcuerdo.sesionVencida));
    }
    final Uint8List jpeg;
    try {
      jpeg = await _reencodar(bytes);
    } catch (_) {
      throw const FalloPartners(ErrorPartners(ProblemaAcuerdo.fotoInvalida));
    }
    if (jpeg.isEmpty || jpeg.lengthInBytes > maximoBytes) {
      throw const FalloPartners(ErrorPartners(ProblemaAcuerdo.fotoInvalida));
    }
    final marca = _reloj().millisecondsSinceEpoch;
    final ruta = '$uid/carnet_$marca.jpg';
    await _archivos.uploadBinary(
      ruta,
      jpeg,
      fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: false),
    );
    return ruta;
  }

  /// Borra una foto. Si falla no importa: es limpieza, y la foto queda en la
  /// carpeta de su dueño, que nadie más puede leer.
  Future<void> borrar(String? ruta) async {
    if (ruta == null || ruta.isEmpty) return;
    try {
      await _archivos.remove([ruta]);
    } catch (_) {
      // Limpieza: no se avisa.
    }
    _firmadas.remove(ruta);
  }

  /// La URL firmada de una ruta, si ya se firmó y sigue valiendo.
  String? urlEnCache(String ruta) {
    final f = _firmadas[ruta];
    if (f == null || !_vale(f.vence)) return null;
    return f.url;
  }

  bool _vale(DateTime vence) => vence.difference(_reloj()) > _renovarAntes;

  /// Firma las rutas que faltan (o están por vencer) en una sola llamada y
  /// devuelve ruta -> URL de todas las que se pudieron. Una ruta que no se
  /// pudo firmar no aparece: ni se lanza error ni se muestra una foto rota.
  Future<Map<String, String>> urls(Iterable<String> rutas) async {
    final pedidas = {
      for (final r in rutas)
        if (r.isNotEmpty) r,
    };
    final faltan = [
      for (final r in pedidas)
        if (urlEnCache(r) == null) r,
    ];
    if (faltan.isNotEmpty) {
      try {
        final firmadas = await _archivos.createSignedUrlsResult(
          faltan,
          _vigenciaSegundos,
        );
        final vence = _reloj().add(const Duration(seconds: _vigenciaSegundos));
        for (final f in firmadas) {
          if (f is SignedUrlSuccess) {
            _firmadas[f.path] = (url: f.signedUrl, vence: vence);
          }
        }
      } catch (_) {
        // Sin firma queda la silueta; la próxima vez se vuelve a intentar.
      }
    }
    return {for (final r in pedidas) r: ?urlEnCache(r)};
  }

  /// Olvida todo lo firmado (al cambiar de cuenta).
  void limpiar() => _firmadas.clear();
}
