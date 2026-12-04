-- comments_count mantido por trigger e linha completa do card (get_post_cards).
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(21);

-- Entra como um usuário, como o PostgREST faz com o JWT.
create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Ana (perfil privado), Bia (quem olha) e Carl (tag dev, dono da comunidade).
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'ee000000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ana@test.local', '{"name":"Ana","username":"ana_pc"}'),
  ('00000000-0000-0000-0000-000000000000', 'ee000000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@test.local', '{"name":"Bia","username":"bia_pc"}'),
  ('00000000-0000-0000-0000-000000000000', 'ee000000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'carl@test.local', '{"name":"Carl","username":"carl_pc"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set profile_visibility = 'private' where id = 'ee000000-0000-0000-0000-000000000001';
update public.profiles set tags = array['dev']::public.profile_tag[] where id = 'ee000000-0000-0000-0000-000000000003';
alter table public.profiles enable trigger profiles_privilege_guard;

-- Comunidade aprovada de Carl (o trigger o faz dono; ele usa o auth.uid()).
select pg_temp.login('ee000000-0000-0000-0000-000000000003');
insert into public.communities (id, name, slug, theme)
values ('ff000000-0000-0000-0000-00000000000a', 'Cards', 'cards-pc', 'estudos');
-- A aprovação é do admin; o trigger de guarda é desligado só para aprovar.
alter table public.communities disable trigger communities_guard_changes;
update public.communities set status = 'approved' where id = 'ff000000-0000-0000-0000-00000000000a';
alter table public.communities enable trigger communities_guard_changes;

-- P1: dois comentários e uma resposta. P2: curtido por Bia, com um repost.
-- P3: simples. P4: post público de Ana (perfil privado). P5: post na
-- comunidade, com duas fotos.
insert into public.posts (id, user_id, content, created_at) values
  ('11000000-0000-0000-0000-000000000001', 'ee000000-0000-0000-0000-000000000002', 'P1', '2026-01-01 10:00:00+00'),
  ('11000000-0000-0000-0000-000000000002', 'ee000000-0000-0000-0000-000000000003', 'P2', '2026-01-02 10:00:00+00'),
  ('11000000-0000-0000-0000-000000000003', 'ee000000-0000-0000-0000-000000000002', 'P3', '2026-01-03 10:00:00+00'),
  ('11000000-0000-0000-0000-000000000004', 'ee000000-0000-0000-0000-000000000001', 'P4', '2026-01-04 10:00:00+00');
insert into public.posts (id, user_id, content, community_id, created_at) values
  ('11000000-0000-0000-0000-000000000005', 'ee000000-0000-0000-0000-000000000003', 'P5', 'ff000000-0000-0000-0000-00000000000a', '2026-01-05 10:00:00+00');

insert into public.comments (id, post_id, user_id, content) values
  ('22000000-0000-0000-0000-000000000001', '11000000-0000-0000-0000-000000000001', 'ee000000-0000-0000-0000-000000000003', 'c1'),
  ('22000000-0000-0000-0000-000000000002', '11000000-0000-0000-0000-000000000001', 'ee000000-0000-0000-0000-000000000003', 'c2');
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('22000000-0000-0000-0000-000000000003', '11000000-0000-0000-0000-000000000001', 'ee000000-0000-0000-0000-000000000001', 'r1', '22000000-0000-0000-0000-000000000001');

insert into public.reactions (post_id, user_id, type) values
  ('11000000-0000-0000-0000-000000000002', 'ee000000-0000-0000-0000-000000000002', 'like'),
  ('11000000-0000-0000-0000-000000000002', 'ee000000-0000-0000-0000-000000000001', 'repost');

-- Fotos inseridas fora de ordem; P2 leva um GIF (sem storage_path).
insert into public.post_media (post_id, storage_path, media_type, external_id, width, height, created_at) values
  ('11000000-0000-0000-0000-000000000005', 'a/2.jpg', 'image', null, null, null, '2026-01-05 10:00:02+00'),
  ('11000000-0000-0000-0000-000000000005', 'a/1.jpg', 'image', null, null, null, '2026-01-05 10:00:01+00'),
  ('11000000-0000-0000-0000-000000000002', null, 'gif', 'abc12345', 200, 100, '2026-01-02 10:00:01+00');

select is((select comments_count from public.posts where id = '11000000-0000-0000-0000-000000000001'), 3,
  'conta comentários e respostas vivos');

-- Apagar o comentário vira marcador (deleted_at) e sai da conta.
update public.comments set deleted_at = now(), user_id = null, content = ''
  where id = '22000000-0000-0000-0000-000000000002';
select is((select comments_count from public.posts where id = '11000000-0000-0000-0000-000000000001'), 2,
  'marcador apagado não conta');

-- Restaurar o marcador conta de novo (o trigger cobre a volta de deleted_at).
update public.comments set deleted_at = null, user_id = 'ee000000-0000-0000-0000-000000000003', content = 'c2'
  where id = '22000000-0000-0000-0000-000000000002';
select is((select comments_count from public.posts where id = '11000000-0000-0000-0000-000000000001'), 3,
  'deleted_at voltando a null conta de novo');

-- Excluir um comentário que tem resposta vira marcador: só ele sai da conta.
delete from public.comments where id = '22000000-0000-0000-0000-000000000001';
select is((select comments_count from public.posts where id = '11000000-0000-0000-0000-000000000001'), 2,
  'excluir comentário com resposta vira marcador e desconta um');
-- Excluir a última resposta apaga também o marcador órfão, sem descontar de novo.
delete from public.comments where id = '22000000-0000-0000-0000-000000000003';
select is((select comments_count from public.posts where id = '11000000-0000-0000-0000-000000000001'), 1,
  'excluir a resposta e o marcador órfão não desconta duas vezes');

-- Excluir o post com comentários não dá erro.
select lives_ok($$delete from public.posts where id = '11000000-0000-0000-0000-000000000001'$$,
  'apagar post com comentários');

-- Cliente não escreve em comments_count.
select pg_temp.login('ee000000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok($$update public.posts set comments_count = 99 where id = '11000000-0000-0000-0000-000000000003'$$,
  '42501', null, 'cliente não altera comments_count');
reset role;

-- Visão da Bia, que não segue a Ana privada.
select pg_temp.login('ee000000-0000-0000-0000-000000000002');
set local role authenticated;

select results_eq(
  $$select id from public.get_post_cards(array['11000000-0000-0000-0000-000000000003', '11000000-0000-0000-0000-000000000004', '11000000-0000-0000-0000-000000000002']::uuid[])$$,
  $$values ('11000000-0000-0000-0000-000000000003'::uuid), ('11000000-0000-0000-0000-000000000002'::uuid)$$,
  'ordem de entrada; post de perfil privado some');
select is((select liked_by_me from public.get_post_cards(array['11000000-0000-0000-0000-000000000002']::uuid[])), true, 'liked_by_me');
select is((select liked_by_me from public.get_post_cards(array['11000000-0000-0000-0000-000000000003']::uuid[])), false, 'não curtido');
select is((select author->'tags' from public.get_post_cards(array['11000000-0000-0000-0000-000000000002']::uuid[])), '["dev"]'::jsonb, 'tags do autor');
select is((select author->>'username' from public.get_post_cards(array['11000000-0000-0000-0000-000000000002']::uuid[])), 'carl_pc', 'dados do autor');
select results_eq(
  $$select likes_count, reposts_count, comments_count from public.get_post_cards(array['11000000-0000-0000-0000-000000000002']::uuid[])$$,
  $$values (1, 1, 0)$$, 'contagens de curtidas, reposts e comentários');
select is((select author_badge from public.get_post_cards(array['11000000-0000-0000-0000-000000000005']::uuid[])), 'owner', 'etiqueta na comunidade');
select is((select community from public.get_post_cards(array['11000000-0000-0000-0000-000000000005']::uuid[])),
  '{"name":"Cards","slug":"cards-pc","is_official":false}'::jsonb, 'comunidade do card');
select is((select community from public.get_post_cards(array['11000000-0000-0000-0000-000000000003']::uuid[])), null, 'sem comunidade vira null');
select results_eq(
  $$select m->>'storage_path' from public.get_post_cards(array['11000000-0000-0000-0000-000000000005']::uuid[]) c, jsonb_array_elements(c.media) with ordinality as e(m, n) order by e.n$$,
  $$values ('a/1.jpg'), ('a/2.jpg')$$, 'mídia ordenada por created_at');
select is((select media->0->>'external_id' from public.get_post_cards(array['11000000-0000-0000-0000-000000000002']::uuid[])), 'abc12345', 'GIF vem com external_id');
select is((select media from public.get_post_cards(array['11000000-0000-0000-0000-000000000003']::uuid[])), '[]'::jsonb, 'sem mídia é array vazio');
select is((select sort_key from public.get_post_cards(array['11000000-0000-0000-0000-000000000003', '11000000-0000-0000-0000-000000000002']::uuid[], array['2030-01-01 00:00:00+00', '2031-01-01 00:00:00+00']::timestamptz[]) limit 1),
  '2030-01-01 00:00:00+00'::timestamptz, 'sort_key vem de p_sort_keys na posição do id');
select throws_ok($$select public.get_post_cards((select array_agg(gen_random_uuid()) from generate_series(1,51)))$$,
  'too_many_ids');
reset role;

select * from finish();
rollback;
