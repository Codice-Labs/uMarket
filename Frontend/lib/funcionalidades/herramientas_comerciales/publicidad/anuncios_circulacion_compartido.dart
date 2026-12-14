import 'package:flutter/foundation.dart';

import '../../../configuracion_aplicacion/modo_local.dart';
import 'datos/anuncios_en_circulacion.dart';
import 'logica/controlador_anuncios_circulacion.dart';

/// Los anuncios de locales que ven los compradores, una sola instancia para
/// toda la sesión (el banner de Inicio se reconstruye, esto no).
///
/// Con `ModoLocal.activo` y en las pruebas no hay servidor: queda vacío y el
/// banner es el de siempre.
abstract final class AnunciosCirculacionCompartido {
  static ControladorAnunciosCirculacion? _instancia;

  /// Se crea la primera vez que se pide.
  static ControladorAnunciosCirculacion get controlador =>
      _instancia ??= _crear();

  static ControladorAnunciosCirculacion _crear() =>
      ControladorAnunciosCirculacion(
        repositorio: ModoLocal.activo
            ? _SinAnuncios()
            : RepositorioAnunciosCirculacion(),
      );

  /// Las pruebas ponen el suyo (null: se crea el de siempre al pedirlo).
  @visibleForTesting
  static set controlador(ControladorAnunciosCirculacion? valor) {
    _instancia = valor;
  }

  /// Para los demos locales y las pruebas: nunca hay anuncios de locales.
  static void usarVacio() {
    _instancia = ControladorAnunciosCirculacion(repositorio: _SinAnuncios());
  }

  /// Al salir de la cuenta: lo que se vio y lo pendiente no pasa a la
  /// siguiente.
  static void limpiar() => _instancia?.limpiar();
}

class _SinAnuncios extends RepositorioAnunciosCirculacion {
  @override
  Future<List<AnuncioEnCirculacion>> enCirculacion() async => const [];

  @override
  Future<int> registrarVistas(List<EventoVista> eventos) async => 0;
}
