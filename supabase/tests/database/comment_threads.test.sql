-- Comentários encadeados: resposta, marcador de apagado, contadores, exclusão
-- de conta, exclusão de post e avisos de resposta.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

-- Entra como um usuário, como o PostgREST faz com o JWT.
create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Ana, Bia e Caio.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'dddddddd-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ana@test.local', '{"name":"Ana","username":"ana_ct"}'),
  ('00000000-0000-0000-0000-000000000000', 'dddddddd-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@test.local', '{"name":"Bia","username":"bia_ct"}'),
  ('00000000-0000-0000-0000-000000000000', 'dddddddd-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'caio@test.local', '{"name":"Caio","username":"caio_ct"}');

-- P1 e P2: posts públicos de Caio. P3: post de Ana (para o aviso único).
-- P4: post de Bia, apagado com a árvore inteira (foco 2).
insert into public.posts (id, user_id, content) values
  ('eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000003', 'P1'),
  ('eeeeeeee-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-000000000003', 'P2'),
  ('eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000001', 'P3'),
  ('eeeeeeee-0000-0000-0000-000000000004', 'dddddddd-0000-0000-0000-000000000002', 'P4');

-- Comentário de Ana em P1 (raiz da maior parte dos testes).
insert into public.comments (id, post_id, user_id, content) values
  ('cccccccc-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000001', 'raiz da Ana #tema');

-- 1 a 4: Bia responde pela API.
select pg_temp.login('dddddddd-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok(
  $$insert into public.comments (post_id, user_id, content, parent_id)
    values ('eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000002', 'resposta da Bia', 'cccccccc-0000-0000-0000-000000000001')$$,
  'Bia responde a um comentário de Ana em P1'
);
reset role;
select is(
  (select parent_id from public.comments where content = 'resposta da Bia'),
  'cccccccc-0000-0000-0000-000000000001'::uuid,
  'a resposta guarda parent_id'
);
select is(
  (select replies_count from public.comments where id = 'cccccccc-0000-0000-0000-000000000001'),
  1,
  'replies_count do pai = 1'
);

set local role authenticated;
select throws_ok(
  $$insert into public.comments (post_id, user_id, content, parent_id)
    values ('eeeeeeee-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-000000000002', 'fora do post', 'cccccccc-0000-0000-0000-000000000001')$$,
  '22023', 'parent_other_post',
  'resposta em P2 com pai de P1 é recusada'
);
reset role;

-- 5 a 8: Ana apaga o comentário que tem resposta -> marcador.
select pg_temp.login('dddddddd-0000-0000-0000-000000000001');
set local role authenticated;
delete from public.comments where id = 'cccccccc-0000-0000-0000-000000000001';
reset role;
select ok(
  (select content = '' and user_id is null and deleted_at is not null
   from public.comments where id = 'cccccccc-0000-0000-0000-000000000001'),
  'comentário com resposta apagado vira marcador (sem texto, sem autor, com deleted_at)'
);
select is(
  (select count(*) from public.post_hashtags where comment_id = 'cccccccc-0000-0000-0000-000000000001'),
  0::bigint,
  'as hashtags do marcador somem'
);
select is(
  (select count(*) from public.comments where content = 'resposta da Bia'),
  1::bigint,
  'a resposta de Bia continua'
);

select pg_temp.login('dddddddd-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(
  $$insert into public.comments (post_id, user_id, content, parent_id)
    values ('eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000002', 'ao marcador', 'cccccccc-0000-0000-0000-000000000001')$$,
  '22023', 'parent_deleted',
  'resposta a um marcador é recusada'
);

-- 9 e 10: Bia apaga a única resposta; o marcador sai junto.
delete from public.comments where content = 'resposta da Bia';
reset role;
select is(
  (select count(*) from public.comments where post_id = 'eeeeeeee-0000-0000-0000-000000000001'),
  0::bigint,
  'apagar a única resposta do marcador remove o marcador também'
);

-- 11: comentário sem respostas apagado sai de verdade.
insert into public.comments (id, post_id, user_id, content) values
  ('cccccccc-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000001', 'solitário');
select pg_temp.login('dddddddd-0000-0000-0000-000000000001');
set local role authenticated;
delete from public.comments where id = 'cccccccc-0000-0000-0000-000000000002';
reset role;
select is(
  (select count(*) from public.comments where id = 'cccccccc-0000-0000-0000-000000000002'),
  0::bigint,
  'comentário sem respostas apagado sai de verdade'
);

-- 12 e 13: replies_count desce ao apagar uma resposta (o pai segue vivo).
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000001', 'pai vivo', null);
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-000000000004', 'eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000002', 'filha 1', 'cccccccc-0000-0000-0000-000000000003'),
  ('cccccccc-0000-0000-0000-000000000005', 'eeeeeeee-0000-0000-0000-000000000001', 'dddddddd-0000-0000-0000-000000000002', 'filha 2', 'cccccccc-0000-0000-0000-000000000003');
select is(
  (select replies_count from public.comments where id = 'cccccccc-0000-0000-0000-000000000003'),
  2,
  'replies_count = 2 com duas filhas'
);
delete from public.comments where id = 'cccccccc-0000-0000-0000-000000000004';
select is(
  (select replies_count from public.comments where id = 'cccccccc-0000-0000-0000-000000000003'),
  1,
  'apagar uma filha desce replies_count'
);
delete from public.comments where id = 'cccccccc-0000-0000-0000-000000000005';
delete from public.comments where id = 'cccccccc-0000-0000-0000-000000000003';

-- Foco 1: conta excluída com a pessoa respondendo a si mesma num ramo.
-- Caio: A (com A1 dele e A2 de Bia) e B (só com B1 dele). Em P2.
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000a0', 'eeeeeeee-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-000000000003', 'A do Caio', null),
  ('cccccccc-0000-0000-0000-0000000000b0', 'eeeeeeee-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-000000000003', 'B do Caio', null);
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000a1', 'eeeeeeee-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-000000000003', 'A1 do Caio', 'cccccccc-0000-0000-0000-0000000000a0'),
  ('cccccccc-0000-0000-0000-0000000000a2', 'eeeeeeee-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-000000000002', 'A2 da Bia', 'cccccccc-0000-0000-0000-0000000000a0'),
  ('cccccccc-0000-0000-0000-0000000000b1', 'eeeeeeee-0000-0000-0000-000000000002', 'dddddddd-0000-0000-0000-000000000003', 'B1 do Caio', 'cccccccc-0000-0000-0000-0000000000b0');
-- A conta de Caio sai (os posts P1 e P2 dele saem junto; por isso o teste usa
-- um post de Ana para os comentários que sobrevivem).
update public.comments set post_id = 'eeeeeeee-0000-0000-0000-000000000003'
where id in (
  'cccccccc-0000-0000-0000-0000000000a0', 'cccccccc-0000-0000-0000-0000000000b0',
  'cccccccc-0000-0000-0000-0000000000a1', 'cccccccc-0000-0000-0000-0000000000a2',
  'cccccccc-0000-0000-0000-0000000000b1');
delete from auth.users where id = 'dddddddd-0000-0000-0000-000000000003';
select ok(
  (select content = '' and user_id is null and deleted_at is not null
   from public.comments where id = 'cccccccc-0000-0000-0000-0000000000a0'),
  'foco 1: conta apagada deixa A (com resposta de outra pessoa) como marcador'
);
select is(
  (select count(*) from public.comments where id = 'cccccccc-0000-0000-0000-0000000000a1'),
  0::bigint,
  'foco 1: a resposta A1 da própria pessoa é apagada'
);
select is(
  (select content from public.comments where id = 'cccccccc-0000-0000-0000-0000000000a2'),
  'A2 da Bia',
  'foco 1: a resposta A2 de outra pessoa fica'
);
select is(
  (select replies_count from public.comments where id = 'cccccccc-0000-0000-0000-0000000000a0'),
  1,
  'foco 1: o marcador A fica com replies_count = 1'
);
select is(
  (select count(*) from public.comments where id in (
    'cccccccc-0000-0000-0000-0000000000b0', 'cccccccc-0000-0000-0000-0000000000b1')),
  0::bigint,
  'foco 1: B e B1 (só da própria pessoa) somem, sem marcador sobrando'
);

-- Foco 2: apagar o post com árvore e marcadores.
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000c0', 'eeeeeeee-0000-0000-0000-000000000004', 'dddddddd-0000-0000-0000-000000000001', 'raiz', null);
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000c1', 'eeeeeeee-0000-0000-0000-000000000004', 'dddddddd-0000-0000-0000-000000000002', 'filha', 'cccccccc-0000-0000-0000-0000000000c0');
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000c2', 'eeeeeeee-0000-0000-0000-000000000004', 'dddddddd-0000-0000-0000-000000000001', 'neta', 'cccccccc-0000-0000-0000-0000000000c1');
-- raiz e filha viram marcadores (cada uma ainda tem resposta).
delete from public.comments where id in ('cccccccc-0000-0000-0000-0000000000c0', 'cccccccc-0000-0000-0000-0000000000c1');
select is(
  (select count(*) from public.comments where post_id = 'eeeeeeee-0000-0000-0000-000000000004' and deleted_at is not null),
  2::bigint,
  'foco 2: preparo, dois marcadores na árvore do post'
);
select lives_ok(
  $$delete from public.posts where id = 'eeeeeeee-0000-0000-0000-000000000004'$$,
  'foco 2: apagar o post com árvore e marcadores não dá erro'
);
select is(
  (select count(*) from public.comments where post_id = 'eeeeeeee-0000-0000-0000-000000000004'),
  0::bigint,
  'foco 2: nenhum comentário do post sobra'
);

-- Conta excluída que é dona de um post com respostas de outras pessoas e tem
-- uma cadeia de respostas a si mesma em post alheio (P3, de Ana).
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values ('00000000-0000-0000-0000-000000000000', 'dddddddd-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'eva@test.local', '{"name":"Eva","username":"eva_ct"}');
insert into public.posts (id, user_id, content) values
  ('eeeeeeee-0000-0000-0000-000000000005', 'dddddddd-0000-0000-0000-000000000004', 'P5 da Eva');
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000e0', 'eeeeeeee-0000-0000-0000-000000000005', 'dddddddd-0000-0000-0000-000000000004', 'Eva no próprio post', null),
  ('cccccccc-0000-0000-0000-0000000000e1', 'eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000004', 'Eva raiz', null);
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000e2', 'eeeeeeee-0000-0000-0000-000000000005', 'dddddddd-0000-0000-0000-000000000002', 'Bia no post da Eva', 'cccccccc-0000-0000-0000-0000000000e0'),
  ('cccccccc-0000-0000-0000-0000000000e3', 'eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000004', 'Eva responde a si mesma', 'cccccccc-0000-0000-0000-0000000000e1');
insert into public.comments (id, post_id, user_id, content, parent_id) values
  ('cccccccc-0000-0000-0000-0000000000e4', 'eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000002', 'Bia ao fim da cadeia', 'cccccccc-0000-0000-0000-0000000000e3');
delete from auth.users where id = 'dddddddd-0000-0000-0000-000000000004';
select ok(
  not exists (select 1 from public.posts where id = 'eeeeeeee-0000-0000-0000-000000000005')
  and not exists (select 1 from public.comments where post_id = 'eeeeeeee-0000-0000-0000-000000000005')
  and exists (select 1 from public.comments where id = 'cccccccc-0000-0000-0000-0000000000e4' and content = 'Bia ao fim da cadeia')
  and not exists (
    select 1 from public.comments c
    where c.deleted_at is not null
      and not exists (select 1 from public.comments r where r.parent_id = c.id)),
  'conta excluída: o post dela e tudo embaixo somem, a resposta de outra pessoa fica e não sobra marcador órfão'
);

-- Avisos. Ana e Bia; P3 é de Ana.
insert into public.comments (id, post_id, user_id, content) values
  ('cccccccc-0000-0000-0000-0000000000d0', 'eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000001', 'da Ana no post dela'),
  ('cccccccc-0000-0000-0000-0000000000d1', 'eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000002', 'comentário da Bia');
delete from public.notifications;

select pg_temp.login('dddddddd-0000-0000-0000-000000000002');
set local role authenticated;
insert into public.comments (post_id, user_id, content, parent_id)
values ('eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000002', 'resposta aviso', 'cccccccc-0000-0000-0000-0000000000d0');
reset role;
select is(
  (select count(*) from public.notifications
   where user_id = 'dddddddd-0000-0000-0000-000000000001' and type = 'comment_reply'
     and actor_id = 'dddddddd-0000-0000-0000-000000000002'
     and entity_type = 'comment' and post_id = 'eeeeeeee-0000-0000-0000-000000000003'
     and entity_id = (select id from public.comments where content = 'resposta aviso')),
  1::bigint,
  'a resposta cria comment_reply para o autor do comentário-pai'
);
select is(
  (select count(*) from public.notifications where user_id = 'dddddddd-0000-0000-0000-000000000001'),
  1::bigint,
  'Ana dona do post e do comentário-pai recebe um aviso só (não dois)'
);

-- Ana desliga o aviso de comentários: não recebe.
insert into public.notification_preferences (user_id, comments)
values ('dddddddd-0000-0000-0000-000000000001', false);
delete from public.notifications;
insert into public.comments (post_id, user_id, content, parent_id)
values ('eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000002', 'resposta sem aviso', 'cccccccc-0000-0000-0000-0000000000d0');
select is(
  (select count(*) from public.notifications where user_id = 'dddddddd-0000-0000-0000-000000000001'),
  0::bigint,
  'Ana com comments = false não recebe o aviso de resposta'
);
delete from public.notification_preferences where user_id = 'dddddddd-0000-0000-0000-000000000001';

-- Apagar a resposta apaga o aviso.
delete from public.notifications;
insert into public.comments (id, post_id, user_id, content, parent_id)
values ('cccccccc-0000-0000-0000-0000000000d2', 'eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000002', 'resposta a apagar', 'cccccccc-0000-0000-0000-0000000000d0');
select is(
  (select count(*) from public.notifications where entity_id = 'cccccccc-0000-0000-0000-0000000000d2'),
  1::bigint,
  'preparo: a resposta gerou o aviso'
);
delete from public.comments where id = 'cccccccc-0000-0000-0000-0000000000d2';
select is(
  (select count(*) from public.notifications where entity_id = 'cccccccc-0000-0000-0000-0000000000d2'),
  0::bigint,
  'apagar a resposta apaga o aviso'
);

-- Resposta a comentário de outra pessoa que não é dona do post: dois avisos
-- distintos (comment para o dono do post, comment_reply para o pai).
delete from public.notifications;
insert into public.comments (id, post_id, user_id, content, parent_id)
values ('cccccccc-0000-0000-0000-0000000000d3', 'eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000001', 'Ana responde a Bia', 'cccccccc-0000-0000-0000-0000000000d1');
select is(
  (select count(*) from public.notifications where user_id = 'dddddddd-0000-0000-0000-000000000002' and type = 'comment_reply'),
  1::bigint,
  'Bia (autora do pai) recebe comment_reply quando Ana responde'
);

-- Apagar a conta e o export seguem funcionando com marcadores no banco.
select pg_temp.login('dddddddd-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok($$select public.export_my_data()$$, 'export_my_data funciona com marcadores no banco');
reset role;

-- Colunas que só os triggers mexem.
select pg_temp.login('dddddddd-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(
  $$insert into public.comments (post_id, user_id, content, deleted_at)
    values ('eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000002', 'x', now())$$,
  '42501', null, 'ninguém insere deleted_at direto'
);
select throws_ok(
  $$insert into public.comments (post_id, user_id, content, likes_count)
    values ('eeeeeeee-0000-0000-0000-000000000003', 'dddddddd-0000-0000-0000-000000000002', 'x', 99)$$,
  '42501', null, 'ninguém insere likes_count direto'
);
reset role;

select * from finish();
rollback;
