import 'package:flutter/material.dart';

import '../logica/mesa_ruleta.dart';
import 'cartas_blackjack.dart';
import 'fichas_blackjack.dart';

/// Las mismas apuestas del paño, agrupadas para elegir sin apuntar a una línea.
final _grupos = <String, List<Apuesta>>{
  'Apuestas exteriores': [
    Apuesta.rojo(),
    Apuesta.negro(),
    Apuesta.par(),
    Apuesta.impar(),
    Apuesta.falta(),
    Apuesta.pasa(),
    for (var i = 0; i < 3; i++) Apuesta.docena(i),
    for (var i = 0; i < 3; i++) Apuesta.columna(i),
  ],
  'Plenos': [for (var n = 0; n <= 36; n++) Apuesta.pleno(n)],
  'Caballos': [
    for (var n = 1; n <= 3; n++) Apuesta.caballo(0, n),
    for (var n = 1; n <= 36; n++) ...[
      if (n % 3 != 0) Apuesta.caballo(n, n + 1),
      if (n <= 33) Apuesta.caballo(n, n + 3),
    ],
  ],
  'Calles y tríos': [
    Apuesta.trio(conElUno: true),
    Apuesta.trio(conElUno: false),
    for (var fila = 0; fila < 12; fila++) Apuesta.calle(fila),
  ],
  'Cuadros': [
    Apuesta.primerosCuatro(),
    for (var n = 1; n <= 32; n++)
      if (n % 3 != 0) Apuesta.cuadro(n),
  ],
  'Líneas': [for (var fila = 0; fila < 11; fila++) Apuesta.linea(fila)],
};

class SelectorApuestasRuleta extends StatefulWidget {
  const SelectorApuestasRuleta({required this.fichas, super.key});
  final int fichas;

  @override
  State<SelectorApuestasRuleta> createState() => _SelectorApuestasRuletaState();
}

class _SelectorApuestasRuletaState extends State<SelectorApuestasRuleta> {
  String? grupo;

  @override
  Widget build(BuildContext context) {
    final apuestas = _grupos[grupo];
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .82,
        child: Column(
          children: [
            Row(
              children: [
                if (grupo != null)
                  IconButton(
                    tooltip: 'Tipos de apuesta',
                    color: Colors.white,
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() => grupo = null),
                  )
                else
                  const SizedBox(width: 16),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      grupo ?? 'Elegir apuesta',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  color: Colors.white,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Apostar ${conMiles(widget.fichas)} fichas',
                  style: const TextStyle(
                    color: ColoresCarta.oroClaro,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                key: ValueKey(grupo),
                itemCount: apuestas?.length ?? _grupos.length,
                itemBuilder: (context, i) {
                  if (apuestas == null) {
                    final nombre = _grupos.keys.elementAt(i);
                    return ListTile(
                      textColor: Colors.white,
                      iconColor: ColoresCarta.oroClaro,
                      title: Text(nombre),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => setState(() => grupo = nombre),
                    );
                  }
                  final apuesta = apuestas[i];
                  return ListTile(
                    textColor: Colors.white,
                    title: Text(apuesta.nombre),
                    subtitle: Text(
                      'Paga ${apuesta.tipo.paga} a 1',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    onTap: () => Navigator.pop(context, apuesta),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
