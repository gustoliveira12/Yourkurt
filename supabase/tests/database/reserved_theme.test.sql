-- Tema "Avisos do Espro" reservado: só admin cria ou troca para ele; quem já
-- está numa comunidade com o tema edita o resto sem erro.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'ab500000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'adm@tema.local', '{"name":"Adm","username":"adm_tema"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab500000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'dono@tema.local', '{"name":"Dono","username":"dono_tema"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true where id = 'ab500000-0000-0000-0000-000000000001';
alter table public.profiles enable trigger profiles_privilege_guard;

-- Duas comunidades do dono: uma comum e uma que já tem o tema reservado.
alter table public.communities disable trigger communities_guard_changes;
insert into public.communities (id, name, slug, theme, status, created_by) values
  ('ab600000-0000-0000-0000-00000000000a', 'Comum', 'tema-comum', 'games', 'approved', 'ab500000-0000-0000-0000-000000000002'),
  ('ab600000-0000-0000-0000-00000000000b', 'Reservada', 'tema-reservada', 'avisos_espro', 'approved', 'ab500000-0000-0000-0000-000000000002');
alter table public.communities enable trigger communities_guard_changes;
insert into public.community_memberships (community_id, user_id, role) values
  ('ab600000-0000-0000-0000-00000000000a', 'ab500000-0000-0000-0000-000000000002', 'owner'),
  ('ab600000-0000-0000-0000-00000000000b', 'ab500000-0000-0000-0000-000000000002', 'owner')
on conflict (community_id, user_id) do update set role = excluded.role;

-- 1 a 3. Pessoa comum não cria nem troca para o tema.
select pg_temp.login('ab500000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(
  $$insert into public.communities (name, slug, theme)
    values ('Nova', 'tema-nova', 'avisos_espro')$$,
  'P0001', 'reserved_theme', 'pessoa comum não cria comunidade com o tema reservado');
select throws_ok(
  $$update public.communities set theme = 'avisos_espro' where id = 'ab600000-0000-0000-0000-00000000000a'$$,
  'P0001', 'reserved_theme', 'pessoa comum não troca para o tema reservado');
select lives_ok(
  $$insert into public.communities (name, slug, theme)
    values ('Nova2', 'tema-nova2', 'musica')$$,
  'pessoa comum cria com outro tema');

-- 4 e 5. Quem já está no tema reservado edita a descrição, mas não o reaplica
-- depois de sair dele.
select lives_ok(
  $$update public.communities set description = 'Nova descrição' where id = 'ab600000-0000-0000-0000-00000000000b'$$,
  'o dono de comunidade com o tema reservado edita a descrição');
select lives_ok(
  $$update public.communities set theme = 'musica' where id = 'ab600000-0000-0000-0000-00000000000b'$$,
  'o dono sai do tema reservado');
select throws_ok(
  $$update public.communities set theme = 'avisos_espro' where id = 'ab600000-0000-0000-0000-00000000000b'$$,
  'P0001', 'reserved_theme', 'e não volta para ele');

-- 7 e 8. Admin cria e troca.
reset role;
select pg_temp.login('ab500000-0000-0000-0000-000000000001');
set local role authenticated;
select lives_ok(
  $$insert into public.communities (name, slug, theme)
    values ('AdmNova', 'tema-adm', 'avisos_espro')$$,
  'admin cria comunidade com o tema reservado');
select lives_ok(
  $$update public.communities set theme = 'avisos_espro' where id = 'ab600000-0000-0000-0000-00000000000a'$$,
  'admin troca para o tema reservado');

select * from finish();
rollback;
