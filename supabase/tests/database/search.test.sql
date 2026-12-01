-- Busca de posts (texto e hashtag), comunidades e perfis.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(87);

create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Joao (público), Bia (privada), Caio (público, de fora), Dani (segue a Bia), Adm.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'a1a1a1a1-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'joao@test.local', '{"name":"João Silva","username":"joao_s"}'),
  ('00000000-0000-0000-0000-000000000000', 'a1a1a1a1-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@test.local', '{"name":"Bia","username":"bia_s","profile_visibility":"private"}'),
  ('00000000-0000-0000-0000-000000000000', 'a1a1a1a1-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'caio@test.local', '{"name":"Caio","username":"caio_s"}'),
  ('00000000-0000-0000-0000-000000000000', 'a1a1a1a1-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'dani@test.local', '{"name":"Dani","username":"dani_s"}'),
  ('00000000-0000-0000-0000-000000000000', 'a1a1a1a1-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'adm@test.local', '{"name":"Adm","username":"adm_s"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true where id = 'a1a1a1a1-0000-0000-0000-000000000005';
alter table public.profiles enable trigger profiles_privilege_guard;

-- Dani segue a Bia e é aceita.
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000004');
set local role authenticated;
insert into public.follows (follower_id, following_id)
values ('a1a1a1a1-0000-0000-0000-000000000004', 'a1a1a1a1-0000-0000-0000-000000000002');
reset role;
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000002');
set local role authenticated;
select public.accept_follow_request('a1a1a1a1-0000-0000-0000-000000000004');
reset role;

-- Comunidades: uma aprovada e uma pendente com nome parecido.
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000005');
insert into public.communities (id, name, slug, theme)
values ('c1c1c1c1-0000-0000-0000-000000000001', 'Cyber Aprovada', 'cyber-aprovada', 'estudos');
update public.communities set status = 'approved' where id = 'c1c1c1c1-0000-0000-0000-000000000001';
insert into public.communities (id, name, slug, theme)
values ('c1c1c1c1-0000-0000-0000-000000000002', 'Cyber Pendente', 'cyber-pendente', 'estudos');
select set_config('request.jwt.claims', null, true);

-- Posts.
insert into public.posts (id, user_id, content, created_at)
values
  ('b1b1b1b1-0000-0000-0000-000000000001', 'a1a1a1a1-0000-0000-0000-000000000001', 'Uma Música boa #Música', now() - interval '1 hour'),
  ('b1b1b1b1-0000-0000-0000-000000000002', 'a1a1a1a1-0000-0000-0000-000000000001', 'Sem tag nenhuma', now() - interval '2 hours'),
  ('b1b1b1b1-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000002', 'Segredo de zebra #zebra', now() - interval '3 hours');
insert into public.comments (post_id, user_id, content)
values ('b1b1b1b1-0000-0000-0000-000000000002', 'a1a1a1a1-0000-0000-0000-000000000003', 'Comentário #musica');
-- Para a paginação: cinco posts com a mesma palavra.
insert into public.posts (id, user_id, content, created_at)
select ('b2b2b2b2-0000-0000-0000-00000000000' || n)::uuid, 'a1a1a1a1-0000-0000-0000-000000000001',
  'paginacao teste ' || n, now() - (n || ' minutes')::interval
from generate_series(1, 5) n;

select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000003');
set local role authenticated;

select ok(exists (select 1 from public.search_posts('musica') where id = 'b1b1b1b1-0000-0000-0000-000000000001'),
  'search_posts: "musica" acha "Música boa"');
select ok(exists (select 1 from public.search_posts('MÚSICA') where id = 'b1b1b1b1-0000-0000-0000-000000000001'),
  'search_posts: ignora maiúsculas e acento na consulta');
select is((select array_agg(id order by id) from public.search_posts('#musica')),
  array['b1b1b1b1-0000-0000-0000-000000000001', 'b1b1b1b1-0000-0000-0000-000000000002']::uuid[],
  'search_posts: "#musica" acha o post com #Música e o post com #musica só no comentário');
select is((select count(*) from public.search_posts('#Música')), 2::bigint,
  'search_posts: "#Música" normaliza igual');
select is((select count(*) from public.search_posts('#zebra')), 0::bigint,
  'search_posts: hashtag de perfil privado não aparece para quem não segue');
select is((select count(*) from public.search_posts('zebra')), 0::bigint,
  'search_posts: texto de perfil privado não aparece para quem não segue');

select is((select count(*) from public.search_posts('"')), 0::bigint, 'search_posts: aspas sem par não dá erro');
select is((select count(*) from public.search_posts('a & | !')), 0::bigint, 'search_posts: operadores não dão erro');
select is((select count(*) from public.search_posts(':*')), 0::bigint, 'search_posts: ":*" não dá erro');
select is((select count(*) from public.search_posts(' ')), 0::bigint, 'search_posts: consulta só com espaço devolve vazio');
select is((select count(*) from public.search_posts('a')), 0::bigint, 'search_posts: menos de 2 caracteres devolve vazio');
select is((select count(*) from public.search_posts('#')), 0::bigint, 'search_posts: "#" sozinho devolve vazio');

select is((select count(*) from public.search_posts('#Música galera')), 2::bigint,
  'search_posts: "#Música galera" usa só a primeira hashtag');
select is((select count(*) from public.search_posts('#música!')), 2::bigint,
  'search_posts: "#música!" acha a hashtag');
select is((select count(*) from public.search_posts('#a')), 0::bigint, 'search_posts: "#a" devolve vazio');
select is((select count(*) from public.search_posts('# musica')), 0::bigint, 'search_posts: "# musica" devolve vazio');
select lives_ok($$select * from public.search_posts(repeat('abc ', 20000))$$,
  'search_posts: consulta enorme não dá erro');
select lives_ok($$select * from public.search_profiles(repeat('abc ', 20000))$$,
  'search_profiles: consulta enorme não dá erro');
select lives_ok($$select * from public.search_communities(repeat('abc ', 20000))$$,
  'search_communities: consulta enorme não dá erro');
select lives_ok($$select * from public.search_posts(repeat('#abc ', 20000))$$,
  'search_posts: hashtags enormes não dão erro');

-- Paginação.
select is((select count(*) from public.search_posts('paginacao', p_limit => 3)), 3::bigint,
  'search_posts: p_limit respeitado');
select is(
  (select count(*) from public.search_posts('paginacao', p_before => (select min(created_at) from public.search_posts('paginacao', p_limit => 3)), p_limit => 3)),
  2::bigint, 'search_posts: p_before devolve a próxima página, sem repetir');

reset role;

-- Dani segue a Bia: vê o post privado.
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000004');
set local role authenticated;
select is((select count(*) from public.search_posts('#zebra')), 1::bigint,
  'search_posts: seguidor aprovado acha por hashtag');
select is((select count(*) from public.search_posts('zebra')), 1::bigint,
  'search_posts: seguidor aprovado acha por texto');

-- Comunidades e perfis.
select ok(
  exists (select 1 from public.search_communities('cyber') where slug = 'cyber-aprovada')
  and not exists (select 1 from public.search_communities('cyber') where slug = 'cyber-pendente'),
  'search_communities: acha a aprovada e esconde a pendente');
select is((select count(*) from public.search_communities('CYBER-aprov')), 1::bigint,
  'search_communities: acha por slug, ignorando maiúsculas');
select ok(exists (select 1 from public.search_profiles('joao') where username = 'joao_s'),
  'search_profiles: "joao" acha "João"');
select ok(exists (select 1 from public.search_profiles('joao_s')),
  'search_profiles: acha por username');
select is((select count(*) from public.search_profiles('"')), 0::bigint,
  'search_profiles: aspas não dão erro');
select is((select array_agg(c order by c) from (
    select unnest(proargnames[array_length(proargtypes::oid[], 1) + 1:]) c
    from pg_proc where oid = 'public.search_profiles(text, int, text)'::regprocedure) x),
  array['avatar_url', 'id', 'is_test_account', 'name', 'tags', 'username'],
  'search_profiles: só devolve colunas públicas');
reset role;

-- ===== Filtros e ordenação (Task 5) =====
-- Dados: Dani entra numa comunidade; Caio segue Joao (aceito) e pede para seguir a Bia (pendente).
-- Posts de filtro com a palavra "filtrox".
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000005');
insert into public.communities (id, name, slug, theme)
values ('c1c1c1c1-0000-0000-0000-000000000003', 'Filtro Comunidade', 'filtro-comunidade', 'estudos');
update public.communities set status = 'approved' where id = 'c1c1c1c1-0000-0000-0000-000000000003';
select set_config('request.jwt.claims', null, true);

-- Dani entra na comunidade; Caio segue o Joao (aceito) e pede a Bia (pendente).
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000004');
set local role authenticated;
insert into public.community_memberships (community_id, user_id)
values ('c1c1c1c1-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000004');
reset role;
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000003');
set local role authenticated;
insert into public.follows (follower_id, following_id)
values ('a1a1a1a1-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000001'),
       ('a1a1a1a1-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000002');
reset role;

-- Três posts com o mesmo created_at (mesma transação), um novo popular, um antigo, um novo sem curtida.
insert into public.posts (id, user_id, content, created_at, likes_count, community_id)
values
  ('b3b3b3b3-0000-0000-0000-000000000001', 'a1a1a1a1-0000-0000-0000-000000000001', 'filtrox empate um', now() - interval '10 days', 0, null),
  ('b3b3b3b3-0000-0000-0000-000000000002', 'a1a1a1a1-0000-0000-0000-000000000001', 'filtrox empate dois', now() - interval '10 days', 0, null),
  ('b3b3b3b3-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000001', 'filtrox empate tres', now() - interval '10 days', 0, null),
  ('b3b3b3b3-0000-0000-0000-000000000004', 'a1a1a1a1-0000-0000-0000-000000000003', 'filtrox popular', now() - interval '2 hours', 5, null),
  ('b3b3b3b3-0000-0000-0000-000000000005', 'a1a1a1a1-0000-0000-0000-000000000003', 'filtrox quieto', now() - interval '2 hours', 0, null),
  ('b3b3b3b3-0000-0000-0000-000000000006', 'a1a1a1a1-0000-0000-0000-000000000003', 'filtrox velho', now() - interval '60 days', 3, null),
  ('b3b3b3b3-0000-0000-0000-000000000007', 'a1a1a1a1-0000-0000-0000-000000000003', 'filtrox novo igual', now() - interval '1 hour', 3, null),
  ('b3b3b3b3-0000-0000-0000-000000000008', 'a1a1a1a1-0000-0000-0000-000000000002', 'filtrox da privada', now() - interval '1 hour', 0, null),
  ('b3b3b3b3-0000-0000-0000-000000000009', 'a1a1a1a1-0000-0000-0000-000000000005', 'filtrox da comunidade', now() - interval '1 hour', 0, 'c1c1c1c1-0000-0000-0000-000000000003');
insert into public.comments (post_id, user_id, content)
values ('b3b3b3b3-0000-0000-0000-000000000004', 'a1a1a1a1-0000-0000-0000-000000000001', 'c1'),
       ('b3b3b3b3-0000-0000-0000-000000000004', 'a1a1a1a1-0000-0000-0000-000000000001', 'c2');
insert into public.post_media (post_id, storage_path, media_type)
values ('b3b3b3b3-0000-0000-0000-000000000005', 'x/img.png', 'image'),
       ('b3b3b3b3-0000-0000-0000-000000000008', 'x/priv.png', 'image'),
       ('b3b3b3b3-0000-0000-0000-000000000001', 'x/vid.mp4', 'video');

-- Mais de 500 posts para o teste do corte do offset, e o peso dos comentários.
insert into public.posts (user_id, content, created_at)
select 'a1a1a1a1-0000-0000-0000-000000000001', 'clampx ' || n, now() - (n || ' seconds')::interval
from generate_series(1, 502) n;
insert into public.posts (id, user_id, content, created_at, likes_count)
values ('b4b4b4b4-0000-0000-0000-000000000001', 'a1a1a1a1-0000-0000-0000-000000000001', 'pesox curtidas', now() - interval '1 hour', 4),
       ('b4b4b4b4-0000-0000-0000-000000000002', 'a1a1a1a1-0000-0000-0000-000000000001', 'pesox comentarios', now() - interval '1 hour', 0);
insert into public.comments (post_id, user_id, content)
select 'b4b4b4b4-0000-0000-0000-000000000002', 'a1a1a1a1-0000-0000-0000-000000000003', 'c' || n from generate_series(1, 3) n;

-- Caio: recent, cursor (created_at, id) não pula empates.
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000003');
set local role authenticated;

select is(
  (select array_agg(id order by created_at desc, id desc) from public.search_posts('filtrox', p_people => 'following', p_limit => 50)
    where created_at < now() - interval '9 days' and created_at > now() - interval '11 days'),
  array['b3b3b3b3-0000-0000-0000-000000000003','b3b3b3b3-0000-0000-0000-000000000002','b3b3b3b3-0000-0000-0000-000000000001']::uuid[],
  'recent: empates de horário saem em ordem (created_at, id)');
select is(
  (select array_agg(id) from (
    select id from public.search_posts('filtrox', p_before => (select created_at from public.posts where id = 'b3b3b3b3-0000-0000-0000-000000000003'),
      p_before_id => 'b3b3b3b3-0000-0000-0000-000000000003', p_limit => 1)) x),
  array['b3b3b3b3-0000-0000-0000-000000000002']::uuid[],
  'recent: cursor com id devolve o próximo empate, sem pular');
select is(
  (select array_agg(id) from (
    select id from public.search_posts('filtrox', p_before => (select created_at from public.posts where id = 'b3b3b3b3-0000-0000-0000-000000000002'),
      p_before_id => 'b3b3b3b3-0000-0000-0000-000000000002', p_limit => 1)) x),
  array['b3b3b3b3-0000-0000-0000-000000000001']::uuid[],
  'recent: cursor seguinte chega ao último empate');

-- top.
select is((select id from public.search_posts('filtrox', p_sort => 'top', p_limit => 1)),
  'b3b3b3b3-0000-0000-0000-000000000004'::uuid,
  'top: mais curtidas e comentários vem primeiro no mesmo dia');
select ok(
  (select array_position(array_agg(id order by ord), 'b3b3b3b3-0000-0000-0000-000000000007'::uuid)
          < array_position(array_agg(id order by ord), 'b3b3b3b3-0000-0000-0000-000000000006'::uuid)
     from (select id, row_number() over () ord from public.search_posts('filtrox', p_sort => 'top', p_limit => 50)) t),
  'top: post antigo com as mesmas curtidas perde para o novo');
select is((select count(*) from public.search_posts('clampx', p_sort => 'top', p_offset => 500, p_limit => 50)), 2::bigint,
  'top: p_offset 500 devolve os 2 últimos de 502');
select is((select array_agg(id order by id) from public.search_posts('clampx', p_sort => 'top', p_offset => 1000, p_limit => 50)),
  (select array_agg(id order by id) from public.search_posts('clampx', p_sort => 'top', p_offset => 500, p_limit => 50)),
  'top: p_offset 1000 é cortado em 500');
select is((select count(*) from public.search_posts('filtrox', p_sort => 'top', p_offset => -5, p_limit => 50)),
  (select count(*) from public.search_posts('filtrox', p_sort => 'top', p_limit => 50)),
  'top: p_offset negativo vale 0');
select is(
  (select id from public.search_posts('filtrox', p_sort => 'top', p_now => now(), p_offset => 1, p_limit => 1)),
  (select id from (select id, row_number() over () rn from public.search_posts('filtrox', p_sort => 'top', p_now => now(), p_limit => 2)) x where rn = 2),
  'top: offset 1 devolve a segunda linha do offset 0, sem repetir (p_now fixo)');
select is(
  (select array_agg(id) from public.search_posts('pesox', p_sort => 'top', p_limit => 2)),
  array['b4b4b4b4-0000-0000-0000-000000000002','b4b4b4b4-0000-0000-0000-000000000001']::uuid[],
  'top: 3 comentários (peso 2) superam 4 curtidas');

-- following: Caio segue Joao (aceito) e Bia (pendente).
select is((select count(*) from public.search_posts('filtrox', p_people => 'following', p_limit => 50)), 3::bigint,
  'following: só posts de quem segue com aceite (pendente não conta)');
select is((select count(*) from public.search_posts('filtrox', p_people => 'following', p_limit => 50)
    where user_id = 'a1a1a1a1-0000-0000-0000-000000000002'), 0::bigint,
  'following: pedido pendente não revela post de perfil privado');

-- privacidade em todas as combinações (os posts privados têm imagem e hashtag,
-- então só a RLS pode escondê-los de Caio).
select is((select count(*) from public.search_posts('filtrox', p_sort => 'top', p_people => 'following', p_media_only => true, p_limit => 50)
    where user_id = 'a1a1a1a1-0000-0000-0000-000000000002'), 0::bigint,
  'privacidade: perfil privado invisível com top + following + mídia');
select is((select count(*) from public.search_posts('filtrox', p_limit => 50) where id = 'b3b3b3b3-0000-0000-0000-000000000008'), 0::bigint,
  'privacidade: post privado invisível sem filtros');
select is((select count(*) from public.search_posts('#zebra', p_sort => 'top', p_people => 'following')), 0::bigint,
  'privacidade: hashtag privada invisível com top + following');
select is((select count(*) from public.search_posts('#zebra', p_sort => 'top')), 0::bigint,
  'privacidade: hashtag privada invisível com top');
-- mídia: só imagem (vídeo não conta).
select is((select array_agg(id) from public.search_posts('filtrox', p_media_only => true, p_limit => 50)),
  array['b3b3b3b3-0000-0000-0000-000000000005']::uuid[],
  'mídia: só posts com imagem');

-- inválidos.
select throws_ok($$select * from public.search_posts('filtrox', p_sort => 'x')$$, '22023', 'invalid_filter',
  'filtro inválido em p_sort');
select throws_ok($$select * from public.search_posts('filtrox', p_people => 'x')$$, '22023', 'invalid_filter',
  'filtro inválido em p_people');
select throws_ok($$select * from public.search_posts('filtrox', p_where => 'x')$$, '22023', 'invalid_filter',
  'filtro inválido em p_where');
reset role;

-- Pedido pendente de verdade: follow em perfil público vira accepted por trigger,
-- então forçamos pending como postgres e restauramos depois.
update public.follows set status = 'pending'
where follower_id = 'a1a1a1a1-0000-0000-0000-000000000003' and following_id = 'a1a1a1a1-0000-0000-0000-000000000001';
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000003');
set local role authenticated;
select is((select count(*) from public.search_posts('filtrox', p_people => 'following', p_limit => 50)
    where user_id = 'a1a1a1a1-0000-0000-0000-000000000001'), 0::bigint,
  'following: seguida pendente não traz os posts');
select is((select count(*) from public.search_profiles('joao', p_people => 'following')), 0::bigint,
  'search_profiles: following não conta pendente de perfil público');
reset role;
update public.follows set status = 'accepted'
where follower_id = 'a1a1a1a1-0000-0000-0000-000000000003' and following_id = 'a1a1a1a1-0000-0000-0000-000000000001';

-- Controles positivos: Dani (seguidora aceita da Bia) vê os posts privados com as mesmas combinações.
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000004');
set local role authenticated;
select is((select count(*) from public.search_posts('#zebra', p_sort => 'top', p_people => 'following')), 1::bigint,
  'controle: seguidora vê #zebra com top + following');
select is((select array_agg(id) from public.search_posts('filtrox', p_sort => 'top', p_people => 'following', p_media_only => true, p_limit => 50)),
  array['b3b3b3b3-0000-0000-0000-000000000008']::uuid[],
  'controle: seguidora vê o post privado com top + following + mídia');
reset role;

-- Dani: my_communities, perfis e comunidades filtrados.
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000004');
set local role authenticated;
select is((select array_agg(id) from public.search_posts('filtrox', p_where => 'my_communities', p_limit => 50)),
  array['b3b3b3b3-0000-0000-0000-000000000009']::uuid[],
  'my_communities: só posts das comunidades de que é membro');
select is((select count(*) from public.search_communities('filtro', p_where => 'my_communities')), 1::bigint,
  'search_communities: my_communities acha a comunidade de que é membro');
select is((select count(*) from public.search_communities('cyber', p_where => 'my_communities')), 0::bigint,
  'search_communities: my_communities esconde as outras');
select is((select count(*) from public.search_profiles('bia', p_people => 'following')), 1::bigint,
  'search_profiles: following acha quem segue (aceito)');
select is((select count(*) from public.search_profiles('joao', p_people => 'following')), 0::bigint,
  'search_profiles: following esconde quem não segue');
reset role;
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000003');
set local role authenticated;
select is((select count(*) from public.search_profiles('bia', p_people => 'following')), 0::bigint,
  'search_profiles: following não conta pedido pendente');
reset role;


-- ===== Comentários como resultado (Task 7) =====
-- Posts e comentários de teste (inseridos como postgres, sem RLS).
insert into public.posts (id, user_id, content, created_at)
values
  ('b5b5b5b5-0000-0000-0000-000000000001', 'a1a1a1a1-0000-0000-0000-000000000001', 'post sem a tag', now() - interval '5 hours'),
  ('b5b5b5b5-0000-0000-0000-000000000002', 'a1a1a1a1-0000-0000-0000-000000000001', 'post com #tagdupla', now() - interval '5 hours'),
  ('b5b5b5b5-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000001', 'nada aqui', now() - interval '5 hours'),
  ('b5b5b5b5-0000-0000-0000-000000000004', 'a1a1a1a1-0000-0000-0000-000000000002', 'privado qualquer', now() - interval '5 hours');
insert into public.post_media (post_id, storage_path, media_type)
values ('b5b5b5b5-0000-0000-0000-000000000002', 'x/dupla.png', 'image');
-- Post só com GIF (sem foto): também conta como mídia no filtro "Mídia".
insert into public.posts (id, user_id, content, created_at)
values ('b5b5b5b5-0000-0000-0000-000000000010', 'a1a1a1a1-0000-0000-0000-000000000001', '#giftag', now() - interval '5 hours');
insert into public.post_media (post_id, media_type, external_id, width, height)
values ('b5b5b5b5-0000-0000-0000-000000000010', 'gif', 'gifAbc12345', 480, 270);
insert into public.posts (id, user_id, content, created_at)
values
  ('b5b5b5b5-0000-0000-0000-000000000011', 'a1a1a1a1-0000-0000-0000-000000000001', '[midia]', now() - interval '5 hours'),
  ('b5b5b5b5-0000-0000-0000-000000000012', 'a1a1a1a1-0000-0000-0000-000000000001', 'texto sobre mídia social', now() - interval '5 hours');
insert into public.comments (id, post_id, user_id, content, created_at)
values
  ('c5c5c5c5-0000-0000-0000-000000000001', 'b5b5b5b5-0000-0000-0000-000000000001', 'a1a1a1a1-0000-0000-0000-000000000003', 'ola #tagcom', now() - interval '4 hours'),
  ('c5c5c5c5-0000-0000-0000-000000000002', 'b5b5b5b5-0000-0000-0000-000000000002', 'a1a1a1a1-0000-0000-0000-000000000004', 'resposta #tagdupla', now() - interval '4 hours'),
  ('c5c5c5c5-0000-0000-0000-000000000003', 'b5b5b5b5-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000001', 'palavra raraxyz', now() - interval '4 hours'),
  ('c5c5c5c5-0000-0000-0000-000000000004', 'b5b5b5b5-0000-0000-0000-000000000004', 'a1a1a1a1-0000-0000-0000-000000000002', 'segredo #tagpriv textopriv', now() - interval '4 hours');
-- Comunidade: um comentário num post da comunidade da Dani e outro num post de fora, com o mesmo texto.
insert into public.posts (id, user_id, content, community_id, created_at)
values ('b5b5b5b5-0000-0000-0000-000000000005', 'a1a1a1a1-0000-0000-0000-000000000005', 'post da comunidade', 'c1c1c1c1-0000-0000-0000-000000000003', now() - interval '5 hours');
insert into public.comments (id, post_id, user_id, content, created_at)
values
  ('c5c5c5c5-0000-0000-0000-000000000005', 'b5b5b5b5-0000-0000-0000-000000000005', 'a1a1a1a1-0000-0000-0000-000000000005', 'comuncomm dentro', now() - interval '4 hours'),
  ('c5c5c5c5-0000-0000-0000-000000000006', 'b5b5b5b5-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000005', 'comuncomm fora', now() - interval '4 hours');
-- Paginação mista: 3 posts e 3 comentários com o mesmo created_at, mais 2 posts mais antigos.
insert into public.posts (id, user_id, content, created_at)
select ('b6b6b6b6-0000-0000-0000-00000000000' || n)::uuid, 'a1a1a1a1-0000-0000-0000-000000000001', 'mixpag post ' || n,
  case when n <= 3 then now() - interval '1 day' else now() - interval '2 days' end
from generate_series(1, 5) n;
insert into public.comments (id, post_id, user_id, content, created_at)
select ('c6c6c6c6-0000-0000-0000-00000000000' || n)::uuid, 'b5b5b5b5-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000001',
  'mixpag comentario ' || n, now() - interval '1 day'
from generate_series(1, 3) n;
-- Top: um post com curtidas e um comentário, os dois com a mesma hora.
insert into public.posts (id, user_id, content, created_at, likes_count)
values ('b7b7b7b7-0000-0000-0000-000000000001', 'a1a1a1a1-0000-0000-0000-000000000001', 'topword post', now() - interval '3 hours', 3);
insert into public.comments (id, post_id, user_id, content, created_at)
values ('c7c7c7c7-0000-0000-0000-000000000001', 'b5b5b5b5-0000-0000-0000-000000000003', 'a1a1a1a1-0000-0000-0000-000000000001', 'topword comentario', now() - interval '3 hours');

-- Percorre a busca 'recent' de 2 em 2 usando o cursor (created_at, id) da última linha.
create function pg_temp.mixpag_paginado() returns uuid[] language plpgsql as $f$
declare v_all uuid[] := '{}'; v_ts timestamptz; v_id uuid; r record; n int;
begin
  loop
    n := 0;
    for r in select * from public.search_feed('mixpag', p_before => v_ts, p_before_id => v_id, p_limit => 2) loop
      v_all := v_all || r.id; v_ts := r.created_at; v_id := r.id; n := n + 1;
    end loop;
    exit when n = 0;
  end loop;
  return v_all;
end $f$;

select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000003');
set local role authenticated;
select is((select array_agg(kind || ':' || post_id) from public.search_feed('#tagcom')),
  array['comment:b5b5b5b5-0000-0000-0000-000000000001'],
  'search_feed: #tag só no comentário traz 1 comment com o post_id certo');
select is((select count(*) from public.search_feed('#tagcom') where kind = 'post'), 0::bigint,
  'search_feed: #tag só no comentário não traz o post dele');
select is((select array_agg(kind order by kind) from public.search_feed('#tagdupla')), array['comment', 'post'],
  'search_feed: #tag no post e no comentário traz 2 itens');
select is((select array_agg(kind || ':' || post_id) from public.search_feed('raraxyz')),
  array['comment:b5b5b5b5-0000-0000-0000-000000000003'],
  'search_feed: texto só no comentário traz o comment');
select is((select count(*) from public.search_feed('#tagpriv')), 0::bigint,
  'privacidade: comentário em post privado fora da hashtag para quem não segue');
select is((select count(*) from public.search_feed('textopriv')), 0::bigint,
  'privacidade: comentário em post privado fora do texto para quem não segue');
select is((select array_agg(kind order by kind) from public.search_feed('#tagdupla', p_media_only => true)), array['post'],
  'p_media_only não traz comentários (só o post com imagem)');
select is((select array_agg(post_id) from public.search_feed('#giftag', p_media_only => true)),
  array['b5b5b5b5-0000-0000-0000-000000000010']::uuid[],
  'p_media_only: post só com GIF conta como mídia');
select is((select array_agg(post_id) from public.search_feed('midia')),
  array['b5b5b5b5-0000-0000-0000-000000000012']::uuid[],
  'texto "midia": post só de mídia ("[midia]") não aparece, post com a palavra aparece');
select is((select count(*) from public.search_feed('raraxyz', p_media_only => true)), 0::bigint,
  'p_media_only: comentário de texto não aparece');
select is((select array_agg(kind order by kind) from public.search_feed('#tagdupla', p_people => 'following')), array['post'],
  'following: comentário de quem não é seguido não entra');
select is((select array_agg(id) from public.search_feed('raraxyz', p_people => 'following')),
  array['c5c5c5c5-0000-0000-0000-000000000003']::uuid[],
  'following: comentário do autor seguido (aceito) entra');
select is((select array_agg(id order by created_at desc, id desc) from public.search_feed('mixpag', p_limit => 50)),
  pg_temp.mixpag_paginado(),
  'recent: paginação mista com created_at empatado não pula nem repete');
select is((select count(*) from public.search_feed('mixpag', p_limit => 50)), 8::bigint,
  'recent: a paginação mista cobre os 8 itens');
select is((select array_agg(kind) from public.search_feed('topword', p_sort => 'top', p_now => now())), array['post', 'comment'],
  'top: post com curtidas antes de um comentário da mesma hora');
select lives_ok($$select * from public.search_feed(repeat('abc ', 20000))$$, 'search_feed: consulta enorme não dá erro');
select lives_ok($$select * from public.search_feed('a & | !')$$, 'search_feed: operadores não dão erro');
select is((select count(*) from public.search_feed('"')), 0::bigint, 'search_feed: aspas sem par não dá erro');
select is((select count(*) from public.search_feed(':*')), 0::bigint, 'search_feed: ":*" não dá erro');
select is((select count(*) from public.search_feed('#')), 0::bigint, 'search_feed: "#" sozinho devolve vazio');
select is((select count(*) from public.search_feed('#a')), 0::bigint, 'search_feed: "#a" devolve vazio');
select throws_ok($$select * from public.search_feed('x', p_sort => 'y')$$, '22023', 'invalid_filter',
  'search_feed: filtro inválido');
reset role;

-- Pedido pendente de verdade (força pending como postgres e restaura).
update public.follows set status = 'pending'
where follower_id = 'a1a1a1a1-0000-0000-0000-000000000003' and following_id = 'a1a1a1a1-0000-0000-0000-000000000001';
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000003');
set local role authenticated;
select is((select count(*) from public.search_feed('raraxyz', p_people => 'following')), 0::bigint,
  'following: pedido pendente não traz o comentário');
reset role;
update public.follows set status = 'accepted'
where follower_id = 'a1a1a1a1-0000-0000-0000-000000000003' and following_id = 'a1a1a1a1-0000-0000-0000-000000000001';

-- Dani: seguidora aceita da Bia (controle positivo) e membro da comunidade.
select pg_temp.login('a1a1a1a1-0000-0000-0000-000000000004');
set local role authenticated;
select is((select array_agg(id) from public.search_feed('#tagpriv')), array['c5c5c5c5-0000-0000-0000-000000000004']::uuid[],
  'controle: seguidora aceita acha o comentário privado por hashtag');
select is((select array_agg(id) from public.search_feed('textopriv')), array['c5c5c5c5-0000-0000-0000-000000000004']::uuid[],
  'controle: seguidora aceita acha o comentário privado por texto');
select is((select array_agg(id) from public.search_feed('comuncomm', p_where => 'my_communities')),
  array['c5c5c5c5-0000-0000-0000-000000000005']::uuid[],
  'my_communities: traz o comentário no post da comunidade e exclui o de fora');
reset role;

-- anon não executa.
select ok(
  not has_function_privilege('anon', 'public.search_posts(text, text, text, text, boolean, timestamptz, uuid, int, timestamptz, int)', 'execute')
  and not has_function_privilege('anon', 'public.search_communities(text, int, text)', 'execute')
  and not has_function_privilege('anon', 'public.search_profiles(text, int, text)', 'execute')
  and not has_function_privilege('anon', 'public.search_feed(text, text, text, text, boolean, timestamptz, uuid, int, timestamptz, int)', 'execute'),
  'anon não executa nenhuma das funções de busca');

select * from finish();
rollback;
