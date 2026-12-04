-- Comunidades, parte 3: a comunidade oficial no Principal. Mesma assinatura,
-- grants e leitura em duas passadas (cabeças + piso) da 20261202120200, com
-- três mudanças:
--   1. a oficial fica fora das relacionadas (nem puxa as do tema dela, nem é
--      puxada por elas) e fora do critério "não entrou em nenhuma", que leva
--      às mais ativas (que também não a incluem);
--   2. para quem é membro, ela é uma comunidade como as outras no corpo, com o
--      bônus de 6 h;
--   3. topo: para quem é membro, na página 1 (cursor nulo), até 3 posts dela
--      dos últimos 3 dias, Alertas primeiro (is_alert desc, created_at desc,
--      id desc). A página continua com least(p_limit, 50) linhas: o topo e
--      depois o corpo.
--
-- Cursor: os ids do topo saem do corpo em toda chamada (calculados do mesmo
-- jeito, com o mesmo p_limit), então o topo não se repete nas páginas
-- seguintes. O topo tem no máximo least(p_limit, 50) - 1 posts: sobra sempre
-- uma vaga de corpo, e a última linha da página, que o frontend usa como
-- cursor, é de corpo. Se o corpo acabar, a página vem com menos de p_limit
-- linhas e o frontend para de pedir.
--
-- O sort_key das linhas do topo é o do corpo (created_at + 6 h), só para o
-- card ter um valor coerente; a ordem delas vem da posição no topo.
create or replace function public.get_feed_main(
  p_before_key timestamptz default null,
  p_before_id uuid default null,
  p_limit int default 20
)
returns setof public.post_card
language sql
stable
security invoker
set search_path = public
as $$
  with mine as (
    select m.community_id, c.theme
    from public.community_memberships m
    join public.communities c on c.id = m.community_id
      and c.status = 'approved' and not c.is_official
    where m.user_id = (select auth.uid())
  ),
  -- A oficial, só se a pessoa for membro.
  official as (
    select c.id
    from public.communities c
    join public.community_memberships m on m.community_id = c.id
      and m.user_id = (select auth.uid())
    where c.is_official and c.status = 'approved'
  ),
  -- Topo, calculado em toda chamada: na página 1 ele abre a página; nas
  -- outras, só serve para tirar esses ids do corpo.
  top as materialized (
    select coalesce(array_agg(t.id order by t.is_alert desc, t.created_at desc, t.id desc), '{}') as ids,
      coalesce(array_agg(t.created_at + interval '6 hours'
        order by t.is_alert desc, t.created_at desc, t.id desc), '{}') as keys
    from (
      select p.id, p.created_at, p.is_alert
      from official o
      join public.posts p on p.community_id = o.id
      where p.created_at >= now() - interval '3 days'
      order by p.is_alert desc, p.created_at desc, p.id desc
      limit greatest(least(3, least(p_limit, 50) - 1), 0)
    ) t
  ),
  -- Linhas de corpo desta página: na página 1, as vagas que o topo deixou.
  body_limit as materialized (
    select least(p_limit, 50) - case when p_before_key is null or p_before_id is null
      then cardinality(top.ids) else 0 end as n
    from top
  ),
  candidates as (
    select c.id,
      case when exists (select 1 from mine where mine.community_id = c.id)
        then interval '6 hours' else interval '0' end as bonus
    from public.communities c
    where c.status = 'approved'
      and not c.is_official
      and c.theme in (select mine.theme from mine)
    union all
    select o.id, interval '6 hours' from official o
    union all
    (
      select c.id, interval '0'
      from public.communities c
      where c.status = 'approved'
        and not c.is_official
        and not exists (select 1 from mine)
      order by (
          select count(*) from public.posts p
          where p.community_id = c.id and p.created_at > now() - interval '7 days'
        ) desc,
        c.members_count desc,
        c.id
      limit 10
    )
  ),
  cur as materialized (
    select
      case when p_before_key is null or p_before_id is null
        then 'infinity'::timestamptz else p_before_key end as k,
      case when p_before_key is null or p_before_id is null
        then 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid else p_before_id end as i
  ),
  -- Dentro de uma comunidade o bônus é constante: a ordem por created_at é a
  -- ordem por sort_key, e o cursor e o piso são deslocados pelo bônus. Os ids
  -- do topo saem das cabeças e da leitura, com o mesmo filtro nas duas.
  heads as (
    select cd.id as community_id, cd.bonus, h.created_at + cd.bonus as sort_key, h.id
    from candidates cd
    cross join cur
    cross join top
    cross join lateral (
      select p.created_at, p.id
      from public.posts p
      where p.community_id = cd.id
        and (p.created_at, p.id) < (cur.k - cd.bonus, cur.i)
        and p.id <> all (top.ids)
      order by p.created_at desc, p.id desc
      limit 1
    ) h
  ),
  floor_head as (
    select sort_key, id from heads
    order by sort_key desc, id desc
    offset greatest((select n from body_limit), 1) - 1
    limit 1
  ),
  fl as materialized (
    select coalesce((select sort_key from floor_head), '-infinity'::timestamptz) as k,
      coalesce((select id from floor_head), '00000000-0000-0000-0000-000000000000'::uuid) as i
  ),
  picked as (
    select x.id, x.sort_key
    from heads hd
    cross join cur
    cross join fl
    cross join top
    cross join lateral (
      select p.id, p.created_at + hd.bonus as sort_key
      from public.posts p
      where p.community_id = hd.community_id
        and (p.created_at, p.id) < (cur.k - hd.bonus, cur.i)
        and (p.created_at, p.id) >= (fl.k - hd.bonus, fl.i)
        and p.id <> all (top.ids)
      order by p.created_at desc, p.id desc
      limit least(p_limit, 50)
    ) x
    where (hd.sort_key, hd.id) >= (fl.k, fl.i)
    order by x.sort_key desc, x.id desc
    limit (select n from body_limit)
  )
  select c.*
  from (
    select
      case when p_before_key is null or p_before_id is null then top.ids else '{}' end
        || coalesce(b.ids, '{}') as ids,
      case when p_before_key is null or p_before_id is null then top.keys else '{}' end
        || coalesce(b.keys, '{}') as keys
    from top
    cross join (
      select array_agg(id order by sort_key desc, id desc) as ids,
        array_agg(sort_key order by sort_key desc, id desc) as keys
      from picked
    ) b
  ) a
  cross join lateral public.get_post_cards(a.ids, a.keys) c
  order by array_position(a.ids, c.id);
$$;

revoke execute on function public.get_feed_main(timestamptz, uuid, int) from public, anon;
grant execute on function public.get_feed_main(timestamptz, uuid, int) to authenticated;
