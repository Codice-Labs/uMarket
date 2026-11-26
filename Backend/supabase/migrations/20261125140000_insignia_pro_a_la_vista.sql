-- ============================================================================
-- La insignia PRO, a la vista de todos
-- ============================================================================
-- Quien tiene U market Pro lleva una insignia junto a su nombre y un anillo
-- en su foto, como LinkedIn Premium: la ven todos, y es lo que lo diferencia
-- de quien no lo tiene. La app pregunta, por los nombres que esta mostrando,
-- quienes son Pro. Devuelve solo los ids: no dice por que lo tienen
-- (creador, regalo o pago) ni hasta cuando.
--
-- Requiere 20261125120100_u_market_pro.sql (usa tiene_pro).
-- ============================================================================

begin;

create or replace function public.quienes_son_pro(p_usuarios uuid[])
returns uuid[]
language sql
stable
security definer
set search_path = public
as $$
  -- Hasta 500 por consulta: una pantalla nunca muestra tantos nombres.
  select coalesce(array_agg(distinct u), '{}')
    from unnest(p_usuarios[1:500]) as u
   where public.tiene_pro(u);
$$;

revoke all on function public.quienes_son_pro(uuid[]) from public;
grant execute on function public.quienes_son_pro(uuid[]) to authenticated;

do $$
begin
  if public.quienes_son_pro(array[gen_random_uuid()]) <> '{}'::uuid[] then
    raise exception 'FALLO: alguien sin Pro aparecio como Pro';
  end if;
  if public.quienes_son_pro('{}'::uuid[]) <> '{}'::uuid[] then
    raise exception 'FALLO: una lista vacia no devuelve vacio';
  end if;
end;
$$;

commit;
