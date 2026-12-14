import 'dart:async';

/// Una acción a la vez por clave: el doble toque no manda dos veces lo mismo.
///
/// Mientras corre una acción con la clave X, pedir otra con la misma clave
/// devuelve el mismo `Future` (y el mismo resultado o el mismo error). Al
/// terminar la clave queda libre.
class AccionesUnicas {
  final _enCurso = <String, Future<Object?>>{};

  bool enCurso(String clave) => _enCurso.containsKey(clave);

  Future<T> unaVez<T>(String clave, Future<T> Function() accion) {
    final previa = _enCurso[clave];
    if (previa != null) return previa as Future<T>;
    final futuro = accion();
    _enCurso[clave] = futuro;
    // Se libera al terminar, salga bien o mal; el error le llega a quien
    // espera el futuro, no a este seguimiento.
    // Con llaves: `remove` devuelve el propio futuro, y devolverlo desde el
    // manejador haría que este seguimiento terminara con el mismo error.
    void liberar(Object? _) {
      _enCurso.remove(clave);
    }

    unawaited(futuro.then<void>(liberar, onError: liberar));
    return futuro;
  }

  void limpiar() => _enCurso.clear();
}
