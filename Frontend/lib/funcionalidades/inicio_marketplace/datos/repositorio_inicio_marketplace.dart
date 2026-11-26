import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../elementos_compartidos/tiempo_real/consulta_compartida.dart';
import '../modelos/categoria_marketplace.dart';
import '../modelos/local_universitario.dart';
import '../modelos/persona_marketplace.dart';
import '../modelos/producto_marketplace.dart';
import '../modelos/publicidad.dart';

/// Catalogo del marketplace leido desde Supabase.
class RepositorioInicioMarketplace {
  const RepositorioInicioMarketplace();

  SupabaseClient get _cliente => Supabase.instance.client;

  /// Campos de producto compartidos por el catalogo y el detalle.
  ///
  /// `expires_at` y `sold_at` exigen la migracion de publicaciones que
  /// vencen: sin esas columnas el servidor rechaza la consulta entera, asi
  /// que esa migracion va antes que esta version de la app.
  static const camposProducto =
      'id, store_id, category_id, name, description, price, emoji, stock, kind, '
      'image_path, is_available, view_count, expires_at, sold_at, '
      'product_images(storage_path, position), '
      'product_variants(id, name, price, position, is_available)';

  Future<List<CategoriaMarketplace>> obtenerCategorias() async {
    final filas = await _cliente
        .from('categories')
        .select('id, name, icon_name')
        .order('sort_order');

    // Transporte deja de ser una categoría navegable en la aplicación. Se
    // conserva en la base para no alterar publicaciones existentes.
    final categoriasVisibles = filas.map(CategoriaMarketplace.desdeMapa).where((
      categoria,
    ) {
      final id = categoria.id.trim().toLowerCase();
      final nombre = categoria.nombre.trim().toLowerCase();
      return id != 'transporte' && id != 'transport' && nombre != 'transporte';
    });

    // 'Todo' encabeza la barra pero no existe como fila en la base.
    return [CategoriaMarketplace.todas, ...categoriasVisibles];
  }

  /// Se lee de la vista y no de `stores` porque incluye el avatar del
  /// vendedor y una portada tomada de sus productos: la RLS de `profiles`
  /// impide obtener lo primero con un join normal.
  ///
  /// Las llamadas que llegan juntas comparten una sola consulta: el inicio
  /// la pide para publicaciones, populares y mas vistos a la vez.
  Future<List<LocalUniversitario>> obtenerLocales() => _locales.pedir();

  static final _locales = ConsultaCompartida<List<LocalUniversitario>>(
    _consultarLocales,
  );

  static Future<List<LocalUniversitario>> _consultarLocales() async {
    final filas = await Supabase.instance.client
        .from('locales_publicos')
        .select()
        // Los abiertos primero; dentro de cada grupo, los mejor calificados.
        .order('is_open', ascending: false)
        .order('rating_average', ascending: false);

    return filas.map(LocalUniversitario.desdeMapa).toList();
  }

  /// Solo negocios formales, ordenados por visitantes unicos del dia.
  Future<List<LocalUniversitario>> obtenerLocalesMasVistos() async {
    final locales = await obtenerLocales();
    List<dynamic> ranking;
    try {
      ranking = await _cliente.rpc<List<dynamic>>(
        'locales_mas_vistos_hoy',
        params: {'p_limite': 20},
      );
    } on PostgrestException {
      // Compatibilidad mientras la migracion diaria aun no fue desplegada.
      final formales = locales.where((local) => !local.esPersonal).toList()
        ..sort((a, b) => b.vistas.compareTo(a.vistas));
      return formales.take(20).toList(growable: false);
    }
    final porId = {for (final local in locales) local.id: local};
    return ranking
        .cast<Map<String, dynamic>>()
        .map(
          (fila) => porId[fila['id'] as String]?.copiarCon(
            vistas: (fila['vistas'] as num).toInt(),
          ),
        )
        .whereType<LocalUniversitario>()
        .where((local) => !local.esPersonal)
        .toList(growable: false);
  }

  /// Publicidad activa y vigente. Las fechas y permisos los filtra RLS.
  Future<List<Publicidad>> obtenerPublicidad() async {
    try {
      final filas = await _cliente
          .from('advertisements')
          .select(
            'id, title, image_path, placement, link_url, sort_order, '
            'is_active, starts_at, ends_at, updated_at',
          )
          .order('sort_order')
          .order('created_at');
      return filas.map(Publicidad.desdeMapa).nonNulls.toList(growable: false);
    } catch (_) {
      // La publicidad nunca debe impedir que el catálogo cargue.
      return const [];
    }
  }

  /// Cuantas publicaciones baja el inicio por tanda.
  static const tandaPublicaciones = 120;

  /// Una tanda de lo publicado en el campus, de todos los vendedores, desde
  /// la fila [desde].
  ///
  /// El inicio muestra publicaciones y no locales: con locales, quien
  /// publicaba tres cosas seguia viendo una sola tarjeta y parecia que las
  /// anteriores se habian borrado.
  /// El vendedor se toma de `locales_publicos` y no del join con `stores`.
  /// Unir `profiles` desde la tabla devuelve vacio para todos menos uno: su
  /// RLS solo deja leer el perfil propio. Por eso el detalle mostraba el
  /// nombre del negocio con un "Por" sin nadie detras.
  ///
  /// `filas` son las que mando el servidor, antes de descartar las de un
  /// vendedor inactivo: dicen desde donde pedir la tanda siguiente y si
  /// quedan mas (si la tanda vino completa). Contar solo las publicaciones
  /// devueltas repetiria o saltaria algunas entre una tanda y otra.
  Future<({List<ProductoMarketplace> publicaciones, int filas})>
  obtenerPublicaciones({
    int desde = 0,
    int cantidad = tandaPublicaciones,
  }) async {
    final (locales, filas) = await (
      obtenerLocales(),
      _cliente
          .from('products')
          .select(camposProducto)
          .eq('is_available', true)
          // Por recencia, no por vistas. Ordenar por vistas hundia al final
          // todo lo recien publicado, que nace con cero: subias algo y
          // aparecia el ultimo, donde nadie lo veia, asi que nunca ganaba
          // las vistas que lo habrian subido. Lo popular ya tiene su sitio
          // en el carrusel de destacados.
          .order('bumped_at', ascending: false)
          // Desempate fijo: con dos en la misma fecha, una tanda y la
          // siguiente podian repetir una y saltarse otra.
          .order('id')
          .range(desde, desde + cantidad - 1),
    ).wait;

    return (publicaciones: _conLocal(filas, locales), filas: filas.length);
  }

  /// Busca en el catalogo entero, no solo en las tandas que el inicio bajo.
  ///
  /// La base encuentra lo mismo que el buscador de la app (ver la migracion
  /// de `buscar_publicaciones`). Lo mas reciente primero, hasta [cantidad].
  Future<List<ProductoMarketplace>> buscarPublicaciones(
    String texto, {
    int cantidad = 60,
  }) async {
    final (locales, filas) = await (
      // Los locales del ultimo minuto bastan para nombrar al vendedor de
      // cada resultado: sin esto cada busqueda los bajaba de nuevo.
      _locales.reciente(const Duration(minutes: 1)),
      _cliente
          .rpc<dynamic>('buscar_publicaciones', params: {'p_texto': texto})
          .select(camposProducto)
          .order('bumped_at', ascending: false)
          .order('id')
          .limit(cantidad),
    ).wait;

    return _conLocal(filas, locales);
  }

  /// Negocios que coinciden con [texto], tengan publicaciones o no.
  ///
  /// Antes los locales del buscador salian de las publicaciones: uno sin
  /// nada publicado no se podia encontrar. Ver la migracion de
  /// `buscar_locales`; el orden lo pone la base.
  Future<List<LocalUniversitario>> buscarLocales(String texto) async {
    final filas = await _cliente
        .rpc<dynamic>('buscar_locales', params: {'p_texto': texto})
        .select();
    return filas.map(LocalUniversitario.desdeMapa).toList();
  }

  /// Personas con cuenta cuyo nombre coincide con [texto], aunque nunca
  /// hayan publicado. Primero quien empieza con lo buscado.
  Future<List<PersonaMarketplace>> buscarPersonas(String texto) async {
    final filas = await _cliente
        .rpc<dynamic>('buscar_personas', params: {'p_texto': texto})
        .select(
          'id, full_name, career, avatar_path, avatar_emoji, es_egresado, '
          'show_view_count',
        );
    return filas.map(PersonaMarketplace.desdeMapa).toList();
  }

  List<ProductoMarketplace> _conLocal(
    List<Map<String, dynamic>> filas,
    List<LocalUniversitario> locales,
  ) {
    final porId = {for (final local in locales) local.id: local};

    return filas
        .map(
          (fila) => ProductoMarketplace.desdeMapa(
            fila,
            local: porId[fila['store_id'] as String],
          ),
        )
        // Sin local es que su vendedor esta inactivo: la vista ya los excluye,
        // y antes ese filtro lo hacia el `stores.is_active` del join.
        .where((publicacion) => publicacion.local != null)
        .toList();
  }

  /// Ranking global: las categorías y la fecha de publicación no intervienen.
  /// Se consulta por vistas en el servidor para no limitarlo a los 120
  /// productos recientes que forman el feed principal.
  Future<List<ProductoMarketplace>> obtenerPublicacionesPopulares() async {
    final locales = await obtenerLocales();
    List<dynamic> ranking;
    try {
      ranking = await _cliente.rpc<List<dynamic>>(
        'productos_populares_hoy',
        params: {'p_limite': 20},
      );
    } on PostgrestException {
      // La portada sigue funcionando con el contador anterior hasta que la
      // migracion del ranking diario este disponible en Supabase.
      final filas = await _cliente
          .from('products')
          .select(camposProducto)
          .eq('is_available', true)
          .order('view_count', ascending: false)
          .limit(20);
      final porId = {for (final local in locales) local.id: local};
      return filas
          .map(
            (fila) => ProductoMarketplace.desdeMapa(
              fila,
              local: porId[fila['store_id'] as String],
            ),
          )
          .where((publicacion) => publicacion.local != null)
          .toList(growable: false);
    }

    final filasRanking = ranking.cast<Map<String, dynamic>>();
    if (filasRanking.isEmpty) return const [];
    final ids = filasRanking.map((fila) => fila['id'] as String).toList();
    final vistasPorId = {
      for (final fila in filasRanking)
        fila['id'] as String: (fila['vistas'] as num).toInt(),
    };
    final filas = await _cliente
        .from('products')
        .select(camposProducto)
        .inFilter('id', ids)
        .eq('is_available', true);

    final porId = {for (final local in locales) local.id: local};
    final porProducto = {
      for (final fila in filas)
        fila['id'] as String: ProductoMarketplace.desdeMapa(
          fila,
          local: porId[fila['store_id'] as String],
        ).copiarCon(vistas: vistasPorId[fila['id'] as String]),
    };
    return ids
        .map((id) => porProducto[id])
        .whereType<ProductoMarketplace>()
        .where((publicacion) => publicacion.local != null)
        .toList();
  }

  /// Un local suelto por su id. Lo necesitan las notificaciones, que solo
  /// guardan la referencia y tienen que resolverla al tocarlas.
  Future<LocalUniversitario?> obtenerLocal(String localId) async {
    final fila = await _cliente
        .from('locales_publicos')
        .select()
        .eq('id', localId)
        .maybeSingle();

    return fila == null ? null : LocalUniversitario.desdeMapa(fila);
  }

  /// Una publicacion con su local ya resuelto, lista para abrir el detalle.
  Future<ProductoMarketplace?> obtenerPublicacion(String productoId) async {
    final fila = await _cliente
        .from('products')
        .select(camposProducto)
        .eq('id', productoId)
        .maybeSingle();
    if (fila == null) return null;

    final local = await obtenerLocal(fila['store_id'] as String);
    if (local == null) return null;

    return ProductoMarketplace.desdeMapa(fila, local: local);
  }

  /// Nombre y carrera de una persona, sin datos sensibles.
  ///
  /// Sale de `perfiles_publicos`, que corre como owner y solo deja salir lo
  /// que puede ver cualquiera: el whatsapp jamas aparece ahi.
  Future<({String nombre, String carrera, String biografia})?>
  obtenerPerfilPublico(String usuarioId) async {
    final fila = await _cliente
        .from('perfiles_publicos')
        .select('full_name, career, bio')
        .eq('id', usuarioId)
        .maybeSingle();
    if (fila == null) return null;

    return (
      nombre: (fila['full_name'] as String?) ?? '',
      carrera: (fila['career'] as String?) ?? '',
      biografia: (fila['bio'] as String?) ?? '',
    );
  }

  /// Los locales de una misma persona: su espacio personal y su negocio.
  ///
  /// El perfil publico los necesita separados porque una publicacion suelta
  /// no es lo mismo que un producto del local, y cada pestaña enseña una cosa.
  Future<List<LocalUniversitario>> obtenerLocalesDe(String duenoId) async {
    final filas = await _cliente
        .from('locales_publicos')
        .select()
        .eq('owner_id', duenoId);

    return filas.map(LocalUniversitario.desdeMapa).toList();
  }

  /// Publicaciones de varios locales a la vez, con su local ya resuelto.
  Future<List<ProductoMarketplace>> obtenerProductosDe(
    List<LocalUniversitario> locales,
  ) async {
    if (locales.isEmpty) return const [];
    final porId = {for (final local in locales) local.id: local};

    final filas = await _cliente
        .from('products')
        .select(camposProducto)
        .inFilter('store_id', porId.keys.toList())
        .eq('is_available', true)
        .order('bumped_at', ascending: false);

    return filas
        .map(
          (fila) => ProductoMarketplace.desdeMapa(
            fila,
            local: porId[fila['store_id'] as String],
          ),
        )
        .toList();
  }

  /// Lo que esa persona marco como favorito, si decidio enseñarlo.
  ///
  /// La funcion del servidor devuelve vacio cuando lo tiene apagado, asi que
  /// aqui no hace falta comprobar nada: sin ids no hay nada que pedir.
  Future<List<ProductoMarketplace>> obtenerFavoritosPublicos(
    String duenoId,
  ) async {
    final ids = await _cliente.rpc<List<dynamic>>(
      'favoritos_publicos',
      params: {'p_usuario': duenoId},
    );
    if (ids.isEmpty) return const [];

    final filas = await _cliente
        .from('products')
        .select('$camposProducto, stores!inner(*)')
        .inFilter('id', ids.cast<String>())
        .eq('is_available', true);

    return filas.map(ProductoMarketplace.desdeMapa).toList();
  }

  Future<List<ProductoMarketplace>> obtenerProductos(String localId) async {
    final filas = await _cliente
        .from('products')
        .select(camposProducto)
        .eq('store_id', localId)
        .eq('is_available', true)
        // Lo relanzado sube: es justo para eso que existe `bumped_at`.
        .order('bumped_at', ascending: false);

    return filas.map(ProductoMarketplace.desdeMapa).toList();
  }
}
