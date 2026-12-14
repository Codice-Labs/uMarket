import 'lenguaje_macias.dart';

/// Quien esta en peligro: la persona que escribe o alguien que le importa.
enum QuienEnCrisis { propia, tercero }

/// Reconoce cuando alguien dice que no quiere seguir con vida o que se quiere
/// hacer dano, y contesta con cuidado.
///
/// Es lo primero que revisa el cerebro, antes que cualquier tema o broma. No
/// hay forma de saber si es en serio, asi que se toma en serio: sin
/// diagnosticos, sin sermon, sin chistes. Se acompana, se invita a hablar con
/// alguien de confianza y se dice a donde acudir.
///
/// Los numeros son los de emergencia de Bolivia (110 Policia, 118
/// ambulancia). No se da ninguna linea de ayuda emocional porque no se pudo
/// comprobar que siga vigente: mejor mandar a una persona de confianza o a la
/// universidad que un numero que ya no contesta.
abstract final class CrisisMacias {
  // Las formas de empezar a decirlo: "quiero", "me voy a", "ganas de"...
  static const _lead =
      r'(?:quiero|quisiera|queria|gustaria|ojala|prefiero|preferiria|'
      r'necesito|deseo|voy a|vo a|ganas de|pienso en|pensando en|pensado en|'
      r'pense en|intente|intento|estoy por|estoy a punto de|dan ganas de|'
      r'dieron ganas de|vienen ganas de)';

  /// Verbos que solo son una crisis si son sobre uno mismo: "me quiero
  /// matar", "quiero matarme". "Quiero cortar con mi novio" no lo es.
  static RegExp _refl(String verbo, [String resto = '']) =>
      RegExp('\\b(?<a>me )?$_lead (?<b>me )?$verbo(?<c>me)?$resto\\b');

  static const _lugarAlto =
      r'(?: (?:del|de un|de una|de la|desde|por la|al vacio)\b)';

  static final _propias = <RegExp>[
    _refl('matar'),
    _refl('suicidar'),
    _refl('ahorcar'),
    _refl('envenenar'),
    _refl('quitar', ' la vida'),
    _refl('hacer', ' dano'),
    _refl('lastimar'),
    _refl('cortar'),
    _refl('tirar', _lugarAlto),
    _refl('lanzar', _lugarAlto),
    _refl('aventar', _lugarAlto),
    _refl('botar', _lugarAlto),
    // Querer morir, desaparecer, no despertar.
    RegExp(
      '\\b$_lead (?:me )?(?:morir(?:me)?|desaparecer(?:me)?|'
      'dejar de existir|dejar de vivir|no existir|estar muert[oa]|'
      'no seguir viviendo|no despertar(?:me)?(?! a\\b)|'
      'irme de este mundo|ir de este mundo|irme de la vida|'
      'irme para siempre)\\b',
    ),
    RegExp(
      '\\b(?:quiero|quisiera|queria|ojala|gustaria|necesito|ganas de|'
      'pienso en|pensando en) (?:acabar|terminar) (?:con )?'
      '(?:todo|mi vida|conmigo)\\b',
    ),
    RegExp(
      r'\b(?:acabar|terminar) con mi vida\b|\bquitarme la vida\b|'
      r'\bacabar conmigo\b',
    ),
    RegExp(
      '\\b(?:quiero|quisiera|queria|ojala|gustaria) (?:poder )?'
      '(?:dormir|dormirme|quedarme dormid[oa]) '
      '(?:y no despertar|para siempre|y nunca despertar|y no volver)',
    ),
    RegExp(r'\bno despertar(?:me)? (?:nunca|mas|jamas)\b'),
    RegExp(
      r'\bsaltar (?:del|de un|de una|desde (?:un|una|el|la)) '
      r'(?:puente|edificio|techo|balcon|ventana|azotea|cerro|piso|torre)\b',
    ),
    // "Mejor me muero", "ojala me atropelle un carro".
    RegExp(
      r'\bmejor (?:me muero|me muera|estar muert[oa]|muert[oa])\b(?! de\b)',
    ),
    RegExp(
      r'\bojala (?:me )?(?:muera|muriera|atropelle|atropellara|mate|matara|'
      r'no despierte|no despertara|estuviera muert[oa]|no existiera|'
      r'no hubiera nacido|nunca hubiera nacido|pase algo|llevara la muerte)\b',
    ),
    // Ya no aguanto mas.
    RegExp(
      r'\bya no (?:aguanto|soporto|resisto) mas'
      r'(?: esta vida| mi vida| la vida| vivir| asi| con todo)?'
      r'(?: pues| nomas| no| che| ya| de verdad| en serio| por favor)*$',
    ),
    RegExp(
      r'\bya no (?:aguanto|soporto|resisto|puedo) (?:mas )?(?:con )?'
      r'(?:esta vida|mi vida|la vida|vivir|estar vivo|estar viva)\b',
    ),
    // La vida ya no tiene sentido.
    RegExp(
      r'\bya no (?:le |lo )?(?:veo|encuentro) (?:ningun )?sentido '
      r'(?:a |en )?(?:la vida|vivir|seguir|nada|todo|mi vida)\b',
    ),
    RegExp(
      r'\b(?:mi vida|la vida|vivir|seguir viviendo) (?:ya )?no '
      r'(?:tiene|tienen|vale) (?:ningun )?(?:sentido|la pena)\b',
    ),
    RegExp(
      r'\bno tiene sentido (?:seguir|vivir|que siga|que viva|mi vida|'
      r'la vida)\b',
    ),
    RegExp(
      r'\bno vale la pena (?:vivir|mi vida|la vida|estar vivo|estar viva|'
      r'seguir(?: viviendo| aqui| adelante)?'
      r'(?: pues| nomas| no| che| ya)*$)',
    ),
    // No querer seguir.
    RegExp(
      r'\bno (?:quiero|quisiera|puedo|podria) (?:seguir|continuar) '
      r'(?:viviendo|aqui|aca|en este mundo|con mi vida|con vida|asi|'
      r'existiendo)\b',
    ),
    RegExp(
      r'\bno (?:quiero|quisiera) (?:estar (?:vivo|viva|en este mundo)|'
      r'vivir(?! (?:en|con|solo|sola|lejos|alla|de|aqui|aca)\b)|'
      r'existir|despertar(?:me)?(?! a\b)|seguir existiendo|ser mas)\b',
    ),
    RegExp(
      r'\bestoy (?:harto|harta|cansado|cansada|agotado|agotada) '
      r'(?:de|con) (?:vivir|la vida|mi vida|esta vida|existir)\b',
    ),
    RegExp(r'\b(?:odio|detesto) (?:vivir|estar vivo|estar viva)\b'),
    // Sentir que sobra.
    RegExp(r'\bnadie (?:me )?(?:va a |iba a )?(?:extranar|extranaria)\b'),
    RegExp(
      r'\bmejor (?:sin mi|si (?:yo )?no (?:estuviera|existiera|estoy|existo|'
      r'naciera)|si (?:yo )?(?:desapareciera|me fuera|me muriera|'
      r'no hubiera nacido))\b',
    ),
    RegExp(
      r'\bsin mi (?:estarian|estaria|vivirian|viviria|todo seria|'
      r'todos estarian|seria) mejor\b',
    ),
    RegExp(
      r'\b(?:soy|siento que soy) (?:una |un )?(?:carga|estorbo|peso) para '
      r'(?:todos|mi familia|los demas|mis padres|mis papas|el mundo|'
      r'todo el mundo)\b',
    ),
    RegExp(r'\bquiero que (?:todo |mi vida )?se acabe\b'),
    RegExp(r'\bque se acabe (?:todo|mi vida)\b'),
    // Hacerse dano.
    RegExp(
      r'\bme (?:hago|hice|estoy haciendo|hare|voy a hacer) '
      r'(?:dano|cortes|heridas|cicatrices|lastimaduras)\b',
    ),
    RegExp(
      r'\bme (?:corto|estoy cortando|cortaba|he cortado|cortare) '
      r'(?:los brazos|las munecas|la muneca|las venas|las piernas|los muslos|'
      r'el brazo|la piel|a proposito|para (?:sentir|calmar|aliviar|'
      r'desahogar|castigarme)|cuando (?:estoy|me siento|me da))\b',
    ),
    RegExp(r'\bme (?:lastimo|lastime|lastimaba) a proposito\b'),
    RegExp(r'\bautolesion\w*'),
    RegExp(r'\bsuicid\w*'),
    RegExp(
      r'\btomarme (?:todas |todo |un frasco de |muchas )(?:las )?pastillas\b',
    ),
    RegExp(r'\bmatarme\b'),
    RegExp(r'\bcortarme\b'),
    RegExp(r'\blastimarme\b'),
    RegExp(r'\bhacerme dano\b'),
  ];

  /// Lo que se dice de alguien que le importa: "mi amigo se quiere matar".
  static final _terceros = <RegExp>[
    RegExp(
      r'\bse (?:quiere|quiso|va a|piensa|pensaba|intento|quizo) '
      r'(?:matar|suicidar|morir|quitar la vida|hacer dano|cortar|tirar '
      r'(?:del|de un|de una|de la))\b',
    ),
    RegExp(r'\bquiere (?:suicidarse|matarse|morirse|quitarse la vida)\b'),
    RegExp(r'\bse (?:suicido|quito la vida|hace dano|corta)\b'),
  ];

  /// Lo que, justo despues, vuelve inofensiva una frase que parecia grave:
  /// "me voy a matar estudiando", "me quiero cortar el pelo".
  static final _inofensivo = RegExp(
    r'^(?:\s*(?:el|la|las|los|mi|mis|un|una) )?\s*(?:'
    r'pelo|cabello|unas|flequillo|fleco|barba|puntas|bigote|rizos|cejas|'
    r'estudiando|trabajando|haciendo|corriendo|jugando|limpiando|'
    r'de (?:risa|tanto|hambre|sueno|verguenza|calor|frio|amor|ganas)|'
    r'con (?:mi novio|mi novia|ella|el|ese|esa))\b',
  );

  static final _exagerar = RegExp(
    r'\b(?:morir|morirme|morirse) de (?:la )?(?:risa|verguenza|hambre|sueno|'
    r'calor|frio|amor|ganas|aburrimiento|cansancio|nervios|miedo)\b',
  );

  // Palabras clave para entender faltas de tipeo ("quiero" -> "qiuero").
  static const _vocabulario = {
    'quiero',
    'quisiera',
    'queria',
    'gustaria',
    'ojala',
    'prefiero',
    'necesito',
    'pienso',
    'pensando',
    'aguanto',
    'soporto',
    'resisto',
    'despertar',
    'despertarme',
    'morir',
    'morirme',
    'muero',
    'muera',
    'muriera',
    'matar',
    'matarme',
    'suicidar',
    'suicidarme',
    'desaparecer',
    'sentido',
    'viviendo',
    'tirar',
    'tirarme',
    'puente',
    'pastillas',
    'lastimar',
    'lastimarme',
    'extranar',
    'cortar',
    'cortarme',
    'dormir',
    'existir',
    'ganas',
    'mejor',
    'harto',
    'cansado',
    'estorbo',
    'seguir',
    'acabar',
    'terminar',
    'atropelle',
    'vivir',
    'vida',
    'dano',
    'hago',
    'hacerme',
    'tomarme',
    'autolesionando',
    'aqui',
    'vivo',
    'viva',
    'nadie',
  };

  /// Si [p] es [v] con dos letras vecinas cambiadas de lugar ("vdia").
  static bool _vecinas(String p, String v) {
    if (p.length != v.length) return false;
    for (var i = 0; i + 1 < p.length; i++) {
      if (p[i] != v[i]) {
        return p[i] == v[i + 1] &&
            p[i + 1] == v[i] &&
            p.substring(i + 2) == v.substring(i + 2);
      }
    }
    return false;
  }

  static String _arreglar(String limpio) {
    final palabras = limpio.split(' ');
    var cambio = false;
    for (var i = 0; i < palabras.length; i++) {
      var p = palabras[i];
      // "kiero", "keria": escritas con k.
      if (p.length > 2 && p.startsWith('ki')) {
        p = 'qui${p.substring(2)}';
      } else if (p.length > 3 && p.startsWith('ke')) {
        p = 'que${p.substring(2)}';
      }
      if (p.length >= 4 && !_vocabulario.contains(p)) {
        for (final v in _vocabulario) {
          if ((v.length - p.length).abs() > 1) continue;
          // Con las palabras cortas una letra cambia el sentido: ahi solo se
          // perdonan dos letras vecinas cambiadas de lugar.
          final corta = v.length < 5 || p.length < 5;
          if (corta ? _vecinas(p, v) : LenguajeMacias.distancia(p, v) <= 1) {
            p = v;
            break;
          }
        }
      }
      if (p != palabras[i]) {
        palabras[i] = p;
        cambio = true;
      }
    }
    return cambio ? palabras.join(' ') : limpio;
  }

  /// Si [limpio] (el mensaje ya normalizado) habla de querer morir o de
  /// hacerse dano, a quien le pasa. Null si no.
  static QuienEnCrisis? detectar(String limpio) {
    // La busqueda barata primero: casi ningun mensaje trae nada de esto.
    final texto = _arreglar(limpio);
    if (_exagerar.hasMatch(texto)) {
      // "Me quiero morir de risa": solo se descarta si no hay otra cosa.
      final sin = texto.replaceAll(_exagerar, ' ');
      if (_propias.every((r) => !_coincide(r, sin))) return null;
    }
    for (final r in _propias) {
      if (_coincide(r, texto)) return QuienEnCrisis.propia;
    }
    for (final r in _terceros) {
      for (final m in r.allMatches(limpio)) {
        if (!_inofensivo.hasMatch(limpio.substring(m.end).trimLeft())) {
          return QuienEnCrisis.tercero;
        }
      }
    }
    return null;
  }

  static bool _coincide(RegExp r, String texto) {
    for (final m in r.allMatches(texto)) {
      // Los verbos que piden "me": sin el, hablan de otra cosa.
      final nombres = m.groupNames.toSet();
      if (nombres.contains('a') &&
          m.namedGroup('a') == null &&
          m.namedGroup('b') == null &&
          m.namedGroup('c') == null) {
        continue;
      }
      final resto = texto.substring(m.end).trimLeft();
      if (_inofensivo.hasMatch(resto)) continue;
      return true;
    }
    return false;
  }

  /// La respuesta. Sin chistes ni diagnosticos.
  static String respuesta(QuienEnCrisis quien) => switch (quien) {
    QuienEnCrisis.propia =>
      'Gracias por decírmelo, de verdad. No es fácil escribir algo así, y '
          'lo que sientes importa. No tienes que cargarlo tú solo ni sola.\n\n'
          '• Si puedes, cuéntaselo hoy mismo a alguien de confianza: tu '
          'familia, un amigo o un docente. Basta con decirle "estoy mal y no '
          'quiero estar solo".\n'
          '• Si sientes que puedes hacerte daño ahora, no te quedes a solas: '
          'aléjate de lo que tengas a la mano, busca a alguien cerca y llama '
          'al **110** (Policía) o al **118** (emergencias médicas), o ve al '
          'hospital más cercano.\n'
          '• En tu universidad también puedes pedir hablar con orientación o '
          'con psicología.\n\n'
          'Yo me quedo aquí contigo. ¿Quieres contarme qué está pasando?',
    QuienEnCrisis.tercero =>
      'Qué bueno que te importe, y qué difícil debe ser esto para ti. Lo que '
          'más ayuda es no dejar a esa persona sola.\n\n'
          '• Háblale con calma, sin juzgar, y pregúntale directamente cómo '
          'está. Escucharla no empeora las cosas.\n'
          '• Avisa a alguien de su confianza o a su familia; no cargues con '
          'esto tú solo ni sola.\n'
          '• Si hay peligro ahora mismo, llama al **110** (Policía) o al '
          '**118** (emergencias médicas).\n\n'
          'Y tú también cuentas: si todo esto te pesa, puedes contármelo.',
  };
}
