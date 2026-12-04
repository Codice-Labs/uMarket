-- ============================================================================
-- Tres indices del punto 8 de la auditoria de rendimiento (3 de diciembre de 2026)
-- ============================================================================
-- Fuente: Backend/supabase/propuestas/punto8_indices_propuestos.sql (M1 y M2) y
-- AUDITORIA_RENDIMIENTO_2026-12-03.md, "Punto 8". Solo indices: no cambia tablas,
-- datos, permisos, RLS ni autenticacion. Las 19 politicas RLS (M3 de la
-- propuesta) NO van aqui: tocan RLS y piden autorizacion aparte.
--
--   · products_feed_idx (prioridad ALTA). El inicio pide
--       products WHERE is_available ORDER BY bumped_at DESC, id LIMIT 120 OFFSET n
--     (repositorio_inicio_marketplace.dart). Ningun indice empieza por bumped_at
--     (products_recientes_idx empieza por store_id), asi que cada carga del
--     inicio, y cada recarga por un aviso de Realtime, lee y ordena TODAS las
--     publicaciones disponibles para quedarse con 120. Con este indice parcial,
--     en el mismo orden, lee solo las primeras 120 entradas.
--   · favorites_producto_idx y order_items_producto_idx (prioridad MEDIA). Son
--     claves foraneas sin indice que se recorren al BORRAR una publicacion
--     (el cron diario limpiar-publicaciones y el dueño):
--       - favorites.product_id   on delete cascade  (la PK es (user_id,
--         product_id): no sirve para buscar por product_id),
--       - order_items.product_id on delete set null (sin ningun indice).
--     Hoy son tablas chicas y no se nota; crece con el uso.
--
-- Verificado contra las migraciones (a 3 de diciembre de 2026): ningun indice
-- con esos nombres ni con esas columnas existe ya (products tiene
-- products_store_idx, products_disponible_idx, products_busqueda_idx,
-- products_recientes_idx, products_categoria_idx, products_creado_idx y
-- products_por_vencer_idx; order_items solo order_items_pedido_idx; favorites
-- solo su PK), y las columnas existen: products(bumped_at, id, is_available),
-- favorites(product_id), order_items(product_id).
--
-- CREATE INDEX normal (no CONCURRENTLY: no puede ir dentro de una transaccion):
-- frena las escrituras de esa tabla mientras se construye, unos segundos con el
-- tamaño de hoy. Si prefieres no frenar nada en produccion, corre ANTES, cada
-- sentencia sola en el SQL Editor, las versiones `create index concurrently if
-- not exists` de la carpeta propuestas/: aqui ya existiran y esta migracion no
-- hace nada. Un CREATE INDEX CONCURRENTLY que fallo deja un indice INVALIDO con
-- el mismo nombre; las pruebas de abajo lo detectan y avisan en vez de dar por
-- bueno un indice que no sirve.
--
-- Reversion:
--   drop index if exists public.products_feed_idx;
--   drop index if exists public.favorites_producto_idx;
--   drop index if exists public.order_items_producto_idx;
-- ============================================================================

begin;

create index if not exists products_feed_idx
  on public.products (bumped_at desc, id)
  where is_available;

create index if not exists favorites_producto_idx
  on public.favorites (product_id);

create index if not exists order_items_producto_idx
  on public.order_items (product_id);

-- ----------------------------------------------------------------------------
-- Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
do $$
declare
  v_def text;
begin
  select pg_get_indexdef(i.indexrelid) into v_def
    from pg_index i
    join pg_class c on c.oid = i.indexrelid
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relname = 'products_feed_idx' and i.indisvalid;
  if v_def is null
     or v_def not like '%ON public.products USING btree (bumped_at DESC, id)%'
     or v_def not like '%WHERE is_available%' then
    raise exception 'FALLO: products_feed_idx no existe, es invalido o tiene otra definicion (%)', v_def;
  end if;
  raise notice '  OK   products_feed_idx: (bumped_at desc, id) solo de lo disponible';

  select pg_get_indexdef(i.indexrelid) into v_def
    from pg_index i
    join pg_class c on c.oid = i.indexrelid
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relname = 'favorites_producto_idx' and i.indisvalid;
  if v_def is null
     or v_def not like '%ON public.favorites USING btree (product_id)%' then
    raise exception 'FALLO: favorites_producto_idx no existe, es invalido o tiene otra definicion (%)', v_def;
  end if;
  raise notice '  OK   favorites_producto_idx: (product_id)';

  select pg_get_indexdef(i.indexrelid) into v_def
    from pg_index i
    join pg_class c on c.oid = i.indexrelid
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relname = 'order_items_producto_idx' and i.indisvalid;
  if v_def is null
     or v_def not like '%ON public.order_items USING btree (product_id)%' then
    raise exception 'FALLO: order_items_producto_idx no existe, es invalido o tiene otra definicion (%)', v_def;
  end if;
  raise notice '  OK   order_items_producto_idx: (product_id)';

  -- Solo indices: ninguna politica nueva ni permisos tocados.
  raise notice 'Indices del punto 8 probados: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
