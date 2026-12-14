import 'conocimiento_macias.dart';
import 'conversacion_macias.dart';

/// El casino de MacIAs es un juego: fichas virtuales, sin dinero real.
///
/// Aqui se contesta lo que la gente pregunta alrededor de las apuestas
/// ("como gano en la ruleta", "quiero recuperar mis fichas", "no puedo
/// parar de jugar") sin animar a apostar, sin prometer trucos que no
/// existen y con cuidado cuando suena a que el juego se esta yendo de las
/// manos. Los numeros de ayuda no se dan: no se pudieron comprobar, y un
/// numero que no contesta es peor que ninguno.
abstract final class ApuestasMacias {
  static const _juegos = {
    'ruleta',
    'blackjack',
    'poker',
    'pesca',
    'casino',
    'fichas',
    'ficha',
    'apuesta',
    'apuestas',
    'apuesto',
    'apostar',
    'apostando',
    'apostamos',
    'tragamonedas',
    'jugando',
    'jugar',
  };

  static const _juegosDeMesa = {'ruleta', 'blackjack', 'poker', 'pesca'};

  static const _descontrol = [
    'no puedo parar',
    'no puedo dejar de jugar',
    'no paro de jugar',
    'no puedo dejar de apostar',
    'gastando mucho',
    'gaste mucho',
    'perdi todo',
    'perdi mucho',
    'perdi todas',
    'perdi todas mis',
    'recuperar mis',
    'recuperar lo',
    'recupero lo',
    'recuperarlo',
    'recupero mis',
    'todo o nada',
    'una ultima',
    'me endeude',
    'tengo una racha',
    'mi racha',
    'sigo jugando',
  ];

  /// Quiere entrar a jugar: "quiero jugar poker", "juguemos blackjack",
  /// "llevame a la ruleta". No cuenta si en realidad pregunta algo.
  static bool quiereJugar(List<String> palabras) {
    if (palabras.length > 8) return false;
    if (!palabras.any(_juegosDeMesa.contains)) return false;
    const pregunta = {
      'como',
      'reglas',
      'regla',
      'truco',
      'trucos',
      'ganar',
      'gano',
      'probabilidad',
      'paga',
      'cual',
      'cuanto',
      'trampa',
      'numero',
      'que',
      'apuesto',
      'apostar',
      'recuperar',
      'perdi',
    };
    if (palabras.any(pregunta.contains)) return false;
    const verbos = {
      'jugar',
      'juguemos',
      'juega',
      'llevame',
      'vamos',
      'quiero',
      'entremos',
      'entrar',
      'abre',
      'abrir',
      'ir',
      'jugamos',
    };
    return palabras.any(verbos.contains);
  }

  static RespuestaCharla? reglas(List<String> palabras, ContextoMacias c) {
    if (palabras.length > 10) return null;
    final junto = ' ${palabras.join(' ')} ';
    final pregunta =
        junto.contains(' reglas ') ||
        junto.contains(' como se juega ') ||
        junto.contains(' como jugar ') ||
        junto.contains(' como funciona ') ||
        junto.contains(' que es una escalera ');
    if (!pregunta) return null;
    if (palabras.contains('blackjack')) {
      return const RespuestaCharla(
        'En el blackjack tu meta es acercarte a **21** sin pasarte, y '
        'quedar por encima del crupier. Las figuras valen 10, el as vale 1 u '
        '11 y las demás cartas, su número. Puedes pedir carta o plantarte. '
        'Aquí las fichas son virtuales: es solo un juego.',
        intencion: 'juego:reglas',
      );
    }
    if (palabras.contains('poker')) {
      return const RespuestaCharla(
        'El póker de la mesa es Texas Hold\'em: cada quien recibe 2 cartas '
        'privadas y se ponen 5 en el centro. Gana la mejor mano de 5 cartas '
        'entre las tuyas y las de la mesa. En cada ronda puedes pasar, '
        'igualar, subir o retirarte. Las fichas son virtuales.',
        intencion: 'juego:reglas',
      );
    }
    if (palabras.contains('ruleta')) {
      return const RespuestaCharla(
        'La ruleta tiene los números del 0 al 36 y gira una bola: eliges '
        'dónde poner tus fichas (un número, rojo o negro, par o impar, '
        'docenas...) y gana lo que cae. Un número exacto paga 35 a 1, pero '
        'es el más difícil. Las fichas son virtuales.',
        intencion: 'juego:reglas',
      );
    }
    if (palabras.contains('escalera')) {
      return const RespuestaCharla(
        'La **escalera de color** son cinco cartas seguidas del mismo palo '
        '(por ejemplo, del 5 al 9 de corazones). Es una de las manos más '
        'altas del póker: solo la supera la escalera real, del 10 al as.',
        intencion: 'juego:reglas',
      );
    }
    return null;
  }

  /// Las preguntas y los desahogos alrededor de apostar. Null si no es de eso.
  static RespuestaCharla? responder(
    List<String> palabras,
    ContextoMacias c, {
    bool veniaDeApuestas = false,
  }) {
    if (palabras.isEmpty || palabras.length > 16) return null;
    // El saldo de Publicidad es otra cosa: lo explica su tema.
    if (palabras.contains('saldo')) return null;
    final junto = ' ${palabras.join(' ')} ';
    bool frase(String f) => junto.contains(' $f ');
    final habla = palabras.any(_juegos.contains);
    final sintoma = _descontrol.any(frase);
    if (!habla && !(veniaDeApuestas && sintoma)) return null;
    if (!sintoma &&
        !palabras.any(
          const {
            'ruleta',
            'blackjack',
            'poker',
            'casino',
            'fichas',
            'ficha',
            'apuesta',
            'apuestas',
            'apuesto',
            'apostar',
            'apostando',
            'tragamonedas',
          }.contains,
        ) &&
        !(palabras.contains('jugando') &&
            palabras.any(const {'plata', 'dinero', 'verdad'}.contains))) {
      return null;
    }

    if (sintoma ||
        frase('gastando mucho') ||
        (palabras.contains('apostando') && palabras.contains('mucho'))) {
      return RespuestaCharla(
        c.alguna(const [
          'Para un momento. Aquí las fichas son virtuales y perderlas no '
              'cuesta plata, pero el hecho de que te pese ya dice algo. Lo '
              'que sirve es parar un rato, no jugar para "arreglar" lo '
              'anterior: eso casi nunca sale bien. Si sientes que no puedes '
              'dejarlo, o estás gastando dinero de verdad en apuestas, cuéntaselo '
              'a alguien de confianza y busca ayuda profesional: tiene '
              'salida. Y si quieres hablarlo, aquí estoy.',
          'Gracias por decírmelo. Ojo: perder es parte del juego, y no hay '
              'jugada que "arregle" lo anterior. Lo mejor ahora es parar y '
              'descansar. Si te pasa que no puedes dejar de jugar, o hay '
              'plata real de por medio, habla con alguien de confianza o con '
              'un profesional: no es debilidad, es más común de lo que '
              'parece.',
        ]),
        intencion: 'charla:apuestas',
      );
    }
    if (frase('dinero real') ||
        frase('plata de verdad') ||
        frase('plata real') ||
        frase('ganar plata') ||
        frase('ganar dinero') ||
        frase('es seguro apostar') ||
        frase('apostar es seguro')) {
      return const RespuestaCharla(
        'En el casino de MacIAs no hay dinero real: las fichas son virtuales, '
        'no se compran ni se cambian por plata. Y fuera de aquí, apostar '
        'dinero de verdad no es una forma de ganar: a la larga la casa '
        'siempre gana. Esto es solo para pasar el rato.',
        intencion: 'charla:apuestas',
      );
    }
    if (frase('me prestas fichas') ||
        frase('mas fichas') ||
        frase('cuantas fichas') ||
        frase('mis fichas') ||
        frase('saldo a fichas') ||
        frase('saldo en fichas')) {
      return const RespuestaCharla(
        'Las fichas son virtuales y viven dentro del casino: ahí ves cuántas '
        'tienes. No se compran, no se prestan por el chat y no se cambian por '
        'dinero ni por el saldo de Publicidad, que es otra cosa.',
        intencion: 'charla:apuestas',
      );
    }
    if (frase('me conviene apostar') ||
        frase('apuesto todo') ||
        frase('a que numero le apuesto') ||
        frase('le apuesto') ||
        frase('apostar todo')) {
      return const RespuestaCharla(
        'Eso no te lo puedo aconsejar: no hay una jugada que "convenga". '
        'Cada giro y cada carta son azar, y nadie, ni yo, sabe lo que va a '
        'salir. Si juegas, que sea por el rato y con lo que no te importe '
        'perder: aquí son fichas virtuales.',
        intencion: 'charla:apuestas',
      );
    }
    // Trucos, numeros calientes, trampas, probabilidades.
    return RespuestaCharla(
      c.alguna(const [
        'No hay truco: en la ruleta cada giro empieza de cero, ningún número '
            'sale "más" que otro y no se puede adivinar cuál viene. Con las '
            'cartas pasa igual: se decide con juicio, pero el azar manda. '
            'Las fichas son virtuales y esto es solo para pasar el rato.',
        'Trucos no tengo, y no creas a quien te los venda: es azar. Lo único '
            'que puedes cuidar es cuánto juegas y que sea por diversión. '
            'Aquí las fichas son virtuales y no valen dinero.',
      ]),
      intencion: 'charla:apuestas',
    );
  }
}
