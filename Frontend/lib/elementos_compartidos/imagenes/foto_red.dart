import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Una foto que viene de Storage, mostrada como corresponde.
///
/// Reemplaza a `Image.network` en todo el catalogo. Lo que arregla:
///
/// 1. DECODIFICAR AL TAMANO QUE SE VE. Las fotos se suben a 1280 px de
///    ancho, pero la tarjeta del inicio las pinta en 132 px de alto. Sin
///    decir nada, Flutter arma el mapa de bits completo: 1280 x 960 x 4
///    bytes son casi 5 MB de memoria POR FOTO. Veinte publicaciones en la
///    cuadricula llenan los 100 MB que Flutter guarda en memoria, empieza a
///    descartar, y al volver a subir la lista hay que decodificarlas otra
///    vez. Eso es el gris que tarda: no es la red, es el telefono rehaciendo
///    trabajo que ya habia hecho.
///
/// 2. GUARDARLAS EN DISCO. `Image.network` solo recuerda en memoria: al
///    cerrar la aplicacion se pierde todo y el catalogo entero se vuelve a
///    descargar desde cero. Con cache en disco, la segunda vez es instantanea.
///
/// 3. NO PARPADEAR. Una foto que ya estaba en cache aparece de una, sin el
///    fundido de entrada, que si no hace que la lista "titile" al desplazarse.
class FotoRed extends StatelessWidget {
  const FotoRed({
    required this.url,
    this.ajuste = BoxFit.cover,
    this.alineacion = Alignment.center,
    this.anchoVisible,
    this.marcador,
    this.alFallar,
    this.fundido = true,
    this.calidadFiltro,
    super.key,
  });

  final String url;
  final BoxFit ajuste;
  final Alignment alineacion;

  /// Ancho aproximado en pixeles logicos con el que se va a ver la foto.
  ///
  /// De aqui sale el tamano de decodificacion. Es una pista, no un recorte:
  /// la imagen se sigue mostrando completa, solo que su mapa de bits se arma
  /// a la medida en vez de a 1280 px. Sin este dato se decodifica entera,
  /// que es el caso que conviene evitar.
  final double? anchoVisible;

  /// Que mostrar mientras baja. Por defecto, un fondo neutro sin animación.
  final Widget? marcador;

  /// Que mostrar si la foto no existe o falla la descarga.
  final Widget? alFallar;

  /// Si la foto que tuvo que esperar entra fundiendose.
  ///
  /// En false aparece de golpe, como hace `Image.network` a secas: lo usan
  /// los avatares y miniaturas que antes eran `Image.network`, para ganar la
  /// cache en disco sin cambiar como se ven.
  final bool fundido;

  /// Calidad del escalado. Null deja la de siempre: media en la web y en el
  /// modo local, baja en el telefono. Quien venia de `Image.network` pasa
  /// media, que era la suya.
  final FilterQuality? calidadFiltro;

  /// Ancho de decodificacion: ver el comentario en [build].
  static int? _anchoEnMemoria(BuildContext context, double? anchoVisible) {
    final escala = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return anchoVisible == null
        ? null
        : ((anchoVisible * escala / 50).ceil() * 50);
  }

  /// Baja y decodifica la foto que dibujaria un [FotoRed] con este [url] y
  /// este [anchoVisible], y la deja en la memoria de imagenes: cuando el
  /// widget aparezca, la muestra en el primer cuadro, sin marcador.
  ///
  /// Arma EXACTAMENTE el mismo proveedor que [build] (misma clase, mismo
  /// ancho redondeado): con cualquier diferencia la memoria no la
  /// reconoceria y se bajaria dos veces. Termina tambien si la foto falla.
  static Future<void> precargar(
    BuildContext context,
    String url, {
    double? anchoVisible,
  }) {
    if (url.isEmpty) return Future<void>.value();
    final ancho = _anchoEnMemoria(context, anchoVisible);
    final ImageProvider proveedor = !url.startsWith('http')
        ? NetworkImage(url)
        : ResizeImage.resizeIfNeeded(
            ancho,
            null,
            kIsWeb ? NetworkImage(url) : CachedNetworkImageProvider(url),
          );
    return precacheImage(proveedor, context, onError: (_, _) {});
  }

  /// Lo mismo que tarda en aparecer en el telefono.
  static const _fundido = Duration(milliseconds: 180);

  @override
  Widget build(BuildContext context) {
    final vacio = alFallar ?? const SizedBox.shrink();
    if (url.isEmpty) return vacio;

    // Las fotos recien elegidas (todavia sin subir) llegan como blob: o
    // data:, y el modo local usa rutas del dispositivo. Nada de eso se puede
    // cachear ni pedir por HTTP, asi que va por el camino de siempre.
    if (!url.startsWith('http')) {
      return Image.network(
        url,
        fit: ajuste,
        alignment: alineacion,
        gaplessPlayback: true,
        filterQuality: calidadFiltro ?? FilterQuality.medium,
        errorBuilder: (_, _, _) => vacio,
        frameBuilder: !fundido
            ? null
            : (_, hijo, cuadro, sincronica) {
                if (sincronica) return hijo;
                final llego = cuadro != null;
                return Stack(
                  fit: StackFit.passthrough,
                  children: [
                    Positioned.fill(
                      child: AnimatedOpacity(
                        opacity: llego ? 0 : 1,
                        duration: _fundido,
                        child: marcador ?? const _Marcador(),
                      ),
                    ),
                    AnimatedOpacity(
                      opacity: llego ? 1 : 0,
                      duration: _fundido,
                      curve: Curves.easeOut,
                      child: hijo,
                    ),
                  ],
                );
              },
      );
    }

    // La relacion de pixeles del dispositivo importa: 132 puntos logicos en
    // un telefono 3x son 396 pixeles reales. Decodificar a 132 se veria
    // borroso.
    //
    // Se redondea a saltos de 50 a proposito. Este numero forma parte de la
    // identidad de la imagen guardada: si cambia, aunque sea por un pixel,
    // deja de encontrarse la que ya estaba y hay que volver a bajarla. Al
    // rotar la pantalla o al animarse una transicion el ancho baila, y sin
    // redondear cada rebote generaba una copia nueva.
    final anchoEnMemoria = _anchoEnMemoria(context, anchoVisible);

    // En la web manda `Image.network`, y no es un atajo: el almacen en disco
    // de `CachedNetworkImage` casi no funciona en un navegador, asi que cada
    // reconstruccion se iba a buscar la foto de nuevo y mientras tanto
    // enseñaba el hueco. El navegador ya guarda las fotos el mismo (las
    // servimos con un ano de cache), y la memoria de Flutter las devuelve
    // SIN esperar, que es lo que hace que al volver de otra pestaña la foto
    // ya este ahi. Las pestañas viven en un PageView y se destruyen al
    // salir, asi que esto pasa todo el tiempo.
    if (kIsWeb) {
      return Image.network(
        url,
        fit: ajuste,
        alignment: alineacion,
        cacheWidth: anchoEnMemoria,
        // Conserva lo ya dibujado mientras llega lo nuevo, en vez de
        // parpadear a vacio.
        gaplessPlayback: true,
        filterQuality: calidadFiltro ?? FilterQuality.medium,
        errorBuilder: (_, _, _) => vacio,
        frameBuilder: !fundido
            ? null
            : (_, hijo, cuadro, vinoDeLaMemoria) {
                // Ya estaba: aparece de una, sin fundido (ver punto 3).
                if (vinoDeLaMemoria) return hijo;
                // Hubo que esperarla: entra fundiendose sobre el marcador, como en
                // el telefono, en vez de saltar de gris a foto en un cuadro.
                // `passthrough` deja a la foto con las mismas medidas que tenia
                // sola; el marcador solo rellena lo que ella ocupe.
                final llego = cuadro != null;
                return Stack(
                  fit: StackFit.passthrough,
                  children: [
                    Positioned.fill(
                      child: AnimatedOpacity(
                        opacity: llego ? 0 : 1,
                        duration: _fundido,
                        child: marcador ?? const _Marcador(),
                      ),
                    ),
                    AnimatedOpacity(
                      opacity: llego ? 1 : 0,
                      duration: _fundido,
                      curve: Curves.easeOut,
                      child: hijo,
                    ),
                  ],
                );
              },
      );
    }

    // En el telefono si vale la pena: guarda en disco de verdad y sobrevive
    // a cerrar la aplicacion, cosa que `Image.network` no hace.
    return CachedNetworkImage(
      imageUrl: url,
      fit: ajuste,
      alignment: alineacion,
      memCacheWidth: anchoEnMemoria,
      // Sin fundido cuando ya estaba guardada: el efecto es para tapar una
      // espera, y si no hay espera solo hace parpadear la lista.
      fadeInDuration: fundido ? _fundido : Duration.zero,
      // Sin fundido tampoco se deja al marcador desvanecerse encima.
      fadeOutDuration: fundido
          ? const Duration(milliseconds: 1000)
          : Duration.zero,
      filterQuality: calidadFiltro ?? FilterQuality.low,
      placeholderFadeInDuration: Duration.zero,
      placeholder: (_, _) => marcador ?? const _Marcador(),
      errorWidget: (_, _, _) => vacio,
    );
  }
}

/// Esqueleto para que las fotos mantengan su espacio y estilo mientras cargan.
class _Marcador extends StatelessWidget {
  const _Marcador();

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest);
}
