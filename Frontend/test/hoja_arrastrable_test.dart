import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:upsa_eat/elementos_compartidos/estructuras_aplicacion/hoja_arrastrable.dart';

/// La hoja de «Crear publicación»: se cierra arrastrándola, vuelve si el
/// arrastre fue corto y no deja hueco cuando el contenido es bajo.
void main() {
  late AnimationController animacion;

  Future<void> abrir(WidgetTester tester, {double altoContenido = 300}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Anfitrion(
          alCrear: (c) => animacion = c,
          altoContenido: altoContenido,
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('mide lo que su contenido, sin hueco abajo', (tester) async {
    await abrir(tester);
    final alto = tester.getSize(find.byType(HojaArrastrable)).height;
    expect(alto, 300 + 22, reason: 'contenido + asa');
  });

  testWidgets('nunca pasa el 78 % de la pantalla', (tester) async {
    await abrir(tester, altoContenido: 5000);
    final pantalla =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final alto = tester.getSize(find.byType(HojaArrastrable)).height;
    expect(alto, lessThanOrEqualTo(pantalla * .78 + .5));
  });

  testWidgets('un arrastre corto vuelve a su sitio', (tester) async {
    await abrir(tester);
    await tester.timedDrag(
      find.byKey(const ValueKey('asa-prueba')),
      const Offset(0, 60),
      const Duration(milliseconds: 600),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HojaArrastrable), findsOneWidget);
    expect(animacion.value, 1);
  });

  testWidgets('arrastrar más de la mitad la cierra', (tester) async {
    await abrir(tester);
    await tester.timedDrag(
      find.byKey(const ValueKey('asa-prueba')),
      const Offset(0, 220),
      const Duration(milliseconds: 800),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HojaArrastrable), findsNothing);
  });

  testWidgets('un lanzamiento rápido hacia abajo la cierra', (tester) async {
    await abrir(tester);
    await tester.fling(
      find.byKey(const ValueKey('asa-prueba')),
      const Offset(0, 80),
      1500,
    );
    await tester.pumpAndSettle();
    expect(find.byType(HojaArrastrable), findsNothing);
  });

  testWidgets('un PopScope que no deja salir la mantiene abierta', (
    tester,
  ) async {
    await abrir(tester);
    await tester.tap(find.text('proteger'));
    await tester.pump();
    await tester.fling(
      find.byKey(const ValueKey('asa-prueba')),
      const Offset(0, 80),
      1500,
    );
    await tester.pumpAndSettle();
    expect(find.byType(HojaArrastrable), findsOneWidget);
    expect(animacion.value, 1, reason: 'vuelve a su sitio');
  });
}

class _Anfitrion extends StatefulWidget {
  const _Anfitrion({required this.alCrear, required this.altoContenido});

  final ValueChanged<AnimationController> alCrear;
  final double altoContenido;

  @override
  State<_Anfitrion> createState() => _AnfitrionState();
}

class _AnfitrionState extends State<_Anfitrion>
    with SingleTickerProviderStateMixin {
  late final _animacion = BottomSheet.createAnimationController(this);

  @override
  void initState() {
    super.initState();
    widget.alCrear(_animacion);
  }

  @override
  void dispose() {
    _animacion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          enableDrag: false,
          transitionAnimationController: _animacion,
          builder: (_) => HojaArrastrable(
            animacion: _animacion,
            child: _Contenido(alto: widget.altoContenido),
          ),
        ),
        child: const Text('abrir'),
      ),
    ),
  );
}

class _Contenido extends StatefulWidget {
  const _Contenido({required this.alto});

  final double alto;

  @override
  State<_Contenido> createState() => _ContenidoState();
}

class _ContenidoState extends State<_Contenido> {
  bool _protegido = false;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_protegido,
    child: SingleChildScrollView(
      child: SizedBox(
        height: widget.alto,
        child: Column(
          children: [
            SizedBox(
              key: const ValueKey('asa-prueba'),
              height: 60,
              width: double.infinity,
              child: TextButton(
                onPressed: () => setState(() => _protegido = true),
                child: const Text('proteger'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
