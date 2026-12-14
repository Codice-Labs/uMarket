# Auditoría de rendimiento de Umarket (3 de diciembre de 2026)

Solo lectura: no se modificó ningún archivo de código. Sin dispositivo Android ni Android SDK/adb en la Mac:
**no se midieron FPS, jank, RAM ni el peso del APK**. Todo lo de abajo sale del análisis estático.

## Inventario de recursos (Frontend/assets = 87 MB)

| Recurso | Peso | Resolución | Formato | Uso | Tamaño en pantalla |
|---|---|---|---|---|---|
| animations/burbuja_transparente.webp | 38,4 MB | 540×540, 480 cuadros, 8 s, ~60 fps, bucle, alfa | WebP animado | barra_busqueda_marketplace.dart:44 | 39×39 pt (~117 px a 3x) |
| images/categorias/*.png (24) | ~38 MB | 1536×1024 / 1312×1199 / 1086×1448, alfa | PNG | campus_collapsing_header.dart:738 (cacheWidth 200) | círculo de 66–68 pt |
| images/publicidad/*.png (5) | 6,4 MB | ~2172×724 | PNG | **sin referencias en lib/** (la publicidad real sale de Storage) | — |
| images/locales/buho-chef-*.png (2) | 3,6 MB | 1448×1086 | PNG | invitacion_abrir_local.dart:38 (sin cacheWidth) | tarjeta |
| images/banners/*.jpg (3) | 0,8 MB | 1586×992 | JPEG | pantalla_inicio_marketplace.dart:1078 (sin cacheWidth) | banner |
| images/virtual/* (~45) | ~0,5 MB | iconos pequeños | PNG | **sin referencias** (plantilla MealMonkey) | — |
| animations/*.json (4) | ~0,2 MB | — | Lottie | precargadas en arbol_aplicacion.dart:85 | — |
| audio/casino/*.wav | 2,2 MB | — | WAV | casino | — |
| fonts | 1,3 MB | — | TTF | — | — |

`Umarket/Burbuja_Transparente_Animada.webp` (38,4 MB) es idéntico al asset y no entra en el APK.
No hay cwebp/img2webp/ffmpeg instalados: hacen falta (`brew install webp`) para convertir.

## Hallazgos (ver la tabla en la conversación del 3 de diciembre de 2026)
1. La burbuja animada se decodifica a 540×540 (1,17 MB por cuadro), 60 veces por segundo, para mostrarse a 39 pt.
2. 24 PNG de categorías de ~1,6 MB cada uno, para círculos de 68 pt.
3. Assets sin uso: publicidad/ y virtual/ (~7 MB).
4. Las imágenes de buho-chef y los banners se decodifican a resolución completa (sin cacheWidth).
5. ~20 llamadas a Image.network en móvil sin caché en disco ni cacheWidth (perfil vendedor, detalle de producto, detalle de local, chats).
6. repositorio_pedidos.dart:232 consulta cada 2 s y repositorio_chat_pedido.dart:87 cada 4 s, aunque el canal en vivo funcione; cada evento del stream vuelve a consultar y emite aunque nada cambie.
7. codificar_jpeg.dart: encodeJpg corre en el hilo de la interfaz al publicar.
8. Migraciones: no hay índice en mensajes_pedido(order_id) ni índice global para products ordenado por bumped_at desc, id / view_count desc.
9. Inicio: cada aviso de `products` (también las visitas) dispara 4 consultas por cliente (con límite de frecuencia; si nada cambió, la firma evita reconstruir).
10. locales_publicos: select() de todas las columnas y sin límite.
11. Release firmado con la clave debug; sin abiFilters/split por ABI (no afecta a un AAB).
12. Casino/pesca: varios controladores en repeat() y Timer.periodic (75 ms en crupier_macias.dart:860); hay que perfilarlos en un dispositivo antes de tocar nada.

Ya están bien: la firma de cambios del inicio, la paginación del feed, el respaldo adaptativo de EscuchaTabla, FotoRed con cacheWidth redondeado y la precarga de Lottie en segundo plano.

## Aplicado el 3 de diciembre de 2026 (puntos 1 a 4 de recursos, autorizados)
- Burbuja: 40,2 MB → 5,85 MB. Mide 160×160, con los mismos 480 cuadros y duraciones idénticas (7999 ms), bucle y transparencia. PSNR a 117 px: mínimo 44,6 dB. Flutter la decodifica bien.
- Categorías: 21 PNG (34,9 MB) → WebP de 400 px (0,50 MB). PSNR a 200 px (el cacheWidth real) entre 38,9 y 48,8 dB. Ruta cambiada a .webp en categoria_marketplace.dart:79.
- Se quitaron del pubspec y de assets las carpetas publicidad/ y virtual/, que no se usaban.
- Búhos chef: PNG → WebP a 1448 px (1,96/1,78 MB → 205/167 KB, PSNR ≥ 43 dB), con cacheWidth.
- Banners: cacheWidth calculado con lib/elementos_compartidos/imagenes/ancho_para_cubrir.dart.
- Total: carpeta assets de 87 MB → 11 MB; flutter_assets del bundle release = 13 MB.
- Originales y código previo en .respaldo_assets_originales_2026-12-03/, junto con las hojas de comparación en comparaciones/.
- Pendiente: capturas dentro de la app y medición en Android (no hay dispositivo). Sin tocar: comida-rapida.png y productos-varios.png, que no se usan (240 KB).

## Aplicado: punto 5 (Image.network → FotoRed), 3 de diciembre de 2026
- 15 usos migrados a FotoRed, que en el teléfono usa caché en disco y decodifica al tamaño visible: tarjeta_proveedor, el avatar del buscador del inicio, la lista de chats, los avatares del póker, el logo y el avatar del detalle del local, el avatar del detalle de producto, el logo y las miniaturas de mi_local, cuentas_guardadas, tarjeta_perfil_usuario, editar_perfil, la cuadrícula del perfil público y el avatar y la cuadrícula de perfil_vendedor.
- Aspecto conservado: FotoRed recibió `fundido: false` (aparece de golpe, como Image.network) y `calidadFiltro` (media, la de Image; baja donde ya era baja). El marcador es transparente, con los mismos widgets de error y los mismos tamaños (SizedBox donde había width/height). Los usos anteriores de FotoRed no cambian: los valores por defecto son los de antes.
- Tamaño de decodificación: `anchoVisibleCubriendo` (ancho_para_cubrir.dart) supone fotos de 4:3 como máximo (portadas de 1200×900, avatares cuadrados). Las cuadrículas usan como mínimo anchoFotoTarjeta (220), así comparten la caché con el detalle.
- Se quedan con Image.network a propósito: el avatar con zoom y Hero del perfil público (498/525), la foto grande del detalle (1140), las vistas previas de crear_local y editor_negocio, y administrar_publicidad.
- Comprobado: analyze sin problemas y 1060 pruebas en verde (incluye test/ancho_para_cubrir_test.dart). No se midió en un dispositivo.
- Riesgo residual: una foto antigua más ancha que 4:3 podría verse algo menos nítida en un círculo o en una celda.

## Aplicado: punto 6 (sondeo de pedidos y chat), 3 de diciembre de 2026
- Nuevo lib/elementos_compartidos/tiempo_real/lectura_en_vivo.dart, que usan RepositorioPedidos.escuchar y RepositorioChatPedido.escuchar:
  - con el canal en vivo entregando, el respaldo pasa cada 15 s (antes cada 2 s en el pedido y 4 s en el chat);
  - con el canal caído, conserva el intervalo de antes (2 s / 4 s);
  - emite solo si cambiaron las filas crudas (comparadas con jsonEncode);
  - nunca hay dos lecturas a la vez, así que una respuesta vieja no pisa a una nueva;
  - CHAT_CERRADO sigue llegando como error.
- Efecto secundario corregido: la cuenta regresiva "X min restantes" (pantalla_contactando_vendedor.dart) solo se actualizaba por el sondeo de 2 s. Ahora tiene su propio temporizador, que redibuja justo al cambiar el minuto.
- obtener() y leer() devuelven lo mismo que antes, porque solo se separó la lectura de filas.
- Comprobado: analyze sin problemas, 1067 pruebas en verde, incluidas las 7 de test/lectura_en_vivo_test.dart. No se midió contra el Supabase real ni en un dispositivo.
- Consultas con el canal vivo: de ~30/min (pedido) y ~15/min (chat) a ~4/min cada uno. Es un cálculo a partir de los intervalos, no una medición.

## Aplicado: punto 7 (JPEG fuera del hilo de la interfaz), 3 de diciembre de 2026
- codificar_jpeg.dart: `comoJpeg` sigue sacando los píxeles con dart:ui en el isolate principal, pero codifica con `compute` (en la web, en el mismo hilo, como antes). La API y el resultado no cambian.
- Medido en esta Mac (test JIT, 1200×900): encodeJpg bloqueaba el hilo principal unos 68 ms, o sea ~4 cuadros a 60 fps. En Android de gama baja será más; no se midió.
- Comprobado: analyze sin problemas y 1067 pruebas en verde (las de codificar_jpeg y normalizar_portada pasan).

## Punto 8 · Análisis de base de datos (solo lectura, 3 de diciembre de 2026)
- SIN ACCESO A LA BASE REAL: el token de la CLI en esta Mac pertenece a otra cuenta (solo ve el proyecto qdrssnhlbwkufnhgqfwo). El análisis sale de las 73 migraciones y de las consultas de la app.
- CORRECCIÓN: el hallazgo 8 anterior estaba mal en parte. mensajes_pedido SÍ tiene índices: (order_id, creado_en) y un parcial (order_id, autor_id) para los no leídos.
- Propuestas en Backend/supabase/propuestas/ (fuera de migrations, no aplicadas):
  - M1 products_feed_idx (alta);
  - M2 índices en favorites.product_id y order_items.product_id (media);
  - M3 cambiar `auth.uid()` por `(select auth.uid())` en 19 políticas (toca RLS, requiere autorización aparte).
- El diagnóstico de solo lectura para la base real está en punto8_diagnostico_solo_lectura.sql.
- Escalabilidad: `products` está en supabase_realtime y cada vista suma view_count con un UPDATE. Cada visita genera un evento Realtime para todos los clientes del inicio (relacionado con el hallazgo 9). Arreglarlo es un cambio de diseño (contadores en otra tabla), no un índice.

## Corrección aplicada: hoja «Crear publicación» y esqueleto del inicio (3 dic 2026)

**Hoja** (`elementos_compartidos/estructuras_aplicacion/hoja_arrastrable.dart`, nuevo):
- La altura sigue al contenido, con un máximo del 78 % de la pantalla. Se quitó el `FractionallySizedBox(.92)`, que dejaba un hueco bajo «Publicar ahora». El padding inferior es max(16, área segura) y el superior pasó de 16 a 6 por el asa de 22 px.
- El arrastre sigue al dedo, con la curva de la hoja invertida. Se puede arrastrar desde el asa siempre, y desde el contenido solo cuando este está arriba y el gesto es vertical hacia abajo; nunca se mueven la hoja y el scroll a la vez.
- Al soltar, cierra con un lanzamiento de más de 700 px/s o si la proyección pasa de la mitad. Si no, vuelve a su sitio en 300 ms.
- Usa `maybePop`, que respeta un PopScope; si el cierre se bloquea, la hoja vuelve a su sitio.
- Sube por encima del teclado.
- Bordes, colores, campos y lógica de publicación sin cambios. El borrador ya se guardaba solo en cada cambio (AlmacenBorrador).

**Esqueleto:**
- `cargar()` con contenido pasa a ser `refrescar()`: no pone `cargando` ni vacía la lista. Antes, cerrar la hoja de publicar o un local mostraba el esqueleto.
- `refrescar()` junta los pedidos que llegan durante una recarga en una sola vuelta extra.
- Primera entrada: espera la portada (1.ª publicidad + 4 populares + 4 del catálogo precargadas con la misma clave de caché que FotoRed), con un tope de 2,5 s. Después aparece todo junto con un AnimatedSwitcher de 380 ms.
- El portón de autenticación guarda en caché el futuro del perfil por usuario, así un refresco del token ya no reconsulta ni desmonta la app. Se limpia al cerrar sesión, al reintentar y al terminar el onboarding. No cambia la lógica de autenticación.
- La caché privada se limpia como antes: al cerrar sesión se destruye el árbol de navegación, y el handler de signedOut limpia sesión, favoritos, carrito y notificaciones.

**Pruebas:**
- 4 nuevas en recarga_inicio_test.
- 6 nuevas en hoja_arrastrable_test.
- analyze limpio; 1077/1077 pasan.
- No se verificó en un dispositivo, porque aquí no hay Android.
