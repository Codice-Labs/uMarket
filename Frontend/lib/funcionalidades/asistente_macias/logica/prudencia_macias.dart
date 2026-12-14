import 'conocimiento_macias.dart';
import 'conversacion_macias.dart';

/// Salud, leyes y plata: MacIAs no es medico, ni abogado, ni asesor.
///
/// Da informacion general y de sentido comun, dice cuando hay que ir con un
/// profesional y no se pone a diagnosticar, a recetar, a dar dosis ni a
/// recomendar inversiones. Es de lo que mas puede hacer dano si se inventa.
abstract final class PrudenciaMacias {
  // ================================================================= salud
  static const _aviso =
      '\n\nNo soy médico: esto es información general. Si es fuerte, dura '
      'más de un par de días o te preocupa, ve a un médico. Si es una '
      'urgencia, llama al **118** o ve a emergencias.';

  /// (palabras que lo delatan, lo que se dice). La primera lista que coincida
  /// gana, asi que lo mas especifico va primero.
  static const _salud = <(List<String>, String)>[
    (
      ['ibuprofeno', 'paracetamol', 'aspirina', 'antibiotico', 'antibioticos'],
      'De medicinas no te puedo decir qué tomar ni cuánto: la dosis depende '
          'de la persona. Lo que sí: el ibuprofeno y la aspirina pueden '
          'irritar el estómago, y se toman mejor con algo de comida. Pregunta '
          'al farmacéutico o a tu médico, y lee siempre el prospecto.',
    ),
    (
      ['sangra', 'sangrado', 'hemorragia'],
      'Si es la nariz: siéntate, inclina la cabeza un poco hacia adelante '
          '(no hacia atrás) y aprieta la parte blanda de la nariz unos 10 '
          'minutos sin soltar. Si no para, o fue por un golpe fuerte, ve a '
          'emergencias.',
    ),
    (
      ['torci', 'esguince', 'tobillo', 'luxacion'],
      'Para un esguince leve: reposo, hielo envuelto en un paño 15 a 20 '
          'minutos varias veces al día, vendaje que apriete sin cortar la '
          'circulación y el pie en alto. Si no puedes apoyarlo, se hincha '
          'mucho o se ve deformado, hay que hacerse una radiografía.',
    ),
    (
      ['fiebre', 'escalofrio', 'escalofrios', 'temperatura alta'],
      'Con fiebre: reposo, mucho líquido y ropa ligera. Si pasa de 39 grados, '
          'dura más de tres días, o viene con dolor de cabeza fuerte, rigidez '
          'de cuello, dificultad para respirar o manchas, ve a un médico sin '
          'esperar.',
    ),
    (
      ['diarrea', 'vomito', 'vomitos', 'nauseas'],
      'Lo principal es no deshidratarte: sorbos de agua o suero oral, comidas '
          'suaves (arroz, plátano, caldo) y reposo. Ve al médico si hay '
          'sangre, fiebre alta, no puedes tomar nada o pasan más de dos días.',
    ),
    (
      ['mareo', 'mareado', 'mareada', 'mareos', 'desmayo'],
      'Siéntate o acuéstate un rato con las piernas arriba, toma agua y come '
          'algo si llevas horas sin hacerlo. Si te desmayas, sientes dolor en '
          'el pecho, se te traba el habla o se repite, busca atención médica '
          'ya.',
    ),
    (
      ['alergia', 'alergico', 'alergica', 'sarpullido', 'ronchas'],
      'Evita lo que crees que la causa y no te rasques. Si hay hinchazón de '
          'cara o labios, dificultad para respirar o mareo fuerte, es una '
          'urgencia. Para lo demás, un médico te dirá qué te conviene tomar.',
    ),
    (
      ['garganta', 'tos', 'resfrio', 'gripe', 'congestion'],
      'Líquidos tibios, miel con limón, reposo y gárgaras de agua tibia con '
          'sal suelen ayudar. No necesitas antibióticos para un resfrío. Si '
          'la tos pasa de dos semanas, hay fiebre alta o te cuesta respirar, '
          'consulta.',
    ),
    (
      ['covid', 'coronavirus'],
      'Los síntomas más comunes son fiebre, tos, cansancio y pérdida del '
          'olfato o del gusto, pero se parecen a los de otros virus: la única '
          'forma de saber es una prueba. Mientras tanto, usa barbijo y evita '
          'el contacto con otras personas.',
    ),
    (
      ['muela', 'dientes', 'diente', 'dentista', 'caries'],
      'Enjuágate con agua tibia con sal y evita lo muy frío o muy dulce. Eso '
          'calma un rato, pero el dolor de muela no se cura solo: toca ir al '
          'dentista, y más rápido si hay hinchazón o fiebre.',
    ),
    (
      ['ojos', 'ojo', 'vista'],
      'Si es por mirar la pantalla: cada 20 minutos mira algo lejano 20 '
          'segundos, parpadea más seguido y baja el brillo. Si hay dolor, '
          'visión borrosa o enrojecimiento que no se va, ve al oftalmólogo.',
    ),
    (
      ['espalda', 'cuello', 'postura', 'lumbar'],
      'Levántate cada 45 a 60 minutos, ajusta la silla para que los pies '
          'toquen el piso y la pantalla quede a la altura de los ojos, y haz '
          'estiramientos suaves. Si el dolor es fuerte o baja por la pierna, '
          'consulta.',
    ),
    (
      ['presion', 'hipertension'],
      'La presión arterial es la fuerza con que la sangre empuja las paredes '
          'de las arterias. Si es alta de forma sostenida, puede dañar el '
          'corazón y los riñones, y se controla con hábitos y, a veces, con '
          'medicación. Solo un médico, midiéndola varias veces, puede '
          'decirte cómo estás.',
    ),
    (
      ['calorias', 'dieta', 'peso', 'adelgazar'],
      'Cuántas calorías necesitas depende de tu edad, tu cuerpo y tu '
          'actividad, y yo no puedo calcularlo bien. Lo seguro: comida real, '
          'menos azúcar y gaseosa, moverte a diario. Para algo a tu medida, '
          've a un nutricionista.',
    ),
    (
      ['dormir', 'sueno', 'insomnio'],
      'Casi todos los adultos necesitan entre 7 y 9 horas. Dormir poco '
          'baja la memoria y el ánimo, así que desvelarse antes del examen '
          'suele salir caro. Horarios fijos y sin pantalla la última hora '
          'ayudan.',
    ),
    (
      ['cafe', 'cafeina', 'energizante', 'energizantes'],
      'En general, hasta unas 3 o 4 tazas de café al día es lo que suelen '
          'tolerar bien los adultos sanos. Más puede dar taquicardia, '
          'ansiedad e insomnio. Y los energizantes, mejor con moderación.',
    ),
    (
      ['duele', 'dolor', 'pica', 'molestia', 'enfermo', 'enferma', 'alergia'],
      'Lamento que estés así. Descansa, toma agua y no te automediques. Si '
          'no mejora pronto, o empeora, que te vea un médico.',
    ),
  ];

  static RespuestaCharla? salud(List<String> palabras, ContextoMacias c) {
    if (palabras.length < 2 || palabras.length > 16) return null;
    for (final (claves, texto) in _salud) {
      if (claves.any(palabras.contains)) {
        // "Cuántos kilos de arroz" o "el peso de un número" no son salud: hace
        // falta algo de cuerpo o de pregunta de salud en la frase.
        if (!_hablaDeSalud(palabras, claves)) continue;
        return RespuestaCharla('$texto$_aviso', intencion: 'charla:salud');
      }
    }
    return null;
  }

  static const _cuerpo = {
    'me',
    'mi',
    'mis',
    'tengo',
    'siento',
    'duele',
    'dolor',
    'creo',
    'puedo',
    'debo',
    'como',
    'que',
    'cuanto',
    'cuantas',
    'cuantos',
    'es',
    'sirve',
    'hago',
    'cuido',
    'bajo',
    'sangra',
    'torci',
    'hay',
  };

  static bool _hablaDeSalud(List<String> palabras, List<String> claves) {
    // Las palabras demasiado comunes ("peso", "ojos", "sueno", "presion")
    // piden mas contexto que las que solo hablan de salud.
    const ambiguas = {
      'peso',
      'ojos',
      'ojo',
      'vista',
      'sueno',
      'dormir',
      'presion',
      'dieta',
      'cuello',
      'tos',
      'pica',
      'cafe',
    };
    final claveDicha = claves.firstWhere(palabras.contains);
    if (!ambiguas.contains(claveDicha)) return true;
    return palabras.any(_cuerpo.contains);
  }

  // ================================================================ derecho
  /// Palabras que, en una frase de derecho, indican que de verdad lo es.
  static const _derechoFuerte = {
    'demandar',
    'demandarlo',
    'abogado',
    'abogada',
    'legal',
    'ilegal',
    'delito',
    'juicio',
    'tribunal',
    'notarial',
    'notario',
    'testamento',
    'divorcio',
    'despidieron',
    'despido',
    'despedir',
    'estafaron',
    'conciliacion',
    'expulsar',
    'expulsen',
    'alimentos',
    'juridico',
    'multa',
    'chocaron',
    'acoso',
    'acosa',
    'acosan',
  };

  static RespuestaCharla? derecho(List<String> palabras, ContextoMacias c) {
    if (palabras.length < 2 || palabras.length > 20) return null;
    final junto = ' ${palabras.join(' ')} ';
    final fuerte =
        palabras.any(_derechoFuerte.contains) ||
        junto.contains(' mis derechos ') ||
        junto.contains(' derecho de autor ') ||
        junto.contains(' contrato de ') ||
        junto.contains(' firmo un contrato ') ||
        junto.contains(' firmar un contrato ') ||
        junto.contains(' hago un contrato ') ||
        junto.contains(' registro una marca ') ||
        junto.contains(' mayor de edad ') ||
        junto.contains(' cedula de identidad ') ||
        junto.contains(' denuncio a ') ||
        junto.contains(' denunciar a ') ||
        junto.contains(' grabar a ') ||
        junto.contains(' consultorio juridico ') ||
        junto.contains(' no pago una deuda ') ||
        junto.contains(' no me paga el sueldo ') ||
        junto.contains(' no me pagan ') ||
        junto.contains(' roban el celular ') ||
        junto.contains(' robaron el celular ') ||
        junto.contains(' robaron mi celular ') ||
        junto.contains(' quiero demandar ') ||
        junto.contains(' demanda por ');
    if (!fuerte) return null;
    return RespuestaCharla(
      c.alguna(const [
        'No soy abogado, así que esto es solo orientación general: guarda '
            'todas las pruebas (capturas, mensajes, recibos, contratos), no '
            'firmes nada que no entiendas y no te quedes con la duda. Un '
            'abogado puede decirte qué hacer en tu caso. Si no puedes pagar '
            'uno, pregunta si la universidad tiene un consultorio jurídico '
            'gratuito, o por un abogado de oficio.',
        'De leyes no te puedo decir qué te corresponde: depende de tu caso y '
            'de lo que diga la norma. Lo útil: junta las pruebas, anota las '
            'fechas y consulta con un abogado. En la universidad pregunta por '
            'un consultorio jurídico gratuito: a veces lo hay.',
      ]),
      intencion: 'charla:derecho',
    );
  }

  // =============================================================== finanzas
  static const _plata = {
    'invertir',
    'inversion',
    'inversiones',
    'invierto',
    'ahorrar',
    'ahorro',
    'ahorros',
    'presupuesto',
    'prestamo',
    'prestamos',
    'endeudarse',
    'endeudar',
    'bitcoin',
    'criptomonedas',
    'cripto',
    'duplicar',
    'interes',
    'intereses',
    'acciones',
    'accion',
    'plazo',
    'capital',
  };

  static RespuestaCharla? finanzas(List<String> palabras, ContextoMacias c) {
    if (palabras.length < 2 || palabras.length > 20) return null;
    final junto = ' ${palabras.join(' ')} ';
    final cuenta =
        junto.contains(' cuenta de ahorro ') ||
        junto.contains(' me conviene comprar dolares ') ||
        junto.contains(' poner precio ') ||
        junto.contains(' pongo precio ') ||
        junto.contains(' no me alcanza la plata ') ||
        junto.contains(' comprar bitcoin ') ||
        junto.contains(' en bolsa ') ||
        junto.contains(' la bolsa de valores ');
    if (!cuenta && !palabras.any(_plata.contains)) return null;

    if (palabras.contains('duplicar') ||
        junto.contains(' en una semana ') ||
        junto.contains(' ganar facil ') ||
        junto.contains(' sin riesgo ')) {
      return const RespuestaCharla(
        'Cuidado: nadie serio te promete duplicar tu plata en una semana. Si '
        'suena demasiado bueno para ser cierto, casi siempre es una estafa. '
        'No des plata ni datos, y si ya diste, avisa a alguien de confianza.',
        intencion: 'charla:finanzas',
      );
    }
    if (junto.contains(' precio ')) {
      return const RespuestaCharla(
        'Para ponerle precio a lo que vendes: suma lo que te cuesta hacerlo '
        '(ingredientes, tiempo, empaque), súmale la ganancia que quieres y '
        'compara con lo que cobran otros en el campus. Si nadie te compra, '
        'prueba bajar un poco; si te compran todo al toque, estás barato.',
        intencion: 'charla:finanzas',
      );
    }
    if (junto.contains(' presupuesto ') ||
        junto.contains(' alcanza la plata ') ||
        junto.contains(' cuanto debo ahorrar ')) {
      return const RespuestaCharla(
        'Una forma simple: anota todo lo que entra y todo lo que sale un '
        'mes, y reparte así: lo necesario (comida, pasajes, estudio) hasta la '
        'mitad, gustos alrededor de un tercio y el resto, ahorro. Si no '
        'alcanza, mira primero los gastos chicos que se repiten.',
        intencion: 'charla:finanzas',
      );
    }
    return RespuestaCharla(
      c.alguna(const [
        'No soy asesor financiero y no te puedo recomendar en qué poner tu '
            'plata ni qué comprar. Lo general: primero un colchón para '
            'imprevistos, no te endeudes por algo que no puedes pagar y '
            'desconfía de lo que promete ganancias seguras. Para decisiones '
            'grandes, consulta a un profesional.',
        'De inversiones no te voy a aconsejar: no conozco tu situación y un '
            'mal consejo sale caro. Lo seguro de siempre: gasta menos de lo '
            'que ganas, ahorra aunque sea poco y no pongas plata en lo que no '
            'entiendes.',
      ]),
      intencion: 'charla:finanzas',
    );
  }
}
