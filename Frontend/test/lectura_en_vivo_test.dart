import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/elementos_compartidos/tiempo_real/lectura_en_vivo.dart';

/// Un servidor de mentira: cuenta las lecturas y devuelve [filas].
class _Servidor {
  var lecturas = 0;
  Object? filas = {'estado': 'solicitado'};
  Object? error;
  Completer<void>? frenar;

  Future<Object?> leer() async {
    lecturas++;
    if (frenar case final freno?) await freno.future;
    if (error case final e?) throw e;
    return filas;
  }
}

void main() {
  late _Servidor servidor;
  late StreamController<Object?> canal;
  late List<Object?> emitidos;
  late List<Object> errores;
  late StreamSubscription<Object?> suscripcion;

  void escuchar({bool Function(Object)? esErrorFinal}) {
    suscripcion = lecturaEnVivo<Object?>(
      leerFilas: servidor.leer,
      convertir: (filas) => filas,
      tiempoReal: () => canal.stream,
      respaldo: const Duration(seconds: 2),
      respaldoConCanalVivo: const Duration(seconds: 15),
      esErrorFinal: esErrorFinal,
    ).listen(emitidos.add, onError: errores.add);
  }

  setUp(() {
    servidor = _Servidor();
    canal = StreamController<Object?>();
    emitidos = [];
    errores = [];
  });

  testWidgets('con el canal caido sondea cada 2 s, como antes', (tester) async {
    escuchar();
    await tester.pump();
    expect(servidor.lecturas, 1);
    await tester.pump(const Duration(seconds: 10));
    expect(servidor.lecturas, 6);
    unawaited(suscripcion.cancel());
  });

  testWidgets('no vuelve a emitir si los datos no cambiaron', (tester) async {
    escuchar();
    await tester.pump(const Duration(seconds: 10));
    expect(emitidos, hasLength(1));

    servidor.filas = {'estado': 'aceptado'};
    await tester.pump(const Duration(seconds: 2));
    expect(emitidos, [
      {'estado': 'solicitado'},
      {'estado': 'aceptado'},
    ]);
    unawaited(suscripcion.cancel());
  });

  testWidgets('con el canal vivo el respaldo pasa cada 15 s', (tester) async {
    escuchar();
    await tester.pump();
    canal.add([]); // El canal conecta y entrega.
    await tester.pump();
    final tras = servidor.lecturas;

    await tester.pump(const Duration(seconds: 12));
    expect(servidor.lecturas, tras, reason: 'sin sondeos con el canal vivo');

    await tester.pump(const Duration(seconds: 4));
    expect(servidor.lecturas, tras + 1, reason: 'el respaldo no se apaga');
    unawaited(suscripcion.cancel());
  });

  testWidgets('un aviso del canal lee y emite al instante', (tester) async {
    escuchar();
    await tester.pump();
    servidor.filas = {'estado': 'aceptado'};
    canal.add([]);
    await tester.pump();
    expect(emitidos.last, {'estado': 'aceptado'});
    unawaited(suscripcion.cancel());
  });

  testWidgets('si el canal se cae, vuelve al sondeo corto', (tester) async {
    escuchar();
    await tester.pump();
    canal.add([]);
    await tester.pump();
    canal.addError(StateError('websocket'));
    await tester.pump();
    final tras = servidor.lecturas;
    await tester.pump(const Duration(seconds: 2));
    expect(servidor.lecturas, tras + 1);
    unawaited(suscripcion.cancel());
  });

  testWidgets('nunca hay dos lecturas a la vez', (tester) async {
    servidor.frenar = Completer<void>();
    escuchar();
    await tester.pump();
    canal.add([]);
    canal.add([]);
    await tester.pump();
    expect(servidor.lecturas, 1, reason: 'los avisos esperan a la lectura');

    final freno = servidor.frenar!;
    servidor.frenar = null;
    freno.complete();
    await tester.pump();
    expect(servidor.lecturas, 2, reason: 'y se juntan en una sola');
    unawaited(suscripcion.cancel());
  });

  testWidgets('solo los errores finales llegan a la pantalla', (tester) async {
    servidor.error = Exception('red');
    escuchar(esErrorFinal: (e) => e.toString().contains('CHAT_CERRADO'));
    await tester.pump();
    expect(errores, isEmpty);

    servidor.error = Exception('CHAT_CERRADO');
    await tester.pump(const Duration(seconds: 2));
    expect(errores, hasLength(1));
    unawaited(suscripcion.cancel());
  });
}
