import 'dart:async';
import 'dart:convert';

/// Un dato del servidor que la pantalla mira fijo: Realtime como camino
/// normal y un sondeo de respaldo por si el websocket no entrega.
///
/// POR QUE EXISTE: el pedido y el chat sondeaban cada 2 y 4 segundos SIEMPRE,
/// aunque el canal en vivo funcionara: 30 consultas por minuto por pantalla
/// abierta, y cada respuesta reconstruia la pantalla aunque nada hubiera
/// cambiado. Ahora, como en `EscuchaTabla`:
///
///   · con el canal entregando, el respaldo pasa cada [respaldoConCanalVivo]
///     y solo si en ese rato no se leyo nada;
///   · con el canal caido o sin conectar, cada [respaldo], como antes;
///   · se emite solo si los datos cambiaron (se comparan las filas crudas);
///   · nunca hay dos lecturas a la vez: un aviso que llega durante una
///     lectura pide otra al terminar, y una respuesta vieja no pisa a una
///     nueva.
///
/// [leerFilas] devuelve el JSON tal como llega de la base, y [convertir] lo
/// vuelve modelo. [tiempoReal] se suscribe al canal; cualquier evento suyo
/// es solo un aviso de "volve a leer". Un error de lectura se ignora (lo
/// reintenta el siguiente sondeo), salvo que [esErrorFinal] diga que la
/// pantalla tiene que enterarse.
Stream<T> lecturaEnVivo<T>({
  required Future<Object?> Function() leerFilas,
  required T Function(Object? filas) convertir,
  required Stream<Object?> Function() tiempoReal,
  required Duration respaldo,
  required Duration respaldoConCanalVivo,
  bool Function(Object error)? esErrorFinal,
}) {
  late final StreamController<T> controlador;
  StreamSubscription<Object?>? suscripcion;
  Timer? sondeo;
  var canalVivo = false;
  var leyendo = false;
  var otraVez = false;
  String? ultimaFirma;
  // Se cuenta en pasos del sondeo y no con el reloj: asi no depende de la
  // hora del telefono y se puede probar sin esperar de verdad.
  var desdeUltimaLectura = Duration.zero;

  Future<void> leer() async {
    if (controlador.isClosed) return;
    if (leyendo) {
      otraVez = true;
      return;
    }
    leyendo = true;
    desdeUltimaLectura = Duration.zero;
    try {
      final filas = await leerFilas();
      final firma = jsonEncode(filas);
      if (!controlador.isClosed && firma != ultimaFirma) {
        ultimaFirma = firma;
        controlador.add(convertir(filas));
      }
    } catch (error) {
      if (!controlador.isClosed && (esErrorFinal?.call(error) ?? false)) {
        controlador.addError(error);
      }
    } finally {
      leyendo = false;
      if (otraVez) {
        otraVez = false;
        unawaited(leer());
      }
    }
  }

  controlador = StreamController<T>(
    onListen: () {
      unawaited(leer());
      sondeo = Timer.periodic(respaldo, (_) {
        desdeUltimaLectura += respaldo;
        if (canalVivo && desdeUltimaLectura < respaldoConCanalVivo) return;
        unawaited(leer());
      });
      try {
        suscripcion = tiempoReal().listen(
          (_) {
            canalVivo = true;
            unawaited(leer());
          },
          onError: (_) => canalVivo = false,
          onDone: () => canalVivo = false,
        );
      } catch (_) {
        // Sin websocket queda el sondeo.
      }
    },
    onCancel: () {
      sondeo?.cancel();
      return suscripcion?.cancel();
    },
  );

  return controlador.stream;
}
