-- Editar comunidade: o dono muda descrição, tema e imagens; só admin muda nome e
-- slug depois da aprovação, e só admin edita a oficial. Vale também no Storage.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);

-- O Storage proíbe delete direto em storage.objects; este ajuste vale só nesta
-- transação e deixa as policies de delete serem testadas.
select set_config('storage.allow_delete_query', 'true', true);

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

-- Adm (admin), Dono (dono da comunidade comum), Bia (membro comum) e Outro
-- (dono de outra comunidade).
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'ab300000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'adm@edicao.local', '{"name":"Adm","username":"adm_ed"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab300000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'dono@edicao.local', '{"name":"Dono","username":"dono_ed"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab300000-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'bia@edicao.local', '{"name":"Bia","username":"bia_ed"}'),
  ('00000000-0000-0000-0000-000000000000', 'ab300000-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'outro@edicao.local', '{"name":"Outro","username":"outro_ed"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true where id = 'ab300000-0000-0000-0000-000000000001';
alter table public.profiles enable trigger profiles_privilege_guard;

-- Duas comunidades aprovadas, cada uma com seu dono (o gatilho de guarda fica
-- desligado só para gravar o status, como no seed).
alter table public.communities disable trigger communities_guard_changes;
insert into public.communities (id, name, slug, theme, status, created_by) values
  ('ab400000-0000-0000-0000-00000000000a', 'Edicao', 'edicao-teste', 'games', 'approved', 'ab300000-0000-0000-0000-000000000002'),
  ('ab400000-0000-0000-0000-00000000000b', 'Outra', 'outra-edicao', 'estudos', 'approved', 'ab300000-0000-0000-0000-000000000004');
alter table public.communities enable trigger communities_guard_changes;
insert into public.community_memberships (community_id, user_id, role) values
  ('ab400000-0000-0000-0000-00000000000a', 'ab300000-0000-0000-0000-000000000002', 'owner'),
  ('ab400000-0000-0000-0000-00000000000a', 'ab300000-0000-0000-0000-000000000003', 'member'),
  ('ab400000-0000-0000-0000-00000000000b', 'ab300000-0000-0000-0000-000000000004', 'owner')
on conflict (community_id, user_id) do update set role = excluded.role;
-- Dono forçado na oficial (como postgres): mesmo assim a política recusa.
insert into public.community_memberships (community_id, user_id, role)
values (public.official_community_id(), 'ab300000-0000-0000-0000-000000000004', 'owner')
on conflict (community_id, user_id) do update set role = excluded.role;

-- 1 a 3. O dono muda descrição, tema, avatar e capa.
select pg_temp.login('ab300000-0000-0000-0000-000000000002');
set local role authenticated;
select is(
  pg_temp.rows_changed($$update public.communities
    set description = 'Nova descrição', theme = 'musica',
        avatar_url = 'https://x.test/a.png', header_url = 'https://x.test/h.png'
    where id = 'ab400000-0000-0000-0000-00000000000a'$$),
  1, 'o dono atualiza descrição, tema, avatar e capa');
reset role;
select results_eq(
  $$select description, theme::text, avatar_url, header_url from public.communities
    where id = 'ab400000-0000-0000-0000-00000000000a'$$,
  $$values ('Nova descrição'::text, 'musica', 'https://x.test/a.png'::text, 'https://x.test/h.png'::text)$$,
  'os valores novos foram gravados');
set local role authenticated;
select is(
  pg_temp.rows_changed($$update public.communities set avatar_url = null, header_url = null
    where id = 'ab400000-0000-0000-0000-00000000000a'$$),
  1, 'o dono também remove avatar e capa');

-- 4 e 5. O dono não muda nome nem slug depois de aprovada.
select throws_ok(
  $$update public.communities set name = 'Outro nome' where id = 'ab400000-0000-0000-0000-00000000000a'$$,
  'P0001', 'community_name_locked', 'o dono não muda o nome depois de aprovada');
select throws_ok(
  $$update public.communities set slug = 'outro-endereco' where id = 'ab400000-0000-0000-0000-00000000000a'$$,
  'P0001', 'community_name_locked', 'o dono não muda o slug depois de aprovada');

-- 6. Membro comum atualiza 0 linhas.
reset role;
select pg_temp.login('ab300000-0000-0000-0000-000000000003');
set local role authenticated;
select is(
  pg_temp.rows_changed($$update public.communities set description = 'invasão'
    where id = 'ab400000-0000-0000-0000-00000000000a'$$),
  0, 'um membro comum não edita a comunidade');

-- 7 e 8. O dono de outra comunidade (e dono forçado na oficial) não edita a oficial.
reset role;
select pg_temp.login('ab300000-0000-0000-0000-000000000004');
set local role authenticated;
select is(
  pg_temp.rows_changed($$update public.communities set description = 'invasão'
    where id = 'ab400000-0000-0000-0000-00000000000a'$$),
  0, 'o dono de outra comunidade não edita esta');
select is(
  pg_temp.rows_changed($$update public.communities set description = 'invasão'
    where is_official$$),
  0, 'o dono forçado na oficial não a edita');

-- 9 a 11. O admin muda nome, slug e tudo, inclusive na oficial.
reset role;
select pg_temp.login('ab300000-0000-0000-0000-000000000001');
set local role authenticated;
select is(
  pg_temp.rows_changed($$update public.communities
    set name = 'Renomeada', slug = 'renomeada-edicao', description = 'Do admin'
    where id = 'ab400000-0000-0000-0000-00000000000a'$$),
  1, 'o admin muda nome, slug e descrição depois de aprovada');
select is(
  pg_temp.rows_changed($$update public.communities
    set description = 'Oficial editada', avatar_url = 'https://x.test/o.png', header_url = 'https://x.test/oh.png'
    where is_official$$),
  1, 'o admin edita descrição, avatar e capa da oficial');
reset role;
select results_eq(
  $$select name, slug, description from public.communities where id = 'ab400000-0000-0000-0000-00000000000a'$$,
  $$values ('Renomeada'::text, 'renomeada-edicao'::text, 'Do admin'::text)$$,
  'nome e slug novos foram gravados');

-- Storage, pasta da comunidade comum.
-- 12 a 14. O dono envia, troca e apaga arquivos da comunidade.
select pg_temp.login('ab300000-0000-0000-0000-000000000002');
set local role authenticated;
select lives_ok($$
  insert into storage.objects (bucket_id, name, owner, owner_id)
  values ('community-images', 'ab400000-0000-0000-0000-00000000000a/avatar-1.png',
    'ab300000-0000-0000-0000-000000000002', 'ab300000-0000-0000-0000-000000000002')
$$, 'o dono envia imagem da comunidade');
select is(
  pg_temp.rows_changed($$update storage.objects set metadata = '{"x":1}'::jsonb
    where bucket_id = 'community-images' and name = 'ab400000-0000-0000-0000-00000000000a/avatar-1.png'$$),
  1, 'o dono troca o arquivo da comunidade');
select is(
  pg_temp.rows_changed($$delete from storage.objects
    where bucket_id = 'community-images' and name = 'ab400000-0000-0000-0000-00000000000a/avatar-1.png'$$),
  1, 'o dono apaga o arquivo antigo');

-- 15 e 16. Membro comum não envia nem apaga.
insert into storage.objects (bucket_id, name, owner, owner_id)
values ('community-images', 'ab400000-0000-0000-0000-00000000000a/header-1.png',
  'ab300000-0000-0000-0000-000000000002', 'ab300000-0000-0000-0000-000000000002');
reset role;
select pg_temp.login('ab300000-0000-0000-0000-000000000003');
set local role authenticated;
select throws_ok($$
  insert into storage.objects (bucket_id, name, owner, owner_id)
  values ('community-images', 'ab400000-0000-0000-0000-00000000000a/avatar-2.png',
    'ab300000-0000-0000-0000-000000000003', 'ab300000-0000-0000-0000-000000000003')
$$, '42501', null, 'um membro comum não envia imagem da comunidade');
select is(
  pg_temp.rows_changed($$delete from storage.objects
    where bucket_id = 'community-images' and name = 'ab400000-0000-0000-0000-00000000000a/header-1.png'$$),
  0, 'um membro comum não apaga arquivo da comunidade');

-- 17 a 19. O admin envia e apaga em qualquer comunidade, inclusive a oficial (sem dono).
reset role;
select pg_temp.login('ab300000-0000-0000-0000-000000000001');
set local role authenticated;
select lives_ok($$
  insert into storage.objects (bucket_id, name, owner, owner_id)
  values ('community-images', 'ab400000-0000-0000-0000-00000000000a/avatar-3.png',
    'ab300000-0000-0000-0000-000000000001', 'ab300000-0000-0000-0000-000000000001')
$$, 'o admin envia imagem de uma comunidade comum');
select lives_ok(format($f$
  insert into storage.objects (bucket_id, name, owner, owner_id)
  values ('community-images', %L,
    'ab300000-0000-0000-0000-000000000001', 'ab300000-0000-0000-0000-000000000001')
$f$, public.official_community_id()::text || '/avatar-1.png'),
  'o admin envia imagem da oficial');
select is(
  pg_temp.rows_changed(format($f$delete from storage.objects
    where bucket_id = 'community-images' and name = %L$f$, public.official_community_id()::text || '/avatar-1.png')),
  1, 'o admin apaga o arquivo da oficial');

-- 20 a 23. O dono comum não envia na pasta da oficial nem mexe em outra comunidade.
reset role;
-- Arquivo que já existe na pasta da comunidade B (gravado como postgres).
insert into storage.objects (bucket_id, name, owner, owner_id)
values ('community-images', 'ab400000-0000-0000-0000-00000000000b/avatar-9.png',
  'ab300000-0000-0000-0000-000000000004', 'ab300000-0000-0000-0000-000000000004');
select pg_temp.login('ab300000-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(format($f$
  insert into storage.objects (bucket_id, name, owner, owner_id)
  values ('community-images', %L,
    'ab300000-0000-0000-0000-000000000002', 'ab300000-0000-0000-0000-000000000002')
$f$, public.official_community_id()::text || '/avatar-2.png'),
  '42501', null, 'o dono de outra comunidade não envia imagem da oficial');
select is(
  pg_temp.rows_changed($$delete from storage.objects
    where bucket_id = 'community-images' and name = 'ab400000-0000-0000-0000-00000000000b/avatar-9.png'$$),
  0, 'o dono de outra comunidade não apaga o arquivo da comunidade B');
reset role;
select is(
  (select count(*)::int from storage.objects
    where bucket_id = 'community-images' and name = 'ab400000-0000-0000-0000-00000000000b/avatar-9.png'),
  1, 'o arquivo da comunidade B continua lá');
select pg_temp.login('ab300000-0000-0000-0000-000000000004');
set local role authenticated;
select is(
  pg_temp.rows_changed($$delete from storage.objects
    where bucket_id = 'community-images' and name = 'ab400000-0000-0000-0000-00000000000b/avatar-9.png'$$),
  1, 'o dono da comunidade B apaga o arquivo dela');
reset role;

-- 24 a 27. can_manage_community_files: o caminho de dono não vale na oficial,
-- como na policy communities_update_owner (dono, não oficial); o admin vale em
-- todas. Bia vira "dona" da oficial direto no banco, sem ser admin.
update public.community_memberships set role = 'owner'
where community_id = public.official_community_id()
  and user_id = 'ab300000-0000-0000-0000-000000000003';
select pg_temp.login('ab300000-0000-0000-0000-000000000002');
set local role authenticated;
select is(public.can_manage_community_files('ab400000-0000-0000-0000-00000000000a'),
  true, 'can_manage_community_files: o dono de uma comunidade comum gerencia os arquivos dela');
reset role;
select pg_temp.login('ab300000-0000-0000-0000-000000000003');
set local role authenticated;
select is(public.can_manage_community_files(public.official_community_id()::text),
  false, 'can_manage_community_files: "dona" da oficial que não é admin não gerencia os arquivos dela');
select throws_ok(format($f$
  insert into storage.objects (bucket_id, name, owner, owner_id)
  values ('community-images', %L,
    'ab300000-0000-0000-0000-000000000003', 'ab300000-0000-0000-0000-000000000003')
$f$, public.official_community_id()::text || '/avatar-3.png'),
  '42501', null, '"dona" da oficial que não é admin não envia imagem dela');
reset role;
select pg_temp.login('ab300000-0000-0000-0000-000000000001');
set local role authenticated;
select is(public.can_manage_community_files(public.official_community_id()::text),
  true, 'can_manage_community_files: o admin gerencia os arquivos da oficial');
reset role;

select * from finish();
rollback;
