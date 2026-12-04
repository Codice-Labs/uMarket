import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'normalizar_portada.dart';

/// Ancho en pixeles al que conviene decodificar una imagen dibujada con
/// `BoxFit.cover` dentro de [limites].
///
/// Sin `cacheWidth`, Flutter decodifica la ilustracion entera (1586 px de
/// ancho un banner, 1448 un buho) aunque la caja mida la mitad: son megas de
/// memoria por imagen. Con `cover` la imagen se escala hasta tapar los dos
/// lados, asi que el ancho necesario es el mayor entre el de la caja y el
/// que exige su alto segun la proporcion del archivo ([anchoImagen] x
/// [altoImagen], sus pixeles reales). Asi se ve igual de nitida que antes.
///
/// Se redondea a saltos de 100 para que un rebote de un pixel no obligue a
/// decodificar otra vez, y nunca pasa del ancho real: agrandar no agrega
/// detalle, solo memoria. Devuelve null (tamaño original) si la caja no
/// tiene medida.
int? anchoParaCubrir(
  BuildContext context,
  BoxConstraints limites, {
  required int anchoImagen,
  required int altoImagen,
}) {
  if (!limites.hasBoundedWidth || !limites.hasBoundedHeight) return null;
  final escala = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
  final necesario =
      math.max(limites.maxWidth, limites.maxHeight * anchoImagen / altoImagen) *
      escala;
  if (necesario <= 0) return null;
  return math.min((necesario / 100).ceil() * 100, anchoImagen);
}

/// `FotoRed.anchoVisible` para una foto de proporcion desconocida que tapa
/// con `BoxFit.cover` una caja de [ancho] x [alto] puntos.
///
/// Con `cover` la foto se agranda hasta tapar los dos lados: si es mas ancha
/// que la caja, lo que manda es el alto. Las fotos que sube la app nunca son
/// mas anchas que 4:3 (portadas y logos se guardan en 1200 x 900, los
/// avatares son cuadrados), asi que decodificar para 4:3 alcanza para todas
/// sin perder nitidez.
///
/// Un lado sin medida (infinito) no cuenta: con el otro alcanza.
double anchoVisibleCubriendo(double ancho, double alto) {
  final porAlto = alto * anchoPortada / altoPortada;
  if (!porAlto.isFinite) return ancho;
  if (!ancho.isFinite) return porAlto;
  return math.max(ancho, porAlto);
}
