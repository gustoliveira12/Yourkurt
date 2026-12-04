-- Paginação dos feeds de várias fontes (Principal e Seguindo) pelo cursor:
-- com mais fontes que p_limit, empates de created_at entre fontes e bônus
-- misturado, a soma das páginas tem de ser igual à ordem ingênua
-- (sort_key desc, id desc) sobre o mesmo conjunto visível. Protege a leitura
-- em duas passadas (cabeças + piso) de get_feed_main e get_feed_following.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Percorre um feed página a página, levando o último card como cursor, e
-- devolve os ids na ordem em que chegaram.
create function pg_temp.page_all(p_feed text, p_limit int)
returns table (ord int, post_id uuid)
language plpgsql as $$
declare
  v_key timestamptz;
  v_id uuid;
  v_count int;
  r record;
begin
  ord := 0;
  loop
    v_count := 0;
    for r in execute format('select id, sort_key from public.%I($1, $2, $3)', p_feed)
      using v_key, v_id, p_limit
    loop
      ord := ord + 1;
      v_count := v_count + 1;
      post_id := r.id;
      return next;
      v_key := r.sort_key;
      v_id := r.id;
    end loop;
    exit when v_count < p_limit;
    if ord > 2000 then
      raise exception 'paginação sem fim em %', p_feed;
    end if;
  end loop;
end;
$$;

-- Vera (quem lê), U1..U5 seguidos com follow aceito (U5 privada), U6 com pedido
-- pendente, U7 não seguida e Dono (cria as comunidades).
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
select '00000000-0000-0000-0000-000000000000',
  ('fa000000-0000-0000-0000-0000000000' || lpad(g::text, 2, '0'))::uuid,
  'authenticated', 'authenticated', 'pg' || g || '@feeds.local',
  json_build_object('name', 'Pg ' || g, 'username', 'pg_fd_' || g)
from generate_series(0, 8) g;
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set profile_visibility = 'private'
where id in ('fa000000-0000-0000-0000-000000000005', 'fa000000-0000-0000-0000-000000000006');
alter table public.profiles enable trigger profiles_privilege_guard;

-- Todo cadastro entra na comunidade oficial. A Vera sai dela: este teste é da
-- leitura em duas passadas do corpo, e naive_main não conhece o topo nem a
-- regra de que a oficial não traz relacionadas.
delete from public.community_memberships
where community_id = public.official_community_id()
  and user_id = 'fa000000-0000-0000-0000-000000000000';

-- Isola o teste dos dados do banco local (tudo volta no rollback): saem os
-- posts da oficial e as outras comunidades aprovadas que já existiam viram
-- recusadas, para os feeds só verem o que o teste cria.
delete from public.posts where community_id = public.official_community_id();
alter table public.communities disable trigger communities_guard_changes;
update public.communities set status = 'rejected' where status = 'approved' and not is_official;
alter table public.communities enable trigger communities_guard_changes;

-- Comunidades: K1..K3 (carreira) em que a Vera entra, com bônus; K4..K6
-- (carreira) relacionadas, sem bônus; K7 (estudos) fora do Principal; K8
-- (carreira) pendente.
alter table public.communities disable trigger communities_guard_changes;
insert into public.communities (id, name, slug, theme, status, created_by)
select ('fb000000-0000-0000-0000-0000000000' || lpad(g::text, 2, '0'))::uuid,
  'Pag K' || g, 'pag-k' || g,
  (case when g = 7 then 'estudos' else 'carreira' end)::public.community_theme,
  (case when g = 8 then 'pending' else 'approved' end)::public.community_status,
  'fa000000-0000-0000-0000-000000000008'
from generate_series(1, 8) g;
alter table public.communities enable trigger communities_guard_changes;

insert into public.community_memberships (community_id, user_id, role)
select ('fb000000-0000-0000-0000-0000000000' || lpad(g::text, 2, '0'))::uuid,
  'fa000000-0000-0000-0000-000000000000', 'member'
from generate_series(1, 3) g;

insert into public.follows (follower_id, following_id)
select 'fa000000-0000-0000-0000-000000000000',
  ('fa000000-0000-0000-0000-0000000000' || lpad(g::text, 2, '0'))::uuid
from generate_series(1, 6) g;
update public.follows set status = 'accepted'
where follower_id = 'fa000000-0000-0000-0000-000000000000'
  and following_id <> 'fa000000-0000-0000-0000-000000000006';

-- 120 posts determinísticos: created_at em horas cheias (muitos empates entre
-- fontes), incluindo diferenças de 6 h exatas, que empatam o bônus com o sem
-- bônus. Um a cada 4 vai para o perfil; autores U1..U7 e Dono.
insert into public.posts (id, user_id, community_id, content, created_at)
select ('f2000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid,
  ('fa000000-0000-0000-0000-0000000000' || lpad((1 + (g * 5) % 8)::text, 2, '0'))::uuid,
  case when g % 4 = 0 then null
    else ('fb000000-0000-0000-0000-0000000000' || lpad((1 + (g * 3) % 8)::text, 2, '0'))::uuid end,
  'pag ' || g,
  date_trunc('hour', now()) - ((g * 7) % 19) * interval '1 hour'
from generate_series(1, 120) g;

select pg_temp.login('fa000000-0000-0000-0000-000000000000');
set local role authenticated;

-- Ordem ingênua do Principal: comunidades aprovadas do tema das da Vera; as
-- dela com 6 h de bônus.
create temp view naive_main as
  select p.id,
    p.created_at + case when exists (
      select 1 from public.community_memberships m
      where m.community_id = p.community_id and m.user_id = auth.uid())
      then interval '6 hours' else interval '0' end as k
  from public.posts p
  join public.communities c on c.id = p.community_id and c.status = 'approved'
  where c.theme in (
    select c2.theme from public.community_memberships m2
    join public.communities c2 on c2.id = m2.community_id and c2.status = 'approved'
    where m2.user_id = auth.uid());

-- Ordem ingênua do Seguindo: posts visíveis de quem a Vera segue (aceito), de
-- perfil ou de comunidade aprovada.
create temp view naive_following as
  select p.id, p.created_at as k
  from public.posts p
  where p.user_id in (
      select f.following_id from public.follows f
      where f.follower_id = auth.uid() and f.status = 'accepted' and f.following_id <> auth.uid())
    and (p.community_id is null or exists (
      select 1 from public.communities c where c.id = p.community_id and c.status = 'approved'));

-- Os dados exercitam o que importa: mais fontes que p_limit e empates de
-- sort_key entre post com bônus e sem bônus.
select ok(
  (select count(distinct p.community_id) from public.posts p join naive_main n on n.id = p.id) > 3
  and exists (
    select 1 from naive_main a join naive_main b on a.k = b.k and a.id <> b.id
    join public.posts pa on pa.id = a.id join public.posts pb on pb.id = b.id
    where pa.created_at <> pb.created_at),
  'Principal: mais fontes que p_limit e empate entre bônus e sem bônus');
select ok(
  (select count(distinct p.user_id) from public.posts p join naive_following n on n.id = p.id) > 3
  and exists (
    select 1 from naive_following a join naive_following b on a.k = b.k and a.id <> b.id
    join public.posts pa on pa.id = a.id join public.posts pb on pb.id = b.id
    where pa.user_id <> pb.user_id),
  'Seguindo: mais fontes que p_limit e empate entre fontes');

select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_main', 1) order by ord$$,
  $$select id from naive_main order by k desc, id desc$$,
  'Principal, p_limit 1: páginas = ordem ingênua');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_main', 3) order by ord$$,
  $$select id from naive_main order by k desc, id desc$$,
  'Principal, p_limit 3: páginas = ordem ingênua');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_main', 7) order by ord$$,
  $$select id from naive_main order by k desc, id desc$$,
  'Principal, p_limit 7: páginas = ordem ingênua');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_following', 1) order by ord$$,
  $$select id from naive_following order by k desc, id desc$$,
  'Seguindo, p_limit 1: páginas = ordem ingênua');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_following', 3) order by ord$$,
  $$select id from naive_following order by k desc, id desc$$,
  'Seguindo, p_limit 3: páginas = ordem ingênua');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_following', 7) order by ord$$,
  $$select id from naive_following order by k desc, id desc$$,
  'Seguindo, p_limit 7: páginas = ordem ingênua');
reset role;

select * from finish();
rollback;
