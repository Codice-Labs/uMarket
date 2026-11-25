/// Lo que se le dice a la persona cuando guardar algo falla.
///
/// El filtro de contenido rechaza en el servidor con CONTENIDO_NO_PERMITIDO, y
/// ese caso tiene que decirse tal cual. "No se pudo guardar el cambio" a secas
/// deja a la persona reintentando lo mismo, sin saber que el problema es una
/// palabra que puede cambiar. Lo mismo con las fechas de las publicaciones.
String mensajeDeFallo(Object fallo, {required String porDefecto}) {
  final texto = fallo.toString();
  if (texto.contains('CONTENIDO_NO_PERMITIDO')) {
    return 'Revisa el texto: tiene palabras que no se permiten.';
  }
  if (texto.contains('VENCIMIENTO_INVALIDO')) {
    return 'Esa fecha ya pasó: elige otra.';
  }
  if (texto.contains('PUBLICACION_VENCIDA')) {
    return 'Venció: elige hasta cuándo se ve para volver a publicarla.';
  }
  if (texto.contains('STOCK_INVALIDO')) {
    return 'Para volver a publicarla hace falta al menos una unidad.';
  }
  // U market Pro.
  if (texto.contains('SIN_PRO')) {
    return 'Esto es de U market Pro, y tu cuenta no lo tiene.';
  }
  if (texto.contains('INSUMOS_INSUFICIENTES')) {
    // "PostgrestException(message: INSUMOS_INSUFICIENTES: Queso, Harina,
    // code: 22023, ...)": lo que falta va hasta ", code:".
    final faltan = RegExp(
      r'INSUMOS_INSUFICIENTES: (.+?)(?=, code:|\)$|$)',
    ).firstMatch(texto)?.group(1);
    return faltan == null
        ? 'No te alcanzan los insumos para esa tanda.'
        : 'No te alcanza: falta ${faltan.toLowerCase()}.';
  }
  if (texto.contains('STOCK_INSUFICIENTE')) {
    return 'No tienes tantas unidades: revisa el stock.';
  }
  if (texto.contains('INSUMO_REPETIDO')) {
    return 'Ya tienes un insumo con ese nombre.';
  }
  if (texto.contains('SIN_RECETA')) {
    return 'Primero arma la receta: qué lleva y cuánto rinde una tanda.';
  }
  if (texto.contains('RINDE_INVALIDO')) {
    return 'Escribe cuántas unidades salen de una tanda.';
  }
  if (texto.contains('CANTIDAD_INVALIDA')) {
    return 'Revisa la cantidad: tiene que ser mayor que cero.';
  }
  if (texto.contains('COSTO_INVALIDO')) {
    return 'Revisa el costo: no puede ser negativo.';
  }
  if (texto.contains('VARIANTE_INEXISTENTE')) {
    return 'Esa variante ya no existe: elige otra.';
  }
  return porDefecto;
}
