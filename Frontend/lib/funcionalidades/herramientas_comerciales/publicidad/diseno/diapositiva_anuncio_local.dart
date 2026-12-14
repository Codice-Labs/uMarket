import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../notificaciones/logica/navegador_notificaciones.dart';
import '../datos/anuncios_en_circulacion.dart';
import '../modelos/modelos_publicidad.dart';

/// Cómo se pide la foto de un anuncio de local. Igual en la precarga y en el
/// dibujo: el ancho decodificado es parte de la identidad de la imagen en
/// memoria (ver `proveedorImagenPublicidad`, que hace lo mismo con los avisos
/// del administrador). En la web no se achica al decodificar.
ImageProvider proveedorImagenAnuncio(
  BuildContext context,
  AnuncioEnCirculacion anuncio, {
  required double anchoVisible,
}) {
  final url = anuncio.urlImagen;
  if (kIsWeb || !url.startsWith('http')) return NetworkImage(url);
  final escala = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
  final ancho = (anchoVisible * escala / 100).ceil() * 100;
  return ResizeImage(CachedNetworkImageProvider(url), width: ancho);
}

/// Una diapositiva del banner principal de Inicio con el anuncio de un local:
/// la foto a sangre, una marca "Anuncio" con el nombre del local y un toque
/// que lleva al destino.
///
/// Sin blur ni capas que se repinten: una imagen, dos etiquetas planas y un
/// detector de toques. El marcador mientras baja la foto es plano.
class DiapositivaAnuncioLocal extends StatelessWidget {
  const DiapositivaAnuncioLocal({
    required this.anuncio,
    required this.anchoVisible,
    required this.alTocar,
    this.alFallar,
    super.key,
  });

  final AnuncioEnCirculacion anuncio;

  /// Ancho aproximado con el que se ve (decide a qué tamaño se decodifica).
  final double anchoVisible;
  final VoidCallback alTocar;

  /// La foto no se pudo cargar: quien muestra el banner lo saca de la lista.
  final VoidCallback? alFallar;

  static const _fundido = Duration(milliseconds: 280);

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(30),
    child: Semantics(
      button: true,
      label: 'Anuncio de ${anuncio.localNombre}: ${anuncio.nombre}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: alTocar,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
            Image(
              image: proveedorImagenAnuncio(
                context,
                anuncio,
                anchoVisible: anchoVisible,
              ),
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              frameBuilder: (_, hijo, cuadro, sincronica) => sincronica
                  ? hijo
                  : AnimatedOpacity(
                      opacity: cuadro == null ? 0 : 1,
                      duration: _fundido,
                      curve: Curves.easeOut,
                      child: hijo,
                    ),
              errorBuilder: (_, _, _) {
                final avisar = alFallar;
                if (avisar != null) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => avisar());
                }
                return const SizedBox.shrink();
              },
            ),
            Positioned(
              left: 14,
              top: 12,
              right: 14,
              child: Row(
                children: [
                  const _Etiqueta('Anuncio'),
                  if (anuncio.localNombre.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Flexible(child: _Etiqueta(anuncio.localNombre)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Un texto blanco sobre una pastilla oscura plana: se lee sobre cualquier
/// foto, en modo claro y en Noche, y no necesita blur.
class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xB3000000),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        texto,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

/// Lleva al destino de un anuncio: el local, el producto o un enlace https
/// (este último con confirmación, porque sale de la app). Lo que ya no existe
/// lo dice `NavegadorNotificaciones` ("Esto ya no está disponible.").
///
/// [abrirEnlace] es lo que abre una dirección (las pruebas ponen el suyo).
Future<void> abrirDestinoAnuncio(
  BuildContext context,
  AnuncioEnCirculacion anuncio, {
  Future<bool> Function(Uri direccion)? abrirEnlace,
}) async {
  switch (anuncio.destino) {
    case TipoDestino.local:
      await NavegadorNotificaciones.abrir(context, localId: anuncio.localId);
    case TipoDestino.producto:
      final producto = anuncio.productoId;
      await NavegadorNotificaciones.abrir(
        context,
        localId: producto == null ? anuncio.localId : null,
        productoId: producto,
      );
    case TipoDestino.enlace:
      final direccion = Uri.tryParse(anuncio.enlace ?? '');
      if (direccion == null ||
          !DestinoAnuncio.enlaceValido(direccion.toString())) {
        await NavegadorNotificaciones.abrir(context, localId: anuncio.localId);
        return;
      }
      final confirmo = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Vas a salir de U market'),
          content: Text(
            'Se abrirá ${direccion.host} en tu navegador. ¿Quieres seguir?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Abrir'),
            ),
          ],
        ),
      );
      if (confirmo != true || !context.mounted) return;
      final abrir =
          abrirEnlace ??
          (Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
      final ok = await abrir(direccion);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo abrir el enlace.')),
        );
      }
  }
}
