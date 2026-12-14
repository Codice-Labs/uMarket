-- =============================================================================
-- PUNTO 8 · DIAGNÓSTICO DE SOLO LECTURA (3 de diciembre de 2026)
-- Pegar en el SQL Editor de Supabase (proyecto tujqaxohgpeoxxezbzzp).
-- Ninguna consulta escribe nada: son SELECT a catálogos y estadísticas, y
-- EXPLAIN sin ANALYZE (planifica, no ejecuta).
-- Ejecutar de a un bloque y guardar el resultado.
-- =============================================================================

-- 1 · Índices reales de las tablas calientes (para comparar con las migraciones)
select tablename, indexname, indexdef
  from pg_indexes
 where schemaname = 'public'
   and tablename in ('products','orders','order_items','order_events',
                     'mensajes_pedido','stores','advertisements','favorites',
                     'notifications','product_views','quick_sales','tandas')
 order by tablename, indexname;

-- 2 · Uso de cada índice: idx_scan = 0 desde el último reset de estadísticas
--     indica un candidato a eliminar (NO se elimina nada sin revisar).
select s.relname as tabla, s.indexrelname as indice, s.idx_scan,
       pg_size_pretty(pg_relation_size(s.indexrelid)) as tamano
  from pg_stat_user_indexes s
 where s.schemaname = 'public'
 order by s.idx_scan asc, pg_relation_size(s.indexrelid) desc;

-- 3 · Tablas leídas por escaneo secuencial (seq_tup_read alto = falta índice)
select relname as tabla, seq_scan, seq_tup_read, idx_scan, n_live_tup,
       n_tup_upd, n_tup_hot_upd
  from pg_stat_user_tables
 where schemaname = 'public'
 order by seq_tup_read desc
 limit 20;

-- 4 · Consultas más costosas (requiere pg_stat_statements, activa por
--     defecto en Supabase)
select round(total_exec_time::numeric, 0) as ms_total, calls,
       round(mean_exec_time::numeric, 2) as ms_media,
       left(regexp_replace(query, '\s+', ' ', 'g'), 220) as consulta
  from extensions.pg_stat_statements
 order by total_exec_time desc
 limit 25;

-- 5 · Plan de la consulta del feed del inicio (EXPLAIN sin ANALYZE: no la
--     ejecuta). Buscar "Seq Scan on products" + "Sort": es lo que arregla M1.
explain
select id, bumped_at
  from public.products
 where is_available
 order by bumped_at desc, id
 limit 120;

-- 6 · Políticas RLS que llaman auth.uid() por fila (ver propuesta M3)
select tablename, policyname, cmd, qual, with_check
  from pg_policies
 where schemaname = 'public'
   and (qual like '%auth.uid()%' or with_check like '%auth.uid()%')
 order by tablename, policyname;

-- 7 · Tamaño de las tablas (para dimensionar el beneficio)
select relname as tabla, n_live_tup as filas,
       pg_size_pretty(pg_total_relation_size(relid)) as tamano_total
  from pg_stat_user_tables
 where schemaname = 'public'
 order by pg_total_relation_size(relid) desc
 limit 20;

-- 8 · Tablas publicadas en Realtime y su REPLICA IDENTITY
select c.relname as tabla,
       case c.relreplident when 'f' then 'FULL' when 'd' then 'por defecto'
            when 'n' then 'nada' when 'i' then 'índice' end as replica_identity
  from pg_publication_tables p
  join pg_class c on c.relname = p.tablename
  join pg_namespace n on n.oid = c.relnamespace and n.nspname = p.schemaname
 where p.pubname = 'supabase_realtime'
 order by 1;
