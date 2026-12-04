-- Comunidade oficial c/yourkurt: criada pela migration, todos entram, só admin
-- ou quem tem a tag yourkurt posta nela, e o Alerta só existe nela.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(41);

-- Entra como um usuário, como o PostgREST faz com o JWT.
create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Roda um comando e devolve quantas linhas ele afetou (a RLS filtra sem erro).
create function pg_temp.rows_changed(p_sql text) returns integer language plpgsql as $$
declare n integer;
begin
  execute p_sql;
  get diagnostics n = row_count;
  return n;
end;
$$;

-- 1 a 4. A oficial vem da migration, com os valores fixos, e é única.
select is((select count(*) from public.communities where is_official)::int, 1, 'uma oficial');
select results_eq(
  $$select name, slug, theme::text, description, status::text, created_by
    from public.communities where is_official$$,
  $$values ('Yourkurt'::text, 'yourkurt'::text, 'avisos_espro', 'Avisos oficiais do Yourkurt'::text, 'approved', null::uuid)$$,
  'a oficial tem nome, slug, tema, descrição, status e nenhum dono');
select is(public.official_community_id(), (select id from public.communities where is_official),
  'official_community_id devolve a oficial');
select throws_ok(
  $$insert into public.communities (name, slug, theme, status, is_official)
    values ('Outra oficial', 'outra-oficial', 'games', 'approved', true)$$,
  '23505', null, 'não existe uma segunda oficial');

-- 5. Quem já existia (seed, migrations) entrou na oficial.
select ok(
  not exists (
    select 1 from public.profiles p
    where not exists (
      select 1 from public.community_memberships m
      where m.community_id = public.official_community_id() and m.user_id = p.id
    )
  ),
  'todo perfil existente é membro da oficial');

-- Adm (admin do site), Sup (super admin), Bia (comum), Yara (tag yourkurt),
-- Dono (dono da comunidade comum) e Novo (só o cadastro).
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'ab100000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'adm@oficial.local', '{"name":"Adm","username":"adm_of"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab100000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'sup@oficial.local', '{"name":"Sup","username":"sup_of"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab100000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'bia@oficial.local', '{"name":"Bia","username":"bia_of"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab100000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'yara@oficial.local', '{"name":"Yara","username":"yara_of"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab100000-0000-0000-0000-000000000005', 'authenticated', 'authenticated', 'dono@oficial.local', '{"name":"Dono","username":"dono_of"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab100000-0000-0000-0000-000000000006', 'authenticated', 'authenticated', 'novo@oficial.local', '{"name":"Novo","username":"novo_of"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true where id = 'ab100000-0000-0000-0000-000000000001';
update public.profiles set is_super_admin = true where id = 'ab100000-0000-0000-0000-000000000002';
alter table public.profiles enable trigger profiles_privilege_guard;
update public.profiles set tags = '{yourkurt}' where id = 'ab100000-0000-0000-0000-000000000004';

-- Comunidade comum aprovada, do Dono. O trigger de guarda é desligado só para
-- gravar o status, como no seed; o de dono continua ligado. Bia entra nela.
alter table public.communities disable trigger communities_guard_changes;
insert into public.communities (id, name, slug, theme, status, created_by) values
  ('ab200000-0000-0000-0000-00000000000a', 'Comum', 'comum-oficial', 'games', 'approved', 'ab100000-0000-0000-0000-000000000005');
alter table public.communities enable trigger communities_guard_changes;
insert into public.community_memberships (community_id, user_id, role) values
  ('ab200000-0000-0000-0000-00000000000a', 'ab100000-0000-0000-0000-000000000003', 'member');

-- 6 e 7. Cadastro novo entra na oficial como membro, e a contagem acompanha.
select is(
  (select role from public.community_memberships
   where community_id = public.official_community_id() and user_id = 'ab100000-0000-0000-0000-000000000006'),
  'member', 'cadastro novo entra na oficial como membro');
select is(
  (select members_count from public.communities where is_official),
  (select count(*)::int from public.community_memberships where community_id = public.official_community_id()),
  'members_count da oficial conta todos os membros');

-- 8 a 13. Quem pode postar na oficial.
select is(public.can_post_in_official('ab100000-0000-0000-0000-000000000001'), true, 'admin pode postar na oficial');
select is(public.can_post_in_official('ab100000-0000-0000-0000-000000000002'), true, 'super admin pode postar na oficial');
select is(public.can_post_in_official('ab100000-0000-0000-0000-000000000004'), true, 'tag yourkurt pode postar na oficial');
select is(public.can_post_in_official('ab100000-0000-0000-0000-000000000003'), false, 'pessoa comum não pode postar na oficial');
select is(public.can_post_in_official('ab100000-0000-0000-0000-0000000000ff'), false, 'id sem perfil não pode postar na oficial');
select is(public.can_post_in_official(null), false, 'id nulo não pode postar na oficial');

-- 14 a 19. Privilégios: is_official é só do banco; is_alert entra no insert e
-- não no update; as funções novas não ficam abertas a anon.
select ok(not has_column_privilege('authenticated', 'public.communities', 'is_official', 'UPDATE'),
  'cliente não altera is_official');
select ok(not has_column_privilege('authenticated', 'public.communities', 'is_official', 'INSERT'),
  'cliente não grava is_official ao pedir comunidade');
select ok(has_column_privilege('authenticated', 'public.communities', 'is_official', 'SELECT'),
  'cliente lê is_official');
select ok(has_column_privilege('authenticated', 'public.posts', 'is_alert', 'INSERT')
  and has_column_privilege('authenticated', 'public.posts', 'is_alert', 'SELECT')
  and not has_column_privilege('authenticated', 'public.posts', 'is_alert', 'UPDATE'),
  'cliente grava is_alert só ao publicar e lê a coluna');
select ok(
  not has_function_privilege('anon', 'public.can_post_in_official(uuid)', 'EXECUTE')
  and not has_function_privilege('anon', 'public.official_community_id()', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.can_post_in_official(uuid)', 'EXECUTE')
  and has_function_privilege('authenticated', 'public.official_community_id()', 'EXECUTE'),
  'funções novas só para quem está logado');
select col_default_is('public', 'posts', 'is_alert', 'false', 'post nasce sem Alerta');

-- 20 a 22. A oficial não tem dono: só admin edita, e nem admin troca is_official.
select pg_temp.login('ab100000-0000-0000-0000-000000000003');
set local role authenticated;
select is(
  pg_temp.rows_changed($$update public.communities set description = 'Invadida' where is_official$$),
  0, 'pessoa comum não edita a oficial');
reset role;
select pg_temp.login('ab100000-0000-0000-0000-000000000001');
set local role authenticated;
select is(
  pg_temp.rows_changed($$update public.communities set description = 'Avisos oficiais do Yourkurt.' where is_official$$),
  1, 'admin edita a descrição da oficial');
select throws_ok(
  $$update public.communities set is_official = false where is_official$$,
  '42501', null, 'nem admin desmarca a oficial');
reset role;

-- 23 a 27. Bia (comum, membro da oficial): não posta na oficial nem marca
-- Alerta em outra comunidade; nas outras comunidades nada muda.
select pg_temp.login('ab100000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok(
  $$insert into public.posts (user_id, community_id, content)
    values ('ab100000-0000-0000-0000-000000000003', public.official_community_id(), 'x')$$,
  '42501', null, 'membro comum não posta na oficial');
select throws_ok(
  $$insert into public.posts (user_id, community_id, content, is_alert)
    values ('ab100000-0000-0000-0000-000000000003', public.official_community_id(), 'x', true)$$,
  '42501', null, 'membro comum não marca Alerta na oficial');
select throws_ok(
  $$insert into public.posts (user_id, community_id, content, is_alert)
    values ('ab100000-0000-0000-0000-000000000003', 'ab200000-0000-0000-0000-00000000000a', 'x', true)$$,
  '42501', 'alert_not_allowed', 'Alerta fora da oficial é recusado');
select lives_ok(
  $$insert into public.posts (user_id, community_id, content)
    values ('ab100000-0000-0000-0000-000000000003', 'ab200000-0000-0000-0000-00000000000a', 'Bia na comum')$$,
  'membro posta normalmente na comunidade comum');
select throws_ok(
  $$insert into public.posts (user_id, content, is_alert)
    values ('ab100000-0000-0000-0000-000000000003', 'perfil', true)$$,
  '42501', 'alert_not_allowed', 'Alerta no perfil é recusado');
reset role;

-- 28 e 29. Admin, que não entrou na comunidade comum, continua recusado nela;
-- na oficial ele posta e marca Alerta.
select pg_temp.login('ab100000-0000-0000-0000-000000000001');
set local role authenticated;
select throws_ok(
  $$insert into public.posts (user_id, community_id, content)
    values ('ab100000-0000-0000-0000-000000000001', 'ab200000-0000-0000-0000-00000000000a', 'x')$$,
  '42501', null, 'quem não é membro da comum segue recusado nela');
select lives_ok(
  $$insert into public.posts (user_id, community_id, content, is_alert)
    values ('ab100000-0000-0000-0000-000000000001', public.official_community_id(), 'aviso do admin', true)$$,
  'admin posta Alerta na oficial');
reset role;

-- 30 a 33. Yara (tag yourkurt) sai da oficial e continua postando e marcando
-- Alerta nela; na comunidade comum, mesmo como membro, não marca Alerta.
select pg_temp.login('ab100000-0000-0000-0000-000000000004');
set local role authenticated;
select lives_ok(
  $$delete from public.community_memberships
    where community_id = public.official_community_id() and user_id = 'ab100000-0000-0000-0000-000000000004'$$,
  'Yara sai da oficial');
select lives_ok(
  $$insert into public.posts (user_id, community_id, content, is_alert)
    values ('ab100000-0000-0000-0000-000000000004', public.official_community_id(), 'aviso da yara', true)$$,
  'tag yourkurt fora da oficial posta e marca Alerta');
select lives_ok(
  $$insert into public.community_memberships (community_id, user_id, role)
    values ('ab200000-0000-0000-0000-00000000000a', 'ab100000-0000-0000-0000-000000000004', 'member')$$,
  'Yara entra na comunidade comum');
select throws_ok(
  $$insert into public.posts (user_id, community_id, content, is_alert)
    values ('ab100000-0000-0000-0000-000000000004', 'ab200000-0000-0000-0000-00000000000a', 'x', true)$$,
  '42501', 'alert_not_allowed', 'nem quem tem a tag marca Alerta fora da oficial');
reset role;

-- 34. O Alerta ficou gravado.
select is(
  (select is_alert from public.posts where content = 'aviso da yara'),
  true, 'post da Yara é Alerta');

-- 35. Yara perde a tag: passa a ser recusada; o post antigo fica.
update public.profiles set tags = '{}' where id = 'ab100000-0000-0000-0000-000000000004';
select pg_temp.login('ab100000-0000-0000-0000-000000000004');
set local role authenticated;
select throws_ok(
  $$insert into public.posts (user_id, community_id, content)
    values ('ab100000-0000-0000-0000-000000000004', public.official_community_id(), 'x')$$,
  '42501', null, 'quem perde a tag é recusado na oficial');
reset role;

-- 36 a 38. is_alert não muda depois de publicado (nem pelo banco direto), nos
-- dois sentidos; o resto do post continua editável.
select throws_ok(
  $$update public.posts set is_alert = false where content = 'aviso da yara'$$,
  'alert_immutable', 'Alerta não é desmarcado');
select throws_ok(
  $$update public.posts set is_alert = true where content = 'Bia na comum'$$,
  'alert_immutable', 'post comum não vira Alerta');
select lives_ok(
  $$update public.posts set content = 'aviso da yara (editado)' where content = 'aviso da yara'$$,
  'editar o texto de um Alerta continua possível');

-- 39 a 41. Bia sai da oficial e volta.
select pg_temp.login('ab100000-0000-0000-0000-000000000003');
set local role authenticated;
select lives_ok(
  $$delete from public.community_memberships
    where community_id = public.official_community_id() and user_id = 'ab100000-0000-0000-0000-000000000003'$$,
  'Bia sai da oficial');
select lives_ok(
  $$insert into public.community_memberships (community_id, user_id, role)
    values (public.official_community_id(), 'ab100000-0000-0000-0000-000000000003', 'member')$$,
  'Bia volta para a oficial');
reset role;
select ok(
  exists (select 1 from public.community_memberships
          where community_id = public.official_community_id()
            and user_id = 'ab100000-0000-0000-0000-000000000003' and role = 'member'),
  'Bia é membro da oficial de novo');

select * from finish();
rollback;
