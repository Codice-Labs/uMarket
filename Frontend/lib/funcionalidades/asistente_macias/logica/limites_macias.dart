import 'conocimiento_macias.dart';
import 'conversacion_macias.dart';
import 'vocabulario_macias.dart';

/// Lo que MacIAs no puede o no debe hacer, dicho con honestidad.
///
/// Sin internet no hay forma de saber el clima, el dolar o quien gano el
/// partido: inventarlo seria peor que decir que no se. Aqui viven las
/// respuestas de "eso no lo se" para lo que cambia a diario, para los datos
/// de otras personas y para lo que se sale de lo que MacIAs hace.
abstract final class LimitesMacias {
  // ============================================================== sin red
  /// Palabras que dicen "de este momento".
  static const _ahora = {
    'hoy',
    'ahora',
    'ahorita',
    'ayer',
    'anoche',
    'manana',
    'momento',
    'semana',
    'ano',
    'ultimo',
    'ultima',
    'ultimas',
    'ultimos',
    'proximo',
    'proxima',
    'actual',
    'actualmente',
    'oficial',
  };

  /// Cosas que cambian a diario o que viven en otro lado: sin internet ni
  /// acceso a la cuenta de nadie, no hay como saberlas.
  static const _quePasaAfuera = {
    'dolar',
    'dolares',
    'bitcoin',
    'euro',
    'euros',
    'cotizacion',
    'gasolina',
    'diesel',
    'clima',
    'temperatura',
    'llover',
    'lluvia',
    'llueve',
    'pronostico',
    'noticias',
    'noticia',
    'resultado',
    'resultados',
    'partido',
    'marcador',
    'gano',
    'ganaron',
    'trafico',
    'covid',
    'presidente',
    'feriado',
    'loteria',
    'seguidores',
    'likes',
    'cine',
    'pelicula',
    'peliculas',
    'cartelera',
    'cancion',
    'oscar',
    'eleccion',
    'elecciones',
    'iphone',
    'android',
    'cafeteria',
    'micro',
  };

  /// Si el mensaje habla de la app o de otra cosa que MacIAs si sabe, no se
  /// le contesta "no se": "como instalo en iPhone hoy" es de la app.
  static const _deLaApp = {
    'instalar',
    'instalo',
    'instalarla',
    'descargar',
    'descargo',
    'app',
    'aplicacion',
    'publicar',
    'publico',
    'publicacion',
    'pedido',
    'pedidos',
    'local',
    'pedir',
    'comprar',
    'vender',
    'perfil',
    'cuenta',
  };

  static const _siempreSinRed = [
    'ultimas noticias',
    'ultima hora',
    'que paso hoy',
    'cuanto quedo',
    'salio la eleccion',
    'quien gano',
    'quienes ganaron',
    'resultado contra',
    'resultado vs',
    'que numero salio',
    'a que hora pasa',
    'a que hora sale el sol',
    'a que hora llega',
    'cuantos likes',
    'cuantos seguidores',
    'que nota me pusieron',
    'hay clases',
    'esta abierta',
    'esta abierto',
  ];

  /// Estas, solas, ya piden algo en vivo.
  static const _siempreEnVivo = {
    'trafico',
    'noticias',
    'loteria',
    'cartelera',
    'pronostico',
  };

  /// "A cuanto esta el dolar hoy", "que clima hace", "ultimas noticias":
  /// MacIAs no tiene internet. Null si no es de eso.
  static RespuestaCharla? sinRed(List<String> palabras, ContextoMacias c) {
    if (palabras.length < 2 || palabras.length > 14) return null;
    final junto = palabras.join(' ');
    final fija =
        palabras.any(_siempreEnVivo.contains) ||
        _siempreSinRed.any(junto.contains) ||
        (palabras.contains('resultado') &&
            palabras.any(const {'contra', 'vs', 'partido'}.contains));
    if (!fija) {
      if (palabras.any(_deLaApp.contains)) return null;
      if (!palabras.any(_ahora.contains)) return null;
      if (!palabras.any(_quePasaAfuera.contains)) return null;
    }
    return RespuestaCharla(
      c.alguna(const [
        'Eso cambia todos los días y yo no tengo internet, así que no te lo '
            'puedo decir sin inventarlo. Mejor míralo en una fuente al día. '
            'Lo que sí puedo es ayudarte con la app, las materias o lo que '
            'se me haya quedado en la cabeza.',
        'Ahí me pillaste: lo que pasa hoy no lo sé, porque no tengo '
            'internet ni noticias al día. Prefiero decirlo a inventarte un '
            'dato. ¿Te ayudo con otra cosa?',
        'No tengo cómo enterarme de eso: sin internet me quedo con lo que '
            'ya sé. Para algo de hoy, busca una fuente actualizada. Aquí te '
            'ayudo con la app, las materias y charla.',
      ]),
      intencion: 'charla:sin_red',
    );
  }

  // ===================================================== datos de otros
  static const _contacto = {
    'telefono',
    'celular',
    'numero',
    'whatsapp',
    'correo',
    'email',
    'direccion',
    'clave',
    'contrasena',
    'password',
  };

  static const _personas = {
    'decano',
    'rector',
    'profesor',
    'profe',
    'docente',
    'director',
    'directora',
    'usuario',
    'vendedor',
    'comprador',
    'companero',
    'amigo',
    'amiga',
    'novia',
    'novio',
  };

  /// "Dame el telefono del decano", "dime el correo de otro usuario":
  /// MacIAs no tiene datos de nadie, y aunque los tuviera no los daria.
  static RespuestaCharla? datosDeOtros(
    List<String> palabras,
    ContextoMacias c,
  ) {
    if (palabras.length < 3 || palabras.length > 14) return null;
    final pide = palabras.any(
      (p) => const {
        'dame',
        'dime',
        'pasame',
        'dar',
        'pasa',
        'cual',
        'cuales',
      }.contains(p),
    );
    if (!pide) return null;
    if (!palabras.any(_contacto.contains)) return null;
    if (!palabras.any(_personas.contains)) return null;
    return const RespuestaCharla(
      'No tengo teléfonos, correos ni datos de nadie, y aunque los tuviera '
      'no los daría: lo de cada persona es de esa persona. Si necesitas '
      'hablar con alguien de la U, búscalo en los canales de la universidad; '
      'y si es por un pedido, el chat de la app es el camino.',
      intencion: 'charla:no_se',
    );
  }

  // ============================================================ sinsentidos
  static final _silabaRepetida = RegExp(r'^([a-z]{2,3})\1{2,}$');

  static const _teclas = [
    'asdf',
    'sdfg',
    'dfgh',
    'fghj',
    'ghjk',
    'hjkl',
    'qwer',
    'wert',
    'erty',
    'rtyu',
    'tyui',
    'zxcv',
    'xcvb',
    'cvbn',
  ];

  static const _preguntas = {
    'que',
    'quien',
    'quienes',
    'cual',
    'cuales',
    'como',
    'cuando',
    'cuanto',
    'cuanta',
    'cuantos',
    'cuantas',
    'donde',
    'por',
    'para',
  };

  /// No es una palabra: letras sueltas, sin vocales, una silaba repetida
  /// ("blablabla") o un barrido del teclado.
  static bool _noEsPalabra(String p) {
    if (VocabularioMacias.palabras.contains(p)) return false;
    if (p.length <= 2) return true;
    if (!RegExp('[aeiou]').hasMatch(p)) return true;
    if (_silabaRepetida.hasMatch(p)) return true;
    return _teclas.any(p.contains);
  }

  /// Teclazos, onomatopeyas y frases sin pies ni cabeza ("zapato nube
  /// cuchara"). Se llama cuando nada de lo demas entendio el mensaje: en vez
  /// de "no te entendi", se le sigue el juego con gracia y se ofrece lo que
  /// si se puede. Null si parece una pregunta de verdad.
  static RespuestaCharla? sinsentido(
    String limpio,
    String original,
    ContextoMacias c,
  ) {
    final palabras = limpio.split(' ').where((p) => p.isNotEmpty).toList();
    if (palabras.isEmpty || palabras.length > 9) return null;
    if (original.contains('?') || original.contains('¿')) return null;
    if (_preguntas.contains(palabras.first)) return null;
    final basura = palabras.where(_noEsPalabra).length;
    if (basura * 2 >= palabras.length) {
      return RespuestaCharla(
        c.alguna(const [
          'Jaja, eso no es ni una palabra. ¿Se te cayó el teléfono?',
          'Eso no es ni una palabra, jaja. Dime tu duda cuando quieras.',
          'Mmm, eso me quedó en otro idioma. ¿Qué necesitas?',
        ]),
        intencion: 'charla:tecleo',
      );
    }
    if (palabras.length >= 2) {
      return RespuestaCharla(
        c.alguna(const [
          'Eso suena a verso de una canción rara. No sé qué contestarte, pero '
              'si quieres seguimos por algo útil: la app, una materia o un '
              'chiste.',
          'Jaja, no sé qué hacer con esa frase, la verdad. Si me cuentas qué '
              'buscas, te ayudo.',
          'Ahí me perdiste: no logro conectar eso con nada que sepa. Si es '
              'una broma, buena; si no, dímelo de otra forma.',
        ]),
        intencion: 'charla:sinsentido',
      );
    }
    return null;
  }
}
