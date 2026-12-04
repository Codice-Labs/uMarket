-- =============================================================================
-- PUNTO 8 · MIGRACIONES PROPUESTAS — NO APLICADAS (3 de diciembre de 2026)
--
-- Esta carpeta NO es supabase/migrations: `supabase db push` no la ve.
-- No ejecutar nada sin autorización y sin haber corrido antes
-- punto8_diagnostico_solo_lectura.sql para confirmar contra la base real.
--
-- Solo índices: no cambia tablas, datos, permisos, RLS ni autenticación.
-- CONCURRENTLY no bloquea escrituras, pero no puede ir dentro de una
-- transacción: ejecutar cada sentencia sola en el SQL Editor (en producción).
-- Para que el historial local coincida, la migración que se guarde después
-- usa la misma definición con IF NOT EXISTS (allí ya existirá y no hace nada).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- M1 · Feed del inicio (prioridad ALTA)
-- Consulta: products WHERE is_available ORDER BY bumped_at DESC, id
--           LIMIT 120 OFFSET n   (repositorio_inicio_marketplace.dart:143)
-- Hoy ningún índice empieza por bumped_at (products_recientes_idx empieza por
-- store_id), así que cada carga del inicio, y cada recarga por un aviso de
-- Realtime, lee y ordena TODAS las publicaciones disponibles para quedarse
-- con 120. Con el índice parcial en el mismo orden, Postgres lee solo las
-- primeras 120 entradas ya ordenadas.
-- -----------------------------------------------------------------------------
create index concurrently if not exists products_feed_idx
  on public.products (bumped_at desc, id)
  where is_available;

-- Reversión M1:
-- drop index concurrently if exists public.products_feed_idx;


-- -----------------------------------------------------------------------------
-- M2 · Claves foráneas sin índice que se recorren al BORRAR una publicación
-- (prioridad MEDIA). El cron diario 'limpiar-publicaciones' y el dueño borran
-- productos. Por cada producto borrado, Postgres busca en:
--   · favorites.product_id   (ON DELETE CASCADE)  → la PK es (user_id, product_id),
--     no sirve para buscar por product_id: escaneo completo.
--   · order_items.product_id (ON DELETE SET NULL) → sin índice: escaneo completo.
-- Hoy son tablas chicas y no se nota; crece con el uso.
-- -----------------------------------------------------------------------------
create index concurrently if not exists favorites_producto_idx
  on public.favorites (product_id);

create index concurrently if not exists order_items_producto_idx
  on public.order_items (product_id);

-- Reversión M2:
-- drop index concurrently if exists public.favorites_producto_idx;
-- drop index concurrently if exists public.order_items_producto_idx;


-- -----------------------------------------------------------------------------
-- M3 · RLS: auth.uid() evaluado una vez por consulta y no por fila
-- (prioridad MEDIA, TOCA POLÍTICAS RLS: requiere autorización aparte).
--
-- No se incluye el SQL completo a propósito: hay que generarlo a partir de las
-- definiciones REALES (consulta 6 del diagnóstico), no de las migraciones,
-- para no revertir algún ajuste hecho a mano en producción. Es el mismo
-- predicado y la misma lógica; solo cambia `auth.uid()` por `(select auth.uid())`,
-- que Postgres calcula una vez (initPlan) en vez de por cada fila.
-- Ejemplo con la política de pedidos:
--
--   alter policy pedidos_de_las_partes on public.orders
--     using (buyer_id = (select auth.uid()) or seller_id = (select auth.uid()));
--
-- Reversión: el mismo ALTER POLICY con el texto anterior, que se guarda
-- desde pg_policies antes de cambiar nada.
-- -----------------------------------------------------------------------------


-- -----------------------------------------------------------------------------
-- NO PROPUESTO TODAVÍA (pendiente de verificar con la consulta 2):
--   · products_store_idx (store_id) parece redundante: products_recientes_idx
--     y products_creado_idx también empiezan por store_id. Solo se elimina si
--     idx_scan confirma que no se usa (y siempre con DROP ... CONCURRENTLY).
--   · Otras claves foráneas sin índice (orders.store_id, quick_sales.product_id,
--     tandas.product_id, notifications.order_id, ...): solo si aparecen en
--     seq_tup_read o en pg_stat_statements.
--   · Índice por view_count: solo lo usa la ruta de respaldo de "populares",
--     que únicamente corre si falla el ranking diario.
-- -----------------------------------------------------------------------------
