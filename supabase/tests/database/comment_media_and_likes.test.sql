-- Mídia e curtidas de comentário, leitura da árvore e exportação.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(43);

-- Entra como um usuário, como o PostgREST faz com o JWT.
create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Ana (perfil privado), Bia (seguidora aprovada) e Caio (não segue Ana).
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', '99999999-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ana@cml.local', '{"name":"Ana","username":"ana_cml","profile_visibility":"private"}'),
  ('00000000-0000-0000-0000-000000000000', '99999999-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@cml.local', '{"name":"Bia","username":"bia_cml"}'),
  ('00000000-0000-0000-0000-000000000000', '99999999-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'caio@cml.local', '{"name":"Caio","username":"caio_cml"}');

select pg_temp.login('99999999-0000-0000-0000-000000000002');
set local role authenticated;
insert into public.follows (follower_id, following_id)
values ('99999999-0000-0000-0000-000000000002', '99999999-0000-0000-0000-000000000001');
reset role;
select pg_temp.login('99999999-0000-0000-0000-000000000001');
set local role authenticated;
select public.accept_follow_request('99999999-0000-0000-0000-000000000002');
reset role;

insert into public.posts (id, user_id, content) values
  ('88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000001', 'post da Ana'),
  ('88888888-0000-0000-0000-000000000002', '99999999-0000-0000-0000-000000000002', 'post da Bia');

-- CA: fotos. CG e CG2: GIF. CL e CL2: curtidas. CD: marcador com mídia e curtida.
insert into public.comments (id, post_id, user_id, content) values
  ('77777777-0000-0000-0000-0000000000a1', '88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000001', 'com fotos'),
  ('77777777-0000-0000-0000-0000000000a2', '88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000001', 'com gif'),
  ('77777777-0000-0000-0000-0000000000a3', '88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000001', 'gif invalido'),
  ('77777777-0000-0000-0000-0000000000a4', '88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000001', 'curtida'),
  ('77777777-0000-0000-0000-0000000000a5', '88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000001', 'curtida sem aviso'),
  ('77777777-0000-0000-0000-0000000000d0', '88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000001', 'vai virar marcador'),
  ('77777777-0000-0000-0000-0000000000b1', '88888888-0000-0000-0000-000000000002', '99999999-0000-0000-0000-000000000002', 'da Bia');
-- Resposta de Ana ao comentário de Bia (para parent_id na exportação).
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('77777777-0000-0000-0000-0000000000b2', '88888888-0000-0000-0000-000000000002', '99999999-0000-0000-0000-000000000001', 'resposta da Ana', '77777777-0000-0000-0000-0000000000b1');
-- Bia responde a CD; depois Ana apaga CD (vira marcador). Mídia e curtida de
-- CD entram antes, para o marcador provar a limpeza.
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('77777777-0000-0000-0000-0000000000d1', '88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000002', 'resposta a CD', '77777777-0000-0000-0000-0000000000d0');
insert into public.comment_media (comment_id, media_type, storage_path)
values ('77777777-0000-0000-0000-0000000000d0', 'image', 'x/cd.jpg');
insert into public.comment_reactions (comment_id, user_id)
values ('77777777-0000-0000-0000-0000000000d0', '99999999-0000-0000-0000-000000000002');
select is(
  (select count(*) from public.notifications
   where type = 'comment_like' and entity_id = '77777777-0000-0000-0000-0000000000d0'),
  1::bigint,
  'preparo: a curtida em CD gerou o aviso comment_like'
);

-- 1 a 8: Ana anexa mídia ao próprio comentário.
select pg_temp.login('99999999-0000-0000-0000-000000000001');
set local role authenticated;
insert into public.comment_media (comment_id, media_type, storage_path, position_index) values
  ('77777777-0000-0000-0000-0000000000a1', 'image', '99999999-0000-0000-0000-000000000001/2.jpg', 2),
  ('77777777-0000-0000-0000-0000000000a1', 'image', '99999999-0000-0000-0000-000000000001/0.jpg', 0),
  ('77777777-0000-0000-0000-0000000000a1', 'image', '99999999-0000-0000-0000-000000000001/1.jpg', 1);
select lives_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path, position_index)
    values ('77777777-0000-0000-0000-0000000000a1', 'image', '99999999-0000-0000-0000-000000000001/3.jpg', 3)$$,
  'a 4ª foto no comentário é aceita'
);
select is(
  (select count(*) from public.comment_media where comment_id = '77777777-0000-0000-0000-0000000000a1'),
  4::bigint,
  'o comentário tem 4 fotos'
);
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path, position_index)
    values ('77777777-0000-0000-0000-0000000000a1', 'image', '99999999-0000-0000-0000-000000000001/4.jpg', 4)$$,
  null, 'image_limit',
  'a 5ª foto é recusada'
);
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, external_id, width, height)
    values ('77777777-0000-0000-0000-0000000000a1', 'gif', 'xT9IgG50Fb7Mi0prBC', 480, 270)$$,
  null, 'gif_with_images',
  'GIF junto de fotos é recusado'
);
select lives_ok(
  $$insert into public.comment_media (comment_id, media_type, external_id, width, height)
    values ('77777777-0000-0000-0000-0000000000a2', 'gif', 'xT9IgG50Fb7Mi0prBC', 480, 270)$$,
  'um GIF no comentário é aceito'
);
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, external_id, width, height)
    values ('77777777-0000-0000-0000-0000000000a2', 'gif', 'yT9IgG50Fb7Mi0prBC', 480, 270)$$,
  null, 'gif_limit',
  'o segundo GIF é recusado'
);
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path)
    values ('77777777-0000-0000-0000-0000000000a2', 'image', '99999999-0000-0000-0000-000000000001/g.jpg')$$,
  null, 'gif_with_images',
  'foto junto de GIF é recusada'
);
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, external_id, width, height)
    values ('77777777-0000-0000-0000-0000000000a3', 'gif', 'abc/../x', 480, 270)$$,
  '23514', null,
  'id de GIF inválido é recusado'
);
-- Foto só na pasta de quem envia: caminho da pasta de Bia, como Ana, é recusado.
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path)
    values ('77777777-0000-0000-0000-0000000000a3', 'image', '99999999-0000-0000-0000-000000000002/alheia.jpg')$$,
  '42501', null,
  'foto fora da pasta de quem envia é recusada'
);
reset role;

-- Marcador de CD (Ana apaga o comentário que tem resposta de Bia).
select pg_temp.login('99999999-0000-0000-0000-000000000001');
set local role authenticated;
delete from public.comments where id = '77777777-0000-0000-0000-0000000000d0';
reset role;
select is(
  (select count(*) from public.comment_media where comment_id = '77777777-0000-0000-0000-0000000000d0'),
  0::bigint,
  'o marcador perde a mídia'
);
select is(
  (select count(*) from public.comment_reactions where comment_id = '77777777-0000-0000-0000-0000000000d0'),
  0::bigint,
  'o marcador perde as curtidas'
);
select is(
  (select likes_count from public.comments where id = '77777777-0000-0000-0000-0000000000d0'),
  0,
  'o contador do marcador volta a 0'
);
select is(
  (select count(*) from public.notifications
   where type = 'comment_like' and entity_id = '77777777-0000-0000-0000-0000000000d0'),
  0::bigint,
  'o marcador perde os avisos de curtida'
);

-- Bia: mídia alheia e marcador.
select pg_temp.login('99999999-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path)
    values ('77777777-0000-0000-0000-0000000000a3', 'image', 'x/b.jpg')$$,
  '42501', null,
  'Bia não anexa mídia ao comentário de Ana'
);
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path)
    values ('77777777-0000-0000-0000-0000000000d0', 'image', 'x/b.jpg')$$,
  '42501', null,
  'ninguém anexa mídia a um marcador'
);
-- a1 já tem 4 fotos e a2 tem um GIF: Bia recebe 42501 (RLS), e não os erros
-- image_limit/gif_*, que revelariam o que o comentário de Ana tem.
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path)
    values ('77777777-0000-0000-0000-0000000000a1', 'image', '99999999-0000-0000-0000-000000000002/b.jpg')$$,
  '42501', null,
  'Bia não anexa foto ao comentário de Ana que já tem 4 fotos (42501, não image_limit)'
);
select throws_ok(
  $$insert into public.comment_media (comment_id, media_type, storage_path)
    values ('77777777-0000-0000-0000-0000000000a2', 'image', '99999999-0000-0000-0000-000000000002/b.jpg')$$,
  '42501', null,
  'Bia não anexa foto ao comentário de Ana que tem GIF (42501, não gif_with_images)'
);
select is(
  (select count(*) from public.comment_media where comment_id = '77777777-0000-0000-0000-0000000000a1'),
  4::bigint,
  'Bia (seguidora) vê as fotos do comentário'
);

-- Curtidas. Zera os avisos de preparo.
reset role;
delete from public.notifications;
select pg_temp.login('99999999-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok(
  $$insert into public.comment_reactions (comment_id, user_id)
    values ('77777777-0000-0000-0000-0000000000a4', '99999999-0000-0000-0000-000000000002')$$,
  'Bia curte o comentário de Ana'
);
select is(
  (select likes_count from public.comments where id = '77777777-0000-0000-0000-0000000000a4'),
  1,
  'likes_count = 1'
);
select throws_ok(
  $$insert into public.comment_reactions (comment_id, user_id)
    values ('77777777-0000-0000-0000-0000000000a4', '99999999-0000-0000-0000-000000000002')$$,
  '23505', null,
  'a segunda curtida é recusada'
);
delete from public.comment_reactions
where comment_id = '77777777-0000-0000-0000-0000000000a4' and user_id = '99999999-0000-0000-0000-000000000002';
select is(
  (select likes_count from public.comments where id = '77777777-0000-0000-0000-0000000000a4'),
  0,
  'descurtir volta likes_count a 0'
);
insert into public.comment_reactions (comment_id, user_id)
values ('77777777-0000-0000-0000-0000000000a4', '99999999-0000-0000-0000-000000000002');
reset role;
select is(
  (select count(*) from public.notifications
   where type = 'comment_like' and user_id = '99999999-0000-0000-0000-000000000001'
     and actor_id = '99999999-0000-0000-0000-000000000002'
     and entity_id = '77777777-0000-0000-0000-0000000000a4'
     and entity_type = 'comment' and post_id = '88888888-0000-0000-0000-000000000001'),
  1::bigint,
  'curtir, descurtir e curtir de novo deixa um aviso comment_like só'
);

select pg_temp.login('99999999-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(
  $$insert into public.comment_reactions (comment_id, user_id)
    values ('77777777-0000-0000-0000-0000000000d0', '99999999-0000-0000-0000-000000000002')$$,
  '42501', null,
  'curtir um marcador é recusado'
);
reset role;

-- Própria curtida não avisa; com likes = false, também não.
select pg_temp.login('99999999-0000-0000-0000-000000000001');
set local role authenticated;
insert into public.comment_reactions (comment_id, user_id)
values ('77777777-0000-0000-0000-0000000000a5', '99999999-0000-0000-0000-000000000001');
reset role;
select is(
  (select count(*) from public.notifications where entity_id = '77777777-0000-0000-0000-0000000000a5'),
  0::bigint,
  'a própria curtida não gera aviso'
);
insert into public.notification_preferences (user_id, likes)
values ('99999999-0000-0000-0000-000000000001', false);
select pg_temp.login('99999999-0000-0000-0000-000000000002');
set local role authenticated;
insert into public.comment_reactions (comment_id, user_id)
values ('77777777-0000-0000-0000-0000000000a5', '99999999-0000-0000-0000-000000000002');
reset role;
select is(
  (select count(*) from public.notifications where entity_id = '77777777-0000-0000-0000-0000000000a5'),
  0::bigint,
  'com likes = false não gera aviso'
);
delete from public.notification_preferences where user_id = '99999999-0000-0000-0000-000000000001';

-- Leitura da árvore, como Bia.
select pg_temp.login('99999999-0000-0000-0000-000000000002');
set local role authenticated;
select ok(
  (select deleted and content = '' and user_id is null and author_name is null
          and author_username is null and author_avatar_url is null
          and author_is_test is null and author_tags is null and media = '[]'::jsonb
   from public.get_post_comments('88888888-0000-0000-0000-000000000001')
   where id = '77777777-0000-0000-0000-0000000000d0'),
  'get_post_comments devolve o marcador com deleted, texto vazio e autor nulo'
);
select ok(
  (select author_name = 'Ana' and author_username = 'ana_cml' and author_tags = '{}'::public.profile_tag[]
          and author_is_test = false
   from public.get_post_comments('88888888-0000-0000-0000-000000000001')
   where id = '77777777-0000-0000-0000-0000000000a1'),
  'o autor vem com nome, username e as tags (e author_is_test até a parte 3)'
);
select ok(
  (select bool_and(liked_by_me) filter (where id = '77777777-0000-0000-0000-0000000000a4')
      and not bool_or(liked_by_me) filter (where id = '77777777-0000-0000-0000-0000000000a1')
   from public.get_post_comments('88888888-0000-0000-0000-000000000001')),
  'liked_by_me é verdadeiro só no comentário que Bia curtiu'
);
select is(
  (select jsonb_agg(m ->> 'storage_path')
   from public.get_post_comments('88888888-0000-0000-0000-000000000001') g,
        jsonb_array_elements(g.media) m
   where g.id = '77777777-0000-0000-0000-0000000000a1'),
  '["99999999-0000-0000-0000-000000000001/0.jpg","99999999-0000-0000-0000-000000000001/1.jpg","99999999-0000-0000-0000-000000000001/2.jpg","99999999-0000-0000-0000-000000000001/3.jpg"]'::jsonb,
  'a mídia vem em ordem de position_index'
);
select is(
  (select count(*) from public.get_post_comments('88888888-0000-0000-0000-000000000001')),
  7::bigint,
  'Bia lê os 7 comentários do post (marcador e resposta inclusive)'
);
reset role;

-- Caio não segue Ana: não vê nada.
select pg_temp.login('99999999-0000-0000-0000-000000000003');
set local role authenticated;
select is(
  (select count(*) from public.comment_media),
  0::bigint,
  'Caio não vê mídia de comentário de perfil privado'
);
select is(
  (select count(*) from public.get_post_comments('88888888-0000-0000-0000-000000000001')),
  0::bigint,
  'Caio recebe 0 linhas em get_post_comments do post privado'
);
reset role;

-- anon não executa.
set local role anon;
select throws_ok(
  $$select * from public.get_post_comments('88888888-0000-0000-0000-000000000001')$$,
  '42501', null,
  'anon não executa get_post_comments'
);
reset role;

-- Exportação de Ana: parent_id, mídia e curtidas que ela deu.
select pg_temp.login('99999999-0000-0000-0000-000000000001');
set local role authenticated;
select is(
  (select c ->> 'parent_id'
   from jsonb_array_elements(public.export_my_data() -> 'comments') c
   where c ->> 'id' = '77777777-0000-0000-0000-0000000000b2'),
  '77777777-0000-0000-0000-0000000000b1',
  'export_my_data traz o parent_id'
);
select is(
  (select jsonb_array_length(c -> 'media')
   from jsonb_array_elements(public.export_my_data() -> 'comments') c
   where c ->> 'id' = '77777777-0000-0000-0000-0000000000a1'),
  4,
  'export_my_data traz a mídia do comentário'
);
select is(
  (select jsonb_array_length(public.export_my_data() -> 'comment_reactions')),
  1,
  'export_my_data traz as curtidas que Ana deu em comentários'
);
reset role;

-- Busca: comentário só com mídia ("[midia]") não é achado por "midia"; texto de
-- verdade que contém a palavra é.
insert into public.comments (id, post_id, user_id, content) values
  ('77777777-0000-0000-0000-0000000000e1', '88888888-0000-0000-0000-000000000002', '99999999-0000-0000-0000-000000000001', '[midia]'),
  ('77777777-0000-0000-0000-0000000000e2', '88888888-0000-0000-0000-000000000002', '99999999-0000-0000-0000-000000000001', 'mídia legal');
select pg_temp.login('99999999-0000-0000-0000-000000000001');
set local role authenticated;
select is(
  (select count(*) from public.search_feed('midia') where id = '77777777-0000-0000-0000-0000000000e1'),
  0::bigint,
  'comentário só com mídia não aparece na busca por "midia"'
);
select is(
  (select count(*) from public.search_feed('midia') where kind = 'comment' and id = '77777777-0000-0000-0000-0000000000e2'),
  1::bigint,
  'comentário com o texto "mídia legal" aparece na busca por "midia"'
);
reset role;

-- Conta de Bia excluída: some o aviso da curtida que ela deu e o contador cai.
select is(
  (select c.likes_count || '/' || (select count(*) from public.notifications
     where type = 'comment_like' and entity_id = c.id)
   from public.comments c where c.id = '77777777-0000-0000-0000-0000000000a4'),
  '1/1',
  'preparo: a4 tem 1 curtida e 1 aviso de curtida da Bia'
);
delete from auth.users where id = '99999999-0000-0000-0000-000000000002';
select is(
  (select count(*) from public.notifications
   where type = 'comment_like' and entity_id = '77777777-0000-0000-0000-0000000000a4'),
  0::bigint,
  'excluir a conta de quem curtiu remove o aviso comment_like'
);
select is(
  (select likes_count from public.comments where id = '77777777-0000-0000-0000-0000000000a4'),
  0,
  'likes_count cai quando a conta de quem curtiu é excluída'
);

select * from finish();
rollback;
