import 'conocimiento_macias.dart';
import 'conversacion_macias.dart';

/// El habla de acá: chango, paja, farra, trufi, chuta...
///
/// Es lo ultimo que se prueba: si el mensaje no era una pregunta que MacIAs
/// sepa, pero trae una palabra de la jerga boliviana, se contesta como lo
/// haria otro estudiante, en vez de decir que no se entendio. No se inventa
/// nada: se reconoce de que habla la persona y se le sigue la conversacion.
abstract final class JergaMacias {
  static const _grupos = <_Grupo>[
    _Grupo(
      palabras: {'yesca', 'cobre', 'pelado', 'pelada', 'misio', 'misia'},
      frases: ['sin un cobre', 'ni un cobre', 'ni un peso', 'ni para un api'],
      respuestas: [
        'Uf, mes de aguantarse, ¿no? Lo que sí: en U market hay cosas '
            'baratas del campus, y si te sobra tiempo, también puedes '
            'vender algo tuyo.',
        'Pucha, así andamos a veces. Anota en qué se te va la plata una '
            'semana: casi siempre aparece un gasto escondido.',
      ],
    ),
    _Grupo(
      palabras: {'paja', 'flojera', 'fiaca'},
      frases: ['me da paja', 'que paja'],
      respuestas: [
        'La paja es traicionera, ¿no? Truco: prométete solo 10 minutos. '
            'Casi siempre, cuando empiezas, sigues.',
        'Te entiendo, hay días de pura paja. Empieza por lo más chico que '
            'tengas pendiente y el resto se acomoda.',
      ],
    ),
    _Grupo(
      palabras: {'farra', 'farrear', 'boliche', 'boliches', 'jarana'},
      frases: ['salir de farra', 'de farra'],
      respuestas: [
        'Qué bien, a despejarse un poco. Cuídate, vuelve entero y dile al '
            'examen que se espere hasta el lunes.',
        '¡Dale, disfruta! Solo cuida tu plata y tu celular, y avísale a '
            'alguien de confianza a dónde vas.',
      ],
    ),
    _Grupo(
      palabras: {'trufi', 'trufis', 'micro', 'micros', 'minibus', 'flota'},
      frases: [],
      respuestas: [
        'De las rutas del trufi y del micro no sé nada: no tengo mapas ni '
            'horarios. Para llegar a la UPSA, pregúntales a tus compañeros '
            'que vengan por tu zona, o mira una app de mapas.',
      ],
    ),
    _Grupo(
      palabras: {
        'saltena',
        'saltenas',
        'chicharron',
        'charque',
        'cunape',
        'silpancho',
        'majadito',
        'api',
        'pastel',
        'anticucho',
        'tucumana',
        'tucumanas',
      },
      frases: [],
      respuestas: [
        'Uf, se me hace agua la boca. Y eso que no tengo boca. Si quieres '
            'comer algo del campus, en el inicio de U market está la '
            'categoría **Comida**.',
        'Qué antojo. Para comer rico sin salir del campus, mira la '
            'categoría **Comida** en el inicio de la app.',
      ],
    ),
    _Grupo(
      palabras: {'malito', 'malita'},
      frases: [],
      respuestas: [
        'Tranqui, no soy malito: aquí estoy para ayudarte. ¿Qué pasó?',
      ],
    ),
    _Grupo(
      palabras: {'sonso', 'sonsa', 'tonto', 'tonta', 'zonzo'},
      frases: [],
      respuestas: [
        'Jaja, nos pasa a todos. Lo importante es que se pueda arreglar: '
            '¿qué hace falta?',
      ],
    ),
    _Grupo(
      palabras: {'guayabo', 'chaqui', 'resaca', 'cruda'},
      frases: [],
      respuestas: [
        'Agua, mucha agua, algo liviano de comer y dormir. Y la próxima, '
            'con calma.',
      ],
    ),
    _Grupo(
      palabras: {'chuta', 'pucha', 'puchas', 'asu', 'caramba', 'rayos'},
      frases: ['ya fue'],
      respuestas: [
        'Pucha, ¿qué pasó? Cuéntame, que de repente tiene arreglo.',
        'Uy, ¿tan mal? Cuéntame y vemos qué se puede hacer.',
      ],
    ),
    _Grupo(
      palabras: {'macana', 'macanas', 'bronca', 'embrollo', 'lio'},
      frases: [],
      respuestas: [
        'Uy, qué mal rato. Respira y cuéntame qué pasó; muchas macanas se '
            'arreglan con una buena charla.',
        'Te entiendo, da bronca. Cuéntame cómo fue y vemos por dónde '
            'salir.',
      ],
    ),
    _Grupo(
      palabras: {'pesado', 'pesada', 'pesados', 'jodon', 'jodona', 'jodones'},
      frases: [],
      respuestas: [
        'Qué pesado, sí. A veces ayuda contárselo a alguien: aquí estoy '
            'para escucharte.',
      ],
    ),
    _Grupo(
      palabras: {
        'chango',
        'changa',
        'changos',
        'changas',
        'cunumi',
        'cunumis',
        'wawa',
        'pata',
        'patas',
        'jermu',
        'jerma',
        'flaca',
        'flaco',
        'camba',
        'cambas',
        'colla',
        'collas',
      },
      frases: [],
      respuestas: [
        'Jaja, así se habla por acá. Cuéntame más, ¿qué pasó con eso?',
        '¿Ah sí? Sigue contando, que me interesa.',
      ],
    ),
    _Grupo(
      palabras: {'jailon', 'jailona', 'jailones'},
      frases: [],
      respuestas: ['Jaja, qué jailón, sí. ¿Y qué más? Cuéntame.'],
    ),
    _Grupo(
      palabras: {'chevere', 'chebere'},
      frases: ['ta bien', 'de una', 'al toque', 'ya pues', 'al pepe'],
      respuestas: [
        '¡Dale, pues! ¿Seguimos?',
        '¡Al toque! ¿En qué más te ayudo?',
        'Chévere. Dime nomás qué sigue.',
      ],
    ),
    _Grupo(
      palabras: {'onda'},
      frases: ['que onda'],
      respuestas: [
        'Todo tranqui por acá, ¿y tú qué cuentas?',
        '¡Qué onda! Aquí, listo para lo que necesites.',
      ],
    ),
  ];

  /// Si el mensaje trae jerga de acá, una respuesta que le sigue la
  /// conversacion. Null si no.
  static RespuestaCharla? responder(List<String> palabras, ContextoMacias c) {
    if (palabras.isEmpty || palabras.length > 16) return null;
    final junto = ' ${palabras.join(' ')} ';
    for (final g in _grupos) {
      final porPalabra = palabras.any(g.palabras.contains);
      final porFrase = g.frases.any((f) => junto.contains(' $f '));
      if (porPalabra || porFrase) {
        return RespuestaCharla(
          c.alguna(g.respuestas),
          intencion: 'charla:jerga',
        );
      }
    }
    return null;
  }
}

class _Grupo {
  const _Grupo({
    required this.palabras,
    required this.frases,
    required this.respuestas,
  });

  final Set<String> palabras;
  final List<String> frases;
  final List<String> respuestas;
}
