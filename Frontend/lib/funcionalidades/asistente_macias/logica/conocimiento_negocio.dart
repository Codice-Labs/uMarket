import 'conocimiento_macias.dart';

/// Lo que MacIAs sabe de las herramientas para quien vende: finanzas, Pro,
/// Partners, Publicidad, la barra de abajo y cuando vence una publicacion.
///
/// Sale de leer las pantallas de la app, no de como se supone que funciona:
/// lo que la app todavia no hace (cobrar creditos de verdad, por ejemplo) se
/// dice tal cual. Si una pantalla cambia, hay que cambiarlo aqui tambien.
abstract final class ConocimientoNegocio {
  static final temas = <TemaMacias>[
    // ---------------------------------------------------------------- barra
    TemaMacias(
      id: 'barra',
      peso: 1.4,
      pregunta: '¿Qué hay en la barra de abajo?',
      claves: [
        'barra',
        'barra abajo',
        'pestana*',
        'boton medio',
        'boton central',
        'boton del medio',
        'boton publicar',
        'boton de publicar',
        'menu abajo',
        'botones abajo',
        'deslizar',
        'desliza',
      ],
      respuesta: (c) =>
          'La barra de abajo tiene cinco botones, de izquierda a derecha:\n'
          '• **Inicio**: el catálogo y los anuncios.\n'
          '• **Locales**: la vitrina de cada local.\n'
          '• **Publicar**, el botón del centro: abre la hoja para publicar '
          'algo (no es una pantalla aparte).\n'
          '• **Partners**: trabajo por jornadas en los locales.\n'
          '• **Perfil**: tu cuenta, tu local y la configuración.\n\n'
          'Además puedes deslizar hacia los lados para pasar de una sección '
          'a otra.',
      relacionados: ['como_publicar', 'que_es_local'],
    ),

    // ------------------------------------------------------------- vencimiento
    TemaMacias(
      id: 'vencimiento',
      peso: 1.4,
      pregunta: '¿Hasta cuándo dura mi publicación?',
      claves: [
        'vencimiento',
        'venc*',
        'caduca*',
        'duracion',
        'cuanto dura public*',
        'dura public*',
        'hasta cuando public*',
        'desaparecio sola',
        'desaparecio solo',
        'desaparecio sin',
        'renovar public*',
        'renuevo public*',
        'fecha limite',
      ],
      respuesta: (c) =>
          'Tú eliges cuánto dura al publicar:\n'
          '• **Sin fecha**: se ve hasta que la ocultes (en una publicación '
          'personal, hasta que se venda).\n'
          '• **24 horas** desde que la publicas.\n'
          '• **Hasta un día y una hora** que tú pones.\n\n'
          'Cuando vence, deja de verse en el catálogo, pero no se borra: '
          'queda en tu local como vencida. Para que vuelva, usa **Volver a '
          'publicar** y elige una fecha nueva (y el stock, si hace falta).',
      relacionados: ['editar_publicacion', 'como_publicar'],
    ),

    // ------------------------------------------------------------ venta rapida
    TemaMacias(
      id: 'venta_rapida',
      peso: 1.4,
      pregunta: '¿Cómo anoto una venta en mano?',
      enMenu: false,
      claves: [
        'venta rapida',
        'ventas rapidas',
        'vendi en mano',
        'venta en mano',
        'ventas en mano',
        'vendi en persona',
        'vendi presencial',
        'anotar venta*',
        'anoto venta*',
        'anotar vendi',
        'registrar venta*',
        'registro venta*',
        'venta sin pedido',
        'ventas sin pedido',
        'sin que me hagan',
      ],
      respuesta: (c) =>
          'Es para lo que vendes en persona, en la feria o en el pasillo, sin '
          'que nadie haya hecho un pedido en la app. En **Mis finanzas Pro** '
          'toca **Vendí en mano**, elige el producto y la cantidad: se '
          'descuenta de tu stock y cuenta en tus ganancias, junto con lo que '
          'vendes por la app.\n\n'
          'Esa parte es de **U market Pro**, que hoy no está para todas las '
          'cuentas.',
      relacionados: ['pro', 'finanzas_local'],
    ),

    // ------------------------------------------------------------- finanzas
    TemaMacias(
      id: 'finanzas_local',
      peso: 1.4,
      pregunta: '¿Dónde veo mis finanzas?',
      claves: [
        'finanzas',
        'mis finanzas',
        'finanza',
        'cuentas negocio',
        'cuentas local',
        'llevo cuentas',
        'llevar cuentas',
        'contabilidad',
        'ingresos totales',
        'ganancias local',
        'cuanto gane local',
        'gane este mes',
        'gane mes',
      ],
      respuesta: (c) =>
          'En **Mi local** (en tu perfil) toca **Mis finanzas**. Tiene tres '
          'pestañas:\n'
          '• **Resumen**: tus ingresos totales, las ventas de hoy y lo que '
          'mejor funciona.\n'
          '• **Estadísticas**: los últimos 7 días, tu mejor día y cómo te '
          'descubren.\n'
          '• **Inventario**: lo que tienes y lo que se está acabando.\n\n'
          'La app no cobra ni procesa pagos: lo que ves es lo que se '
          'registró en pedidos y ventas.',
      relacionados: ['ventas', 'visitas'],
    ),

    // ------------------------------------------------------------------ pro
    TemaMacias(
      id: 'pro',
      peso: 1.4,
      pregunta: '¿Qué es U market Pro?',
      claves: [
        'pro',
        'u market pro',
        'umarket pro',
        'modo pro',
        'negocio pro',
        'cuenta pro',
        'pastilla',
        'creador*',
        'creador pro',
        'gratis pro',
        'ventajas pro',
        'pro vender',
        'pro estadisticas',
        'acceso pro',
        'veo pro',
        'aparece pro',
        'dice pro',
        'herramientas comerciales',
        'herramientas pro',
        'mis finanzas pro',
      ],
      respuesta: (c) =>
          '**U market Pro** es la versión con herramientas de negocio, y por '
          'ahora es **solo para los creadores** de la app (y quien ellos '
          'habiliten a mano). No se compra ni hay un botón para pedirlo.\n\n'
          'Se ve igual que la app; lo único distinto es la pastilla **PRO** '
          'y que **Mis finanzas** trae más: **Ganancias** (cuánto te deja '
          'cada producto), **Inventario** (costos, stock y recetas) e '
          '**Insumos**, y el botón **Vendí en mano** para anotar ventas '
          'en persona.',
      relacionados: ['finanzas_local', 'que_es_local'],
    ),

    // ------------------------------------------------------------- partners
    TemaMacias(
      id: 'partners',
      peso: 1.6,
      pregunta: '¿Qué es Partners?',
      claves: [
        'partner*',
        'jornada*',
        'invit*',
        'invit* local',
        'acepto invitacion',
        'aceptar invitacion',
        'historial jornada*',
        'avisos partner*',
        'ayuda local',
        'terminar jornada',
        'termine jornada',
        'cerrar jornada',
        'baja partner*',
        'partner locales',
        'cobra partner*',
        'trabajar app',
        'trabajar con un local',
        'colaboracion*',
        'colaborar',
        'contratar estudiante*',
        'contrato estudiante*',
        'contratar alguien',
        'trabajar local',
        'trabajar con local',
        'trabajar medio tiempo',
        'trabajo medio tiempo',
        'trabajar u',
        'estudiantes disponibles',
        'dejar de trabajar',
      ],
      respuesta: (c) =>
          '**Partners** une a locales que necesitan una mano con estudiantes '
          'que quieren trabajar por **jornadas** (un día, a ciertas horas) '
          'dentro del campus.\n\n'
          '**Si eres estudiante**: en la pestaña **Partners** armas tu perfil '
          '(foto tipo carnet, una presentación, tus habilidades, los días y '
          'horas que tienes libres y cuánto esperas ganar por día). Los '
          'locales te escriben por el chat y te mandan una invitación; '
          '**nada cuenta hasta que la aceptas**. Puedes darte de baja cuando '
          'quieras.\n\n'
          '**Si tienes un local**: en **Mi local > Partners** ves a los '
          'estudiantes inscritos, hablas con ellos y les mandas la '
          'invitación con los días, las horas y el pago por día.\n\n'
          'El día de la jornada, el local le entrega productos de su stock, '
          'el partner registra las ventas y al cerrar cuenta el efectivo; lo '
          'que sobra vuelve al local. El pago lo acuerdan entre ustedes: la '
          'app no procesa pagos.',
      relacionados: ['que_es_local', 'finanzas_local'],
    ),

    // ----------------------------------------------------------- publicidad
    TemaMacias(
      id: 'publicidad',
      peso: 1.4,
      pregunta: '¿Cómo hago publicidad de mi local?',
      claves: [
        'publicidad',
        'anuncio*',
        'campana*',
        'banner',
        'anunciar negocio',
        'anunciar local',
        'anunciar mi',
        'patrocin*',
        'hacer publicidad',
        'poner publicidad',
        'cuanto cuesta anunciar',
        'rendimiento anuncio',
        'pausar campana',
        'pausar anuncio',
        'smart timing',
      ],
      respuesta: (c) =>
          'En **Mi local > Publicidad** compras **horas de anuncio**: tu foto '
          'sale en el inicio de la app durante las horas que contrates, '
          'para hoy o para mañana.\n\n'
          'Eliges la foto, escribes qué anuncias, decides a dónde lleva '
          '(tu local, un producto o un enlace https) y cuántas horas. La '
          'función **Smart Timing** escoge las horas en que más gente busca '
          'eso. Se paga con **créditos de anuncios**.\n\n'
          'Cada campaña pasa por **Esperando horario**, **En circulación**, '
          '**En pausa** o **Finalizada**, y al terminar ves cuántas veces se '
          'mostró y cuántos toques y pedidos trajo. Puedes pausarla desde su '
          'detalle.\n\n'
          'Se paga con **créditos de anuncios**, que no son dinero. Si te '
          'quedas con pocos, toca **Pedir créditos** y yo te regalo.',
      relacionados: ['que_es_local', 'tips_vender'],
    ),

    // -------------------------------------------------------------- destacar
    TemaMacias(
      id: 'destacar',
      peso: 1.4,
      pregunta: '¿Cómo destaco mi producto?',
      claves: [
        'destacar',
        'destacados',
        'destacan',
        'destaco',
        'destacado*',
        'salir primero',
        'salgo primero',
        'primero lista',
        'primero en la lista',
        'horario almuerzo',
        'horario destacar',
        'horarios destacar',
        'horas destacar',
        'programar anuncio',
        'programar destacado',
        'horas buenas',
        'horario almuerzo',
        'horario destacar',
        'horarios destacar',
        'horas destacar',
        'destacado noche',
      ],
      respuesta: (c) =>
          'No hay un botón suelto de "destacar". Lo que sí hay es '
          '**Publicidad** (en **Mi local**): contratas horas de anuncio y tu '
          'producto o tu local sale en el inicio durante esas horas, elegidas '
          'a tu gusto o por **Smart Timing**. Es del mismo día: no se '
          'programa para otro día.\n\n'
          'Para subir en el catálogo sin pagar, usa **Relanzar** desde el '
          'menú de tu publicación, y cuida fotos, precio y nombre: los más '
          'vistos entran a **Lo que todos quieren**.',
      relacionados: ['ranking', 'tips_vender'],
    ),

    // ------------------------------------------------------------- billetera
    TemaMacias(
      id: 'billetera',
      peso: 1.4,
      pregunta: '¿Qué son los créditos de anuncios?',
      enMenu: false,
      claves: [
        'billetera',
        'saldo',
        'mis creditos',
        'sin creditos',
        'creditos saldo',
        'creditos publicidad',
        'creditos anuncio*',
        'vence saldo',
        'vence mi saldo',
        'cobraron saldo',
        'cobro saldo',
        'saldo destacar',
        'recargar',
        'recargo',
        'recarga',
        'cargo plata',
        'cargar plata',
        'cargar saldo',
        'movimientos saldo',
        'movimientos de saldo',
        'retirar saldo',
      ],
      respuesta: (c) =>
          'Los **créditos** son el saldo con el que pagas los anuncios de '
          '**Publicidad**: más horas contratadas, más créditos (y cada hora '
          'sale un poco más barata si compras varias). Los ves arriba de la '
          'pantalla de Publicidad, junto al botón **Pedir créditos**.\n\n'
          'No se compran: yo te regalo **15 créditos una vez al día** si te '
          'quedan menos de 30. No son dinero ni se pueden retirar, y **no '
          'tienen nada que ver con las fichas del casino** de MacIAs, que '
          'son solo virtuales. La app no muestra ninguna fecha de '
          'vencimiento para los créditos.',
      relacionados: ['publicidad', 'destacar'],
    ),

    // ----------------------------------------------------------- proveedores
    TemaMacias(
      id: 'proveedores',
      peso: 1.4,
      pregunta: '¿Qué es el directorio de proveedores?',
      enMenu: false,
      claves: [
        'proveedor*',
        'directorio',
        'busco proveedores',
        'mayorista*',
        'al por mayor',
        'por mayor',
        'egresado*',
        'insumos mayor',
      ],
      respuesta: (c) =>
          'El **Directorio de proveedores** está en **Configuración**: son '
          'emprendimientos de estudiantes y egresados de la UPSA que ofrecen '
          'sus productos y servicios a la universidad (catering, diseño, '
          'impresiones…). Lo buscas por rubro y entras al local de quien te '
          'interesa para contactarlo.\n\n'
          'Es para encontrar a quién comprarle o contratar, no una tienda de '
          'compras dentro de la app.',
      relacionados: ['que_es_local', 'pro'],
    ),
  ];
}
