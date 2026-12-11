-- Contrair (parte 3, Task 6): as páginas de equipe e is_test_account saíram do
-- banco. Confere que tabelas, colunas, funções e campos antigos não existem
-- mais e que o que os usava continua funcionando sem eles.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- 1 a 3. Tabelas e coluna de equipe.
select hasnt_table('public', 'team_pages', 'team_pages não existe mais');
select hasnt_table('public', 'team_memberships', 'team_memberships não existe mais');
select hasnt_column('public', 'posts', 'author_team_page_id',
  'posts não tem mais a coluna author_team_page_id');

-- 4 a 9. Funções de equipe.
select hasnt_function('public', 'is_current_user_team_manager',
  'is_current_user_team_manager não existe mais');
select hasnt_function('public', 'set_team_member_permissions',
  'set_team_member_permissions não existe mais');
select hasnt_function('public', 'prevent_team_membership_identity_change',
  'prevent_team_membership_identity_change não existe mais');
select hasnt_function('public', 'prevent_team_owner_role_change',
  'prevent_team_owner_role_change não existe mais');
select hasnt_function('public', 'prevent_team_page_identity_change',
  'prevent_team_page_identity_change não existe mais');
select hasnt_function('public', 'prevent_team_pages_created_by_update',
  'prevent_team_pages_created_by_update não existe mais');

-- 10 e 11. Formatos de retorno sem os campos antigos.
select ok(not exists (
    select 1 from pg_attribute
    where attrelid = (select typrelid from pg_type where oid = 'public.post_card'::regtype)
      and attname = 'author_team_page_id' and not attisdropped),
  'post_card não tem mais author_team_page_id');
select ok(not exists (
    select 1 from pg_proc, unnest(proargnames) as a(name)
    where oid = 'public.get_post_comments(uuid)'::regprocedure and a.name = 'author_is_test'),
  'get_post_comments não devolve mais author_is_test');

-- 12 a 14. Nada no banco cita mais equipes ou is_test_account.
select is((select count(*)::int from pg_policies
    where coalesce(qual, '') || coalesce(with_check, '') ~* 'team_|is_test_account'),
  0, 'nenhuma policy cita equipes ou is_test_account');
select is((select array_agg(p.proname::text order by p.proname)
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f'
      and pg_get_functiondef(p.oid) ~* 'team_|is_test_account|author_is_test'),
  null::text[], 'nenhuma função cita equipes ou is_test_account');
select is((select count(*)::int from pg_trigger where not tgisinternal and tgname ~* 'team'),
  0, 'nenhum gatilho de equipe sobrou');

-- 15 a 22. O que usava equipes segue funcionando. Ana posta e exporta.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'abc00000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ana@contrair.local', '{"name":"Ana","username":"ana_ctr"}'),
  ('00000000-0000-0000-0000-000000000000', 'abc00000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@contrair.local', '{"name":"Bia","username":"bia_ctr","profile_visibility":"private"}');

select pg_temp.login('abc00000-0000-0000-0000-000000000001');
set local role authenticated;
select lives_ok(
  $$insert into public.posts (user_id, content)
    values ('abc00000-0000-0000-0000-000000000001', 'Olá #contrair')$$,
  'posts_insert_own: post próprio fora de comunidade continua permitido');
select throws_ok(
  $$insert into public.posts (user_id, content)
    values ('abc00000-0000-0000-0000-000000000002', 'em nome de outra')$$,
  '42501', null, 'posts_insert_own: post em nome de outra pessoa continua recusado');
select is((select count(*)::int from public.get_post_cards(
    array(select id from public.posts where content = 'Olá #contrair'))),
  1, 'get_post_cards devolve o card sem o campo de equipe');
select ok(exists (select 1 from public.get_trending_hashtags(50) where tag = 'contrair'),
  'get_trending_hashtags conta o post público de perfil público');
select ok(
  not (public.export_my_data() ? 'team_memberships')
  and not ((public.export_my_data() -> 'posts' -> 0) ? 'author_team_page_id')
  and public.export_my_data() -> 'posts' -> 0 ->> 'content' = 'Olá #contrair',
  'export_my_data exporta os posts sem dados de equipe');
select lives_ok($$select public.check_my_account_deletable()$$,
  'check_my_account_deletable libera quem não é super admin');
reset role;

-- Bia (perfil privado) posta em público; Ana não a segue e não vê o post.
insert into public.posts (id, user_id, content, is_public)
values ('abc00000-0000-0000-0000-0000000000b1', 'abc00000-0000-0000-0000-000000000002', 'Segredo #contrairprivado', true);
select pg_temp.login('abc00000-0000-0000-0000-000000000001');
set local role authenticated;
select is((select count(*)::int from public.posts where id = 'abc00000-0000-0000-0000-0000000000b1'),
  0, 'posts_select_visible: post de perfil privado continua escondido');
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'contrairprivado'),
  'get_trending_hashtags não conta post de perfil privado');
reset role;

select * from finish();
rollback;
