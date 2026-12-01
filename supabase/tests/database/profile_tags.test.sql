-- Tags de usuário (profiles.tags): só o super admin marca, qualquer logado lê.
-- Por enquanto só a Yourkurt passa por set_user_tag; o Dev segue em
-- is_test_account até a parte 2 das comunidades.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);

create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- Super admin, admin comum e usuária comum. O trigger de privilégios é
-- desligado só para criar os papéis, como faz o seed.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'abababab-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'sup@tags.local', '{"name":"Sup","username":"sup_tags"}'),
  ('00000000-0000-0000-0000-000000000000', 'abababab-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'adm@tags.local', '{"name":"Adm","username":"adm_tags"}'),
  ('00000000-0000-0000-0000-000000000000', 'abababab-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'ana@tags.local', '{"name":"Anatagx","username":"anatagx"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true, is_super_admin = true where id = 'abababab-0000-0000-0000-000000000001';
update public.profiles set is_admin = true where id = 'abababab-0000-0000-0000-000000000002';
alter table public.profiles enable trigger profiles_privilege_guard;

insert into public.posts (id, user_id, content)
values ('abababab-0000-0000-0000-0000000000f1', 'abababab-0000-0000-0000-000000000003', 'post da Ana');
insert into public.comments (id, post_id, user_id, content)
values ('abababab-0000-0000-0000-0000000000c1', 'abababab-0000-0000-0000-0000000000f1', 'abababab-0000-0000-0000-000000000003', 'comentário da Ana');

-- 1. Estrutura: enum fixo e coluna com lista vazia por padrão.
select is(enum_range(null::public.profile_tag)::text[], array['dev', 'yourkurt'],
  'o enum profile_tag tem dev e yourkurt');
select col_type_is('public', 'profiles', 'tags', 'profile_tag[]', 'tags é uma lista de profile_tag');
select col_not_null('public', 'profiles', 'tags', 'tags não aceita nulo');
select is((select tags from public.profiles where id = 'abababab-0000-0000-0000-000000000003'),
  '{}'::public.profile_tag[], 'perfil novo começa sem tags');

-- 2. Ninguém altera tags por update direto; qualquer logado lê.
select pg_temp.login('abababab-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok(
  $$update public.profiles set tags = '{yourkurt}' where id = 'abababab-0000-0000-0000-000000000003'$$,
  '42501', null, 'usuária não se marca por update direto');
select lives_ok($$select tags from public.profiles$$, 'qualquer logado lê as tags');

-- 3. Usuária comum e admin comum não usam a função.
select throws_ok(
  $$select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'yourkurt', true)$$,
  '42501', 'not_super_admin', 'usuária comum não marca pela função');
reset role;
select pg_temp.login('abababab-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(
  $$select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'yourkurt', true)$$,
  '42501', 'not_super_admin', 'admin comum não marca');
reset role;

-- 4. Nem o super admin altera por update direto.
select pg_temp.login('abababab-0000-0000-0000-000000000001');
set local role authenticated;
select throws_ok(
  $$update public.profiles set tags = '{yourkurt}' where id = 'abababab-0000-0000-0000-000000000003'$$,
  '42501', null, 'super admin também não marca por update direto');

-- 5. Super admin liga a Yourkurt, de forma idempotente.
select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'yourkurt', true);
select is((select tags from public.profiles where id = 'abababab-0000-0000-0000-000000000003'),
  '{yourkurt}'::public.profile_tag[], 'super admin liga a Yourkurt');
select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'yourkurt', true);
select is((select tags from public.profiles where id = 'abababab-0000-0000-0000-000000000003'),
  '{yourkurt}'::public.profile_tag[], 'ligar de novo não duplica a tag');
select is((select count(*)::int from public.admin_audit_logs
  where action = 'set_tag' and target_user_id = 'abababab-0000-0000-0000-000000000003'),
  2, 'cada chamada é registrada na auditoria');
select is((select details from public.admin_audit_logs
  where action = 'set_tag' and target_user_id = 'abababab-0000-0000-0000-000000000003'
  order by created_at limit 1),
  '{"tag": "yourkurt", "enabled": true}'::jsonb, 'o registro guarda a tag e o valor');

-- 6. As leituras que exibem o selo devolvem as tags.
select is((select tags from public.list_manageable_users()
  where id = 'abababab-0000-0000-0000-000000000003'),
  '{yourkurt}'::public.profile_tag[], 'list_manageable_users devolve as tags');
select is((select tags from public.search_profiles('anatagx')
  where id = 'abababab-0000-0000-0000-000000000003'),
  '{yourkurt}'::public.profile_tag[], 'search_profiles devolve as tags');
select is((select author_tags from public.get_post_comments('abababab-0000-0000-0000-0000000000f1')
  where id = 'abababab-0000-0000-0000-0000000000c1'),
  '{yourkurt}'::public.profile_tag[], 'get_post_comments devolve as tags do autor');

-- 7. has_profile_tag.
select is(public.has_profile_tag('abababab-0000-0000-0000-000000000003', 'yourkurt'), true,
  'has_profile_tag: verdadeiro com a tag');
select is(public.has_profile_tag('abababab-0000-0000-0000-000000000002', 'yourkurt'), false,
  'has_profile_tag: falso sem a tag');
select is(public.has_profile_tag('abababab-0000-0000-0000-0000000000ff', 'yourkurt'), false,
  'has_profile_tag: falso para perfil inexistente');
select is(public.has_profile_tag(null, 'yourkurt'), false,
  'has_profile_tag: falso para usuário nulo');

-- 8. Super admin desliga a Yourkurt (e desligar de novo não dá erro).
select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'yourkurt', false);
select is((select tags from public.profiles where id = 'abababab-0000-0000-0000-000000000003'),
  '{}'::public.profile_tag[], 'super admin desliga a Yourkurt');
select lives_ok(
  $$select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'yourkurt', false)$$,
  'desligar de novo não dá erro');
select is(public.has_profile_tag('abababab-0000-0000-0000-000000000003', 'yourkurt'), false,
  'has_profile_tag: falso depois de desligar');

-- 9. Valores inválidos e perfil inexistente.
select throws_ok(
  $$select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'dev', true)$$,
  '22023', 'invalid_value', 'o Dev ainda não passa por set_user_tag');
select throws_ok(
  $$select public.set_user_tag('abababab-0000-0000-0000-000000000003', 'yourkurt', null)$$,
  '22023', 'invalid_value', 'valor nulo é recusado');
select throws_ok(
  $$select public.set_user_tag('abababab-0000-0000-0000-0000000000ff', 'yourkurt', true)$$,
  'P0002', 'user_not_found', 'perfil inexistente');
reset role;

-- 10. Visitante sem login não chama as funções.
set local role anon;
select throws_ok(
  $$select public.has_profile_tag('abababab-0000-0000-0000-000000000003', 'yourkurt')$$,
  '42501', null, 'anon não chama has_profile_tag');
reset role;

select * from finish();
rollback;
