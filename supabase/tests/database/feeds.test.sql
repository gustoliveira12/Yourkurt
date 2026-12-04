-- As cinco listas de posts: Principal, Minhas comunidades, Seguindo, perfil e
-- comunidade, com cursor (sort_key, id).
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(47);

-- Entra como um usuário, como o PostgREST faz com o JWT.
create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Ana (admin do site), Bia, Caio (não entrou em nada), Duda (perfil privado),
-- Edu (só na comunidade E) e Dono (cria as comunidades aprovadas).
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ana@feeds.local', '{"name":"Ana","username":"ana_fd"}'),
  ('00000000-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@feeds.local', '{"name":"Bia","username":"bia_fd"}'),
  ('00000000-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'caio@feeds.local', '{"name":"Caio","username":"caio_fd"}'),
  ('00000000-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'duda@feeds.local', '{"name":"Duda","username":"duda_fd"}'),
  ('00000000-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'edu@feeds.local', '{"name":"Edu","username":"edu_fd"}'),
  ('00000000-0000-0000-0000-000000000000', 'fe000000-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 'dono@feeds.local', '{"name":"Dono","username":"dono_fd"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true where id = 'fe000000-0000-0000-0000-000000000001';
update public.profiles set profile_visibility = 'private' where id = 'fe000000-0000-0000-0000-000000000004';
alter table public.profiles enable trigger profiles_privilege_guard;

-- Todo cadastro entra na comunidade oficial. Caio sai dela para continuar sendo
-- quem não entrou em nenhuma comunidade.
delete from public.community_memberships
where community_id = public.official_community_id()
  and user_id = 'fe000000-0000-0000-0000-000000000003';

-- Isola o teste dos dados do banco local (tudo volta no rollback): saem os
-- posts da oficial e as outras comunidades aprovadas que já existiam viram
-- recusadas, para os feeds só verem o que o teste cria.
delete from public.posts where community_id = public.official_community_id();
alter table public.communities disable trigger communities_guard_changes;
update public.communities set status = 'rejected' where status = 'approved' and not is_official;
alter table public.communities enable trigger communities_guard_changes;

-- Comunidades: A e B (games), C (musica), E (esportes) e F (carreira)
-- aprovadas, do Dono. P (games) pendente, pedida pela Ana. O trigger de guarda
-- é desligado só para gravar o status, como no seed; o de dono continua ligado.
alter table public.communities disable trigger communities_guard_changes;
insert into public.communities (id, name, slug, theme, status, created_by) values
  ('fc000000-0000-0000-0000-00000000000a', 'Feed A', 'feed-a', 'games', 'approved', 'fe000000-0000-0000-0000-000000000006'),
  ('fc000000-0000-0000-0000-00000000000b', 'Feed B', 'feed-b', 'games', 'approved', 'fe000000-0000-0000-0000-000000000006'),
  ('fc000000-0000-0000-0000-00000000000c', 'Feed C', 'feed-c', 'musica', 'approved', 'fe000000-0000-0000-0000-000000000006'),
  ('fc000000-0000-0000-0000-00000000000e', 'Feed E', 'feed-e', 'esportes', 'approved', 'fe000000-0000-0000-0000-000000000006'),
  ('fc000000-0000-0000-0000-00000000000f', 'Feed F', 'feed-f', 'carreira', 'approved', 'fe000000-0000-0000-0000-000000000006'),
  ('fc000000-0000-0000-0000-0000000000ff', 'Feed P', 'feed-p', 'games', 'pending', 'fe000000-0000-0000-0000-000000000001');
alter table public.communities enable trigger communities_guard_changes;

-- Ana, Bia e Duda entram em A; Edu entra em E. Ana já é dona de P (pendente).
insert into public.community_memberships (community_id, user_id, role) values
  ('fc000000-0000-0000-0000-00000000000a', 'fe000000-0000-0000-0000-000000000001', 'member'),
  ('fc000000-0000-0000-0000-00000000000a', 'fe000000-0000-0000-0000-000000000002', 'member'),
  ('fc000000-0000-0000-0000-00000000000a', 'fe000000-0000-0000-0000-000000000004', 'member'),
  ('fc000000-0000-0000-0000-00000000000e', 'fe000000-0000-0000-0000-000000000005', 'member');

-- Bia segue Caio (aceito) e pede para seguir Duda (fica pendente, ela é
-- privada). Ana segue Caio.
insert into public.follows (follower_id, following_id) values
  ('fe000000-0000-0000-0000-000000000002', 'fe000000-0000-0000-0000-000000000003'),
  ('fe000000-0000-0000-0000-000000000002', 'fe000000-0000-0000-0000-000000000004'),
  ('fe000000-0000-0000-0000-000000000001', 'fe000000-0000-0000-0000-000000000003');

-- Posts. O de A da Ana é 3 h mais velho que o de B, mas o bônus de 6 h o põe
-- na frente. Caio posta no perfil, em C e (dado de defesa) em P, pendente.
insert into public.posts (id, user_id, community_id, content, created_at) values
  ('f1000000-0000-0000-0000-000000000001', 'fe000000-0000-0000-0000-000000000001', 'fc000000-0000-0000-0000-00000000000a', 'Ana em A', now() - interval '3 hours'),
  ('f1000000-0000-0000-0000-000000000002', 'fe000000-0000-0000-0000-000000000006', 'fc000000-0000-0000-0000-00000000000b', 'Dono em B', now() - interval '1 minute'),
  ('f1000000-0000-0000-0000-000000000003', 'fe000000-0000-0000-0000-000000000004', 'fc000000-0000-0000-0000-00000000000a', 'Duda em A', now() - interval '5 hours'),
  ('f1000000-0000-0000-0000-000000000004', 'fe000000-0000-0000-0000-000000000004', null, 'Duda no perfil', now() - interval '10 minutes'),
  ('f1000000-0000-0000-0000-000000000005', 'fe000000-0000-0000-0000-000000000002', 'fc000000-0000-0000-0000-00000000000a', 'Bia em A', now() - interval '6 hours'),
  ('f1000000-0000-0000-0000-000000000006', 'fe000000-0000-0000-0000-000000000002', null, 'Bia no perfil', now() - interval '20 minutes'),
  ('f1000000-0000-0000-0000-000000000007', 'fe000000-0000-0000-0000-000000000003', null, 'Caio no perfil', now() - interval '30 minutes'),
  ('f1000000-0000-0000-0000-000000000008', 'fe000000-0000-0000-0000-000000000003', 'fc000000-0000-0000-0000-00000000000c', 'Caio em C', now() - interval '40 minutes'),
  ('f1000000-0000-0000-0000-000000000009', 'fe000000-0000-0000-0000-000000000003', 'fc000000-0000-0000-0000-0000000000ff', 'Caio em P', now() - interval '50 minutes'),
  ('f1000000-0000-0000-0000-00000000000a', 'fe000000-0000-0000-0000-000000000001', 'fc000000-0000-0000-0000-0000000000ff', 'Ana em P', now() - interval '1 minute');

-- E: 25 posts do Edu com o mesmo created_at (virada de página). F: 60 posts,
-- para o teto de 50 por página.
insert into public.posts (user_id, community_id, content, created_at)
select 'fe000000-0000-0000-0000-000000000005', 'fc000000-0000-0000-0000-00000000000e', 'E ' || g, now() - interval '2 days'
from generate_series(1, 25) g;
insert into public.posts (user_id, community_id, content, created_at)
select 'fe000000-0000-0000-0000-000000000006', 'fc000000-0000-0000-0000-00000000000f', 'F ' || g, now() - interval '3 days' - g * interval '1 minute'
from generate_series(1, 60) g;

-- Ana: admin, membro de A e dona de P (pendente).
select pg_temp.login('fe000000-0000-0000-0000-000000000001');
set local role authenticated;

select set_eq($$select community_id from public.get_feed_main()$$,
  $$values ('fc000000-0000-0000-0000-00000000000a'::uuid), ('fc000000-0000-0000-0000-00000000000b'::uuid)$$,
  'Principal: as minhas + as do mesmo tema; nada de C nem de P');
select is((select id from public.get_feed_main() limit 1), 'f1000000-0000-0000-0000-000000000001'::uuid,
  'bônus de 6 h: post de A 3 h mais velho que o de B vem antes');
select results_eq(
  $$select sort_key = created_at + interval '6 hours', sort_key = created_at from public.get_feed_main()
    where id in ('f1000000-0000-0000-0000-000000000001', 'f1000000-0000-0000-0000-000000000002')$$,
  $$values (true, false), (false, true)$$,
  'sort_key com bônus só nas comunidades da pessoa');
select results_eq(
  $$select id from public.get_feed_main(
    (select sort_key from public.get_feed_main() limit 1),
    (select id from public.get_feed_main() limit 1), 1)$$,
  $$values ('f1000000-0000-0000-0000-000000000003'::uuid)$$,
  'cursor do Principal segue a ordem com bônus');
select ok(not exists(select 1 from public.get_feed_main() where community_id = 'fc000000-0000-0000-0000-0000000000ff'),
  'admin: sem pendente no Principal');
select set_eq($$select distinct community_id from public.get_feed_my_communities()$$,
  $$values ('fc000000-0000-0000-0000-00000000000a'::uuid)$$,
  'Minhas comunidades: só as aprovadas em que entrou (P pendente fica de fora)');
select ok(not exists(select 1 from public.get_feed_following() where community_id = 'fc000000-0000-0000-0000-0000000000ff'),
  'admin: sem pendente no Seguindo');
select set_eq($$select id from public.get_profile_posts('fe000000-0000-0000-0000-000000000001')$$,
  $$values ('f1000000-0000-0000-0000-000000000001'::uuid)$$,
  'perfil próprio do admin: sem o post da comunidade pendente');
select set_eq($$select id from public.get_profile_posts('fe000000-0000-0000-0000-000000000003')$$,
  $$values ('f1000000-0000-0000-0000-000000000007'::uuid), ('f1000000-0000-0000-0000-000000000008'::uuid)$$,
  'perfil do Caio: perfil e comunidade aprovada, sem pendente');
reset role;

-- Caio não entrou em nada: Principal mostra as mais ativas, sem bônus.
select pg_temp.login('fe000000-0000-0000-0000-000000000003');
set local role authenticated;
select ok(exists(select 1 from public.get_feed_main()), 'quem não entrou em nada vê as mais ativas');
select ok(not exists(select 1 from public.get_feed_main() where sort_key <> created_at),
  'mais ativas: sem bônus');
select ok(not exists(select 1 from public.get_feed_main() where community_id is null),
  'Principal só tem posts de comunidade');
reset role;

-- Bia: membro de A, segue Caio, pediu para seguir Duda (pendente).
select pg_temp.login('fe000000-0000-0000-0000-000000000002');
set local role authenticated;
select ok(exists(select 1 from public.get_feed_main() where id = 'f1000000-0000-0000-0000-000000000003'),
  'post de comunidade da privada aparece no Principal');
select ok(not exists(select 1 from public.get_feed_main() where community_id is null),
  'post de perfil da privada não aparece no Principal');
select ok(not exists(select 1 from public.get_feed_following() where user_id = 'fe000000-0000-0000-0000-000000000004'),
  'Seguindo exige seguir (pedido pendente não conta)');
select is((select count(*) from public.get_profile_posts('fe000000-0000-0000-0000-000000000004'))::int, 0,
  'perfil privado: nada, nem os posts de comunidade');
select set_eq($$select distinct user_id from public.get_feed_following()$$,
  $$values ('fe000000-0000-0000-0000-000000000003'::uuid)$$,
  'Seguindo da Bia: só o Caio, sem os posts da própria Bia');
select ok(
  exists(select 1 from public.get_feed_following() where id = 'f1000000-0000-0000-0000-000000000007' and community_id is null)
  and exists(select 1 from public.get_feed_following() where id = 'f1000000-0000-0000-0000-000000000008' and community_id is not null),
  'Seguindo traz post de perfil e post de comunidade do Caio');
select results_eq(
  $$select id from public.get_profile_posts('fe000000-0000-0000-0000-000000000003',
    (select sort_key from public.get_profile_posts('fe000000-0000-0000-0000-000000000003') limit 1),
    (select id from public.get_profile_posts('fe000000-0000-0000-0000-000000000003') limit 1))$$,
  $$values ('f1000000-0000-0000-0000-000000000008'::uuid)$$,
  'cursor do perfil');
select set_eq($$select id from public.get_community_posts('fc000000-0000-0000-0000-00000000000a')$$,
  $$values ('f1000000-0000-0000-0000-000000000001'::uuid), ('f1000000-0000-0000-0000-000000000003'::uuid), ('f1000000-0000-0000-0000-000000000005'::uuid)$$,
  'posts da comunidade A');
select is((select count(*) from public.get_community_posts('fc000000-0000-0000-0000-0000000000ff'))::int, 0,
  'comunidade pendente: nada para quem não é admin');
reset role;

-- Edu: 25 posts com o mesmo created_at em E.
select pg_temp.login('fe000000-0000-0000-0000-000000000005');
set local role authenticated;
select is((select count(distinct id) from (
  select id from public.get_feed_my_communities()
  union all
  select id from public.get_feed_my_communities(
    (select sort_key from public.get_feed_my_communities() offset 19 limit 1),
    (select id from public.get_feed_my_communities() offset 19 limit 1))) t)::int, 25,
  'cursor sem repetir nem pular');
select results_eq(
  $$select (select count(*) from public.get_feed_my_communities())::int,
    (select count(*) from public.get_feed_my_communities(
      (select sort_key from public.get_feed_my_communities() offset 19 limit 1),
      (select id from public.get_feed_my_communities() offset 19 limit 1)))::int$$,
  $$values (20, 5)$$,
  'página de 20 e o resto na seguinte');
select results_eq(
  $$select id from public.get_feed_my_communities()$$,
  $$select id from public.posts where community_id = 'fc000000-0000-0000-0000-00000000000e' order by created_at desc, id desc limit 20$$,
  'ordem sort_key desc, id desc');
select results_eq(
  $$select id from public.get_feed_my_communities((select max(created_at) from public.posts where community_id = 'fc000000-0000-0000-0000-00000000000e'), null)$$,
  $$select id from public.get_feed_my_communities()$$,
  'cursor com um lado nulo começa do topo');
select is((select count(*) from public.get_community_posts('fc000000-0000-0000-0000-00000000000f', null, null, 100))::int, 50,
  'teto de 50 por página');
select is((select count(*) from public.get_community_posts('fc000000-0000-0000-0000-00000000000f', null, null, 3))::int, 3,
  'p_limit menor vale');
select is((select count(*) from public.get_feed_following())::int, 0, 'Seguindo vazio para quem não segue ninguém');
reset role;

-- Parte 3: a comunidade oficial no Principal. Fica no fim para não mexer nas
-- asserções de cima (Ana e Edu são membros da oficial desde o cadastro).
-- Percorre um feed página a página, com o último card como cursor.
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

-- Bia sai da oficial e entra em R (avisos_espro, o tema da oficial), que a
-- Ana não segue. Caio continua fora de tudo por enquanto.
delete from public.community_memberships
where community_id = public.official_community_id()
  and user_id = 'fe000000-0000-0000-0000-000000000002';
alter table public.communities disable trigger communities_guard_changes;
insert into public.communities (id, name, slug, theme, status, created_by) values
  ('fc000000-0000-0000-0000-00000000001a', 'Feed R', 'feed-r', 'avisos_espro', 'approved', 'fe000000-0000-0000-0000-000000000006');
alter table public.communities enable trigger communities_guard_changes;
insert into public.community_memberships (community_id, user_id, role) values
  ('fc000000-0000-0000-0000-00000000001a', 'fe000000-0000-0000-0000-000000000002', 'member');

-- Oficial (posts da Ana, que é admin): 4 nos últimos 3 dias, o Alerta é o
-- mais velho deles, e 1 de 5 dias. R tem 1 post. B ganha mais 20, para o
-- Principal da Ana passar de 20 posts.
insert into public.posts (id, user_id, community_id, content, is_alert, created_at) values
  ('f3000000-0000-0000-0000-000000000001', 'fe000000-0000-0000-0000-000000000001', public.official_community_id(), 'Alerta', true, now() - interval '2 days'),
  ('f3000000-0000-0000-0000-000000000002', 'fe000000-0000-0000-0000-000000000001', public.official_community_id(), 'Oficial novo 1', false, now() - interval '1 hour'),
  ('f3000000-0000-0000-0000-000000000003', 'fe000000-0000-0000-0000-000000000001', public.official_community_id(), 'Oficial novo 2', false, now() - interval '2 hours'),
  ('f3000000-0000-0000-0000-000000000004', 'fe000000-0000-0000-0000-000000000001', public.official_community_id(), 'Oficial novo 3', false, now() - interval '4 hours'),
  ('f3000000-0000-0000-0000-000000000005', 'fe000000-0000-0000-0000-000000000001', public.official_community_id(), 'Oficial de 5 dias', false, now() - interval '5 days'),
  ('f3000000-0000-0000-0000-000000000006', 'fe000000-0000-0000-0000-000000000006', 'fc000000-0000-0000-0000-00000000001a', 'Dono em R', false, now() - interval '2 minutes');
insert into public.posts (user_id, community_id, content, created_at)
select 'fe000000-0000-0000-0000-000000000006', 'fc000000-0000-0000-0000-00000000000b', 'B ' || g, now() - interval '1 day' - g * interval '1 minute'
from generate_series(1, 20) g;

-- Ana: membro de A e da oficial. Corpo esperado: A e a oficial com bônus, B
-- (mesmo tema de A) sem bônus, R nunca; sem os 3 do topo.
select pg_temp.login('fe000000-0000-0000-0000-000000000001');
set local role authenticated;
select results_eq(
  $$select id from public.get_feed_main() limit 3$$,
  $$values ('f3000000-0000-0000-0000-000000000001'::uuid), ('f3000000-0000-0000-0000-000000000002'::uuid), ('f3000000-0000-0000-0000-000000000003'::uuid)$$,
  'topo: Alerta primeiro, depois os oficiais mais novos, até 3');
select is((select count(*) from public.get_feed_main())::int, 20, 'página 1 com 20 no total (topo + corpo)');
select ok(not exists(
    select 1 from public.get_feed_main(
      (select sort_key from public.get_feed_main() offset 19 limit 1),
      (select id from public.get_feed_main() offset 19 limit 1))
    where id in ('f3000000-0000-0000-0000-000000000001', 'f3000000-0000-0000-0000-000000000002', 'f3000000-0000-0000-0000-000000000003')),
  'topo não se repete na página 2');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_main', 20) order by ord$$,
  $$select id from (
      select v.id, 0 as g, v.o, null::timestamptz as k
      from (values (1, 'f3000000-0000-0000-0000-000000000001'::uuid), (2, 'f3000000-0000-0000-0000-000000000002'::uuid),
        (3, 'f3000000-0000-0000-0000-000000000003'::uuid)) v(o, id)
      union all
      select p.id, 1, 0, p.created_at + case when p.community_id = 'fc000000-0000-0000-0000-00000000000b'
        then interval '0' else interval '6 hours' end
      from public.posts p
      where p.community_id in ('fc000000-0000-0000-0000-00000000000a', 'fc000000-0000-0000-0000-00000000000b', public.official_community_id())
        and p.id not in ('f3000000-0000-0000-0000-000000000001', 'f3000000-0000-0000-0000-000000000002', 'f3000000-0000-0000-0000-000000000003')
    ) x order by g, o, k desc, id desc$$,
  'todas as páginas: o topo e depois o corpo na ordem, sem repetir nem pular');
select ok(exists(select 1 from pg_temp.page_all('get_feed_main', 20) where post_id = 'f3000000-0000-0000-0000-000000000005' and ord > 3),
  'post oficial de 5 dias aparece no corpo');
select is((select sort_key - created_at from public.get_feed_main() where id = 'f3000000-0000-0000-0000-000000000004'), interval '6 hours',
  'post oficial fora do topo entra no corpo com o bônus de 6 h');
select ok(not exists(
    select 1 from pg_temp.page_all('get_feed_main', 20) a join public.posts p on p.id = a.post_id
    where p.community_id = 'fc000000-0000-0000-0000-00000000001a'),
  'relacionadas: o tema da oficial não traz R, de avisos_espro');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_main', 1) order by ord$$,
  $$select p.id from public.posts p
    where p.community_id in ('fc000000-0000-0000-0000-00000000000a', 'fc000000-0000-0000-0000-00000000000b', public.official_community_id())
    order by p.created_at + case when p.community_id = 'fc000000-0000-0000-0000-00000000000b'
      then interval '0' else interval '6 hours' end desc, p.id desc$$,
  'p_limit 1: sem topo, a última linha da página é sempre de corpo');
select results_eq(
  $$select post_id from pg_temp.page_all('get_feed_main', 3) order by ord$$,
  $$select id from (
      select v.id, 0 as g, v.o, null::timestamptz as k
      from (values (1, 'f3000000-0000-0000-0000-000000000001'::uuid), (2, 'f3000000-0000-0000-0000-000000000002'::uuid)) v(o, id)
      union all
      select p.id, 1, 0, p.created_at + case when p.community_id = 'fc000000-0000-0000-0000-00000000000b'
        then interval '0' else interval '6 hours' end
      from public.posts p
      where p.community_id in ('fc000000-0000-0000-0000-00000000000a', 'fc000000-0000-0000-0000-00000000000b', public.official_community_id())
        and p.id not in ('f3000000-0000-0000-0000-000000000001', 'f3000000-0000-0000-0000-000000000002')
    ) x order by g, o, k desc, id desc$$,
  'p_limit 3: topo de até p_limit - 1 e o resto pelo corpo');
select ok(exists(select 1 from public.get_feed_my_communities() where community_id = public.official_community_id()),
  'Minhas comunidades: a oficial aparece para quem é membro');
reset role;

-- Bia saiu da oficial e entrou em R (mesmo tema da oficial).
select pg_temp.login('fe000000-0000-0000-0000-000000000002');
set local role authenticated;
select ok(not exists(
    select 1 from (select community_id from public.get_feed_main() limit 3) t
    where community_id = public.official_community_id()),
  'quem saiu da oficial: nenhuma das 3 primeiras linhas é da oficial');
select ok(not exists(
    select 1 from pg_temp.page_all('get_feed_main', 20) a join public.posts p on p.id = a.post_id
    where p.community_id = public.official_community_id()),
  'quem saiu da oficial: ela não volta como relacionada de R');
select ok(exists(select 1 from pg_temp.page_all('get_feed_main', 20) where post_id = 'f3000000-0000-0000-0000-000000000006'),
  'R, em que a Bia entrou, aparece no Principal dela');
reset role;

-- Caio fora de tudo: as mais ativas não incluem a oficial.
select pg_temp.login('fe000000-0000-0000-0000-000000000003');
set local role authenticated;
select ok(not exists(
    select 1 from pg_temp.page_all('get_feed_main', 20) a join public.posts p on p.id = a.post_id
    where p.community_id = public.official_community_id()),
  'mais ativas: sem a oficial para quem não é membro');
reset role;

-- Caio volta para a oficial, a única comunidade dele.
insert into public.community_memberships (community_id, user_id, role) values
  (public.official_community_id(), 'fe000000-0000-0000-0000-000000000003', 'member');
select pg_temp.login('fe000000-0000-0000-0000-000000000003');
set local role authenticated;
select ok(exists(
    select 1 from pg_temp.page_all('get_feed_main', 20) a join public.posts p on p.id = a.post_id
    where p.community_id in ('fc000000-0000-0000-0000-00000000000e', 'fc000000-0000-0000-0000-00000000000f')),
  'só na oficial: recebe as mais ativas');
select results_eq(
  $$select id from public.get_feed_main() limit 3$$,
  $$values ('f3000000-0000-0000-0000-000000000001'::uuid), ('f3000000-0000-0000-0000-000000000002'::uuid), ('f3000000-0000-0000-0000-000000000003'::uuid)$$,
  'só na oficial: topo também');
select is((select sort_key - created_at from public.get_feed_main() where id = 'f3000000-0000-0000-0000-000000000004'), interval '6 hours',
  'só na oficial: o corpo da oficial tem o bônus de 6 h');
reset role;

select ok(not has_function_privilege('anon', 'public.get_feed_main(timestamptz, uuid, integer)', 'execute')
  and not has_function_privilege('anon', 'public.get_feed_my_communities(timestamptz, uuid, integer)', 'execute')
  and not has_function_privilege('anon', 'public.get_feed_following(timestamptz, uuid, integer)', 'execute')
  and not has_function_privilege('anon', 'public.get_profile_posts(uuid, timestamptz, uuid, integer)', 'execute')
  and not has_function_privilege('anon', 'public.get_community_posts(uuid, timestamptz, uuid, integer)', 'execute'),
  'anon não executa os feeds');
select ok(has_function_privilege('authenticated', 'public.get_feed_main(timestamptz, uuid, integer)', 'execute')
  and has_function_privilege('authenticated', 'public.get_community_posts(uuid, timestamptz, uuid, integer)', 'execute'),
  'authenticated executa os feeds');

select * from finish();
rollback;
