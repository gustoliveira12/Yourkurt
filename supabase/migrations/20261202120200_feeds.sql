-- As cinco listas de posts: Principal, Minhas comunidades, Seguindo, perfil e
-- comunidade. Cada uma escolhe (id, sort_key) na ordem sort_key desc, id desc,
-- corta em least(p_limit, 50) e monta os cards com get_post_cards.
--
-- Cursor: (p_before_key, p_before_id) é o último card da página anterior; a
-- próxima traz o que vem estritamente depois, (sort_key, id) < cursor. Se um
-- dos dois vier nulo, começa do topo. Para o filtro virar condição de índice,
-- o "sem cursor" é escrito como o cursor ('infinity', uuid máximo), que deixa
-- passar tudo.
--
-- Security invoker: a RLS de posts vale como em qualquer select. Mesmo assim os
-- feeds filtram comunidade aprovada por conta própria, porque a RLS deixa o
-- admin do site ver posts de comunidade pendente ou recusada. auth.uid() vai
-- como (select auth.uid()): assim vira parâmetro e pode usar índice mesmo sob
-- a RLS das tabelas.
--
-- Feeds de várias fontes (comunidades ou pessoas seguidas) leem em duas
-- passadas, porque cada linha lida de posts paga a RLS:
--   1. cabeças: o post mais novo de cada fonte abaixo do cursor;
--   2. piso: a L-ésima cabeça (L = tamanho da página). Há L posts distintos
--      >= piso, então a página inteira está >= piso. Só as fontes com cabeça
--      >= piso entram, e só com posts >= piso.
-- Sem L cabeças, o piso é -infinity e vale a leitura normal.
-- cur e fl são "materialized" de propósito: assim o cursor e o piso entram na
-- leitura de posts como valores de junção e viram condição de índice. Se o
-- planner os embutisse, o coalesce do piso seria tratado como possível
-- vazamento e ficaria para depois da RLS, lendo os posts antigos da fonte.

-- Perfil e Seguindo: posts de um autor, do mais novo ao mais antigo.
create index if not exists posts_user_created_idx
  on public.posts (user_id, created_at desc, id desc);

-- Principal. Candidatas: as comunidades aprovadas em que a pessoa entrou e as
-- aprovadas do mesmo tema delas; posts das próprias contam 6 h mais novos.
-- Quem não entrou em nenhuma vê as 10 aprovadas com mais posts nos últimos
-- 7 dias (empate: mais membros), sem bônus.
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
    join public.communities c on c.id = m.community_id and c.status = 'approved'
    where m.user_id = (select auth.uid())
  ),
  -- parte 3: excluir a oficial das relacionadas e pô-la no topo
  candidates as (
    select c.id,
      case when exists (select 1 from mine where mine.community_id = c.id)
        then interval '6 hours' else interval '0' end as bonus
    from public.communities c
    where c.status = 'approved'
      and c.theme in (select mine.theme from mine)
    union all
    (
      select c.id, interval '0'
      from public.communities c
      where c.status = 'approved'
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
  -- ordem por sort_key, e o cursor e o piso são deslocados pelo bônus.
  heads as (
    select cd.id as community_id, cd.bonus, h.created_at + cd.bonus as sort_key, h.id
    from candidates cd
    cross join cur
    cross join lateral (
      select p.created_at, p.id
      from public.posts p
      where p.community_id = cd.id
        and (p.created_at, p.id) < (cur.k - cd.bonus, cur.i)
      order by p.created_at desc, p.id desc
      limit 1
    ) h
  ),
  floor_head as (
    select sort_key, id from heads
    order by sort_key desc, id desc
    offset greatest(least(p_limit, 50), 1) - 1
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
    cross join lateral (
      select p.id, p.created_at + hd.bonus as sort_key
      from public.posts p
      where p.community_id = hd.community_id
        and (p.created_at, p.id) < (cur.k - hd.bonus, cur.i)
        and (p.created_at, p.id) >= (fl.k - hd.bonus, fl.i)
      order by p.created_at desc, p.id desc
      limit least(p_limit, 50)
    ) x
    where (hd.sort_key, hd.id) >= (fl.k, fl.i)
    order by x.sort_key desc, x.id desc
    limit least(p_limit, 50)
  )
  select c.*
  from (
    select array_agg(id order by sort_key desc, id desc) as ids,
      array_agg(sort_key order by sort_key desc, id desc) as keys
    from picked
  ) a
  cross join lateral public.get_post_cards(a.ids, a.keys) c
  order by c.sort_key desc, c.id desc;
$$;

-- Minhas comunidades: só as aprovadas em que a pessoa entrou, sem bônus.
create or replace function public.get_feed_my_communities(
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
  with cur as materialized (
    select
      case when p_before_key is null or p_before_id is null
        then 'infinity'::timestamptz else p_before_key end as k,
      case when p_before_key is null or p_before_id is null
        then 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid else p_before_id end as i
  ),
  heads as (
    select m.community_id, h.created_at, h.id
    from public.community_memberships m
    join public.communities cm on cm.id = m.community_id and cm.status = 'approved'
    cross join cur
    cross join lateral (
      select p.created_at, p.id
      from public.posts p
      where p.community_id = m.community_id
        and (p.created_at, p.id) < (cur.k, cur.i)
      order by p.created_at desc, p.id desc
      limit 1
    ) h
    where m.user_id = (select auth.uid())
  ),
  floor_head as (
    select created_at, id from heads
    order by created_at desc, id desc
    offset greatest(least(p_limit, 50), 1) - 1
    limit 1
  ),
  fl as materialized (
    select coalesce((select created_at from floor_head), '-infinity'::timestamptz) as k,
      coalesce((select id from floor_head), '00000000-0000-0000-0000-000000000000'::uuid) as i
  ),
  picked as (
    select x.id, x.created_at as sort_key
    from heads hd
    cross join cur
    cross join fl
    cross join lateral (
      select p.id, p.created_at
      from public.posts p
      where p.community_id = hd.community_id
        and (p.created_at, p.id) < (cur.k, cur.i)
        and (p.created_at, p.id) >= (fl.k, fl.i)
      order by p.created_at desc, p.id desc
      limit least(p_limit, 50)
    ) x
    where (hd.created_at, hd.id) >= (fl.k, fl.i)
    order by x.created_at desc, x.id desc
    limit least(p_limit, 50)
  )
  select c.*
  from (
    select array_agg(id order by sort_key desc, id desc) as ids,
      array_agg(sort_key order by sort_key desc, id desc) as keys
    from picked
  ) a
  cross join lateral public.get_post_cards(a.ids, a.keys) c
  order by c.sort_key desc, c.id desc;
$$;

-- Seguindo: posts de perfil e de comunidade aprovada de quem a pessoa segue
-- (follow aceito), sem os dela. Os de perfil passam pela RLS (privacidade).
create or replace function public.get_feed_following(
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
  with cur as materialized (
    select
      case when p_before_key is null or p_before_id is null
        then 'infinity'::timestamptz else p_before_key end as k,
      case when p_before_key is null or p_before_id is null
        then 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid else p_before_id end as i
  ),
  heads as (
    select f.following_id as user_id, h.created_at, h.id
    from public.follows f
    cross join cur
    cross join lateral (
      select p.created_at, p.id
      from public.posts p
      where p.user_id = f.following_id
        and (p.created_at, p.id) < (cur.k, cur.i)
        and (p.community_id is null or exists (
          select 1 from public.communities cm
          where cm.id = p.community_id and cm.status = 'approved'))
      order by p.created_at desc, p.id desc
      limit 1
    ) h
    where f.follower_id = (select auth.uid())
      and f.status = 'accepted'
      and f.following_id <> (select auth.uid())
  ),
  floor_head as (
    select created_at, id from heads
    order by created_at desc, id desc
    offset greatest(least(p_limit, 50), 1) - 1
    limit 1
  ),
  fl as materialized (
    select coalesce((select created_at from floor_head), '-infinity'::timestamptz) as k,
      coalesce((select id from floor_head), '00000000-0000-0000-0000-000000000000'::uuid) as i
  ),
  picked as (
    select x.id, x.created_at as sort_key
    from heads hd
    cross join cur
    cross join fl
    cross join lateral (
      select p.id, p.created_at
      from public.posts p
      where p.user_id = hd.user_id
        and (p.created_at, p.id) < (cur.k, cur.i)
        and (p.created_at, p.id) >= (fl.k, fl.i)
        and (p.community_id is null or exists (
          select 1 from public.communities cm
          where cm.id = p.community_id and cm.status = 'approved'))
      order by p.created_at desc, p.id desc
      limit least(p_limit, 50)
    ) x
    where (hd.created_at, hd.id) >= (fl.k, fl.i)
    order by x.created_at desc, x.id desc
    limit least(p_limit, 50)
  )
  select c.*
  from (
    select array_agg(id order by sort_key desc, id desc) as ids,
      array_agg(sort_key order by sort_key desc, id desc) as keys
    from picked
  ) a
  cross join lateral public.get_post_cards(a.ids, a.keys) c
  order by c.sort_key desc, c.id desc;
$$;

-- Perfil: todos os posts do autor (perfil e comunidade aprovada). Quem não
-- pode ver o perfil não vê nada, nem os posts de comunidade (decisão 3).
create or replace function public.get_profile_posts(
  p_user_id uuid,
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
  with picked as (
    select p.id, p.created_at as sort_key
    from public.posts p
    where public.can_view_profile(p_user_id)
      and p.user_id = p_user_id
      and (p.created_at, p.id) < (
        case when p_before_key is null or p_before_id is null
          then 'infinity'::timestamptz else p_before_key end,
        case when p_before_key is null or p_before_id is null
          then 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid else p_before_id end)
      and (p.community_id is null or exists (
        select 1 from public.communities cm
        where cm.id = p.community_id and cm.status = 'approved'))
    order by p.created_at desc, p.id desc
    limit least(p_limit, 50)
  )
  select c.*
  from (
    select array_agg(id order by sort_key desc, id desc) as ids,
      array_agg(sort_key order by sort_key desc, id desc) as keys
    from picked
  ) a
  cross join lateral public.get_post_cards(a.ids, a.keys) c
  order by c.sort_key desc, c.id desc;
$$;

-- Comunidade: os posts dela. A RLS cuida de pendente e recusada (só o admin
-- do site vê os posts delas).
create or replace function public.get_community_posts(
  p_community_id uuid,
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
  with picked as (
    select p.id, p.created_at as sort_key
    from public.posts p
    where p.community_id = p_community_id
      and (p.created_at, p.id) < (
        case when p_before_key is null or p_before_id is null
          then 'infinity'::timestamptz else p_before_key end,
        case when p_before_key is null or p_before_id is null
          then 'ffffffff-ffff-ffff-ffff-ffffffffffff'::uuid else p_before_id end)
    order by p.created_at desc, p.id desc
    limit least(p_limit, 50)
  )
  select c.*
  from (
    select array_agg(id order by sort_key desc, id desc) as ids,
      array_agg(sort_key order by sort_key desc, id desc) as keys
    from picked
  ) a
  cross join lateral public.get_post_cards(a.ids, a.keys) c
  order by c.sort_key desc, c.id desc;
$$;

revoke execute on function public.get_feed_main(timestamptz, uuid, int) from public, anon;
revoke execute on function public.get_feed_my_communities(timestamptz, uuid, int) from public, anon;
revoke execute on function public.get_feed_following(timestamptz, uuid, int) from public, anon;
revoke execute on function public.get_profile_posts(uuid, timestamptz, uuid, int) from public, anon;
revoke execute on function public.get_community_posts(uuid, timestamptz, uuid, int) from public, anon;
grant execute on function public.get_feed_main(timestamptz, uuid, int) to authenticated;
grant execute on function public.get_feed_my_communities(timestamptz, uuid, int) to authenticated;
grant execute on function public.get_feed_following(timestamptz, uuid, int) to authenticated;
grant execute on function public.get_profile_posts(uuid, timestamptz, uuid, int) to authenticated;
grant execute on function public.get_community_posts(uuid, timestamptz, uuid, int) to authenticated;
