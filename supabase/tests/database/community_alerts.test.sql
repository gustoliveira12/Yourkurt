-- Alerta da comunidade oficial: avisa todos os perfis (menos o autor) num só
-- insert, apaga os avisos junto com o post e aparece no card.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

-- Admin (autor dos alertas) e Bia (comum); mais 48 perfis para somar 50 novos.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'ac100000-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'adm@alerta.local', '{"name":"Adm","username":"adm_al"}'),
  ('00000000-0000-0000-0000-000000000000', 'ac100000-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@alerta.local', '{"name":"Bia","username":"bia_al"}');
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
select '00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated',
  'u' || g || '@alerta.local', jsonb_build_object('name', 'U' || g, 'username', 'u_al_' || g)
from generate_series(1, 48) g;
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true where id = 'ac100000-0000-0000-0000-000000000001';
alter table public.profiles enable trigger profiles_privilege_guard;

-- Quem saiu da oficial continua perfil e continua recebendo o aviso.
delete from public.community_memberships
where community_id = public.official_community_id()
  and user_id = 'ac100000-0000-0000-0000-000000000002';

-- Um post comum e dois alertas, todos na oficial.
insert into public.posts (id, user_id, community_id, content, is_alert) values
  ('ac300000-0000-0000-0000-000000000001', 'ac100000-0000-0000-0000-000000000001', public.official_community_id(), 'Aviso comum', false),
  ('ac300000-0000-0000-0000-000000000002', 'ac100000-0000-0000-0000-000000000001', public.official_community_id(), 'Alerta um', true),
  ('ac300000-0000-0000-0000-000000000003', 'ac100000-0000-0000-0000-000000000001', public.official_community_id(), 'Alerta dois', true);

select is(
  (select count(*) from public.notifications where type = 'community_alert' and entity_id = 'ac300000-0000-0000-0000-000000000002')::int,
  (select count(*)::int - 1 from public.profiles),
  'todos menos o autor recebem o alerta');
select is(
  (select count(*) from public.notifications where type = 'community_alert' and entity_id = 'ac300000-0000-0000-0000-000000000002'
     and user_id = 'ac100000-0000-0000-0000-000000000001')::int,
  0, 'o autor não recebe o próprio alerta');
select is(
  (select count(*) from public.notifications where type = 'community_alert' and user_id = 'ac100000-0000-0000-0000-000000000002'
     and entity_id = 'ac300000-0000-0000-0000-000000000002')::int,
  1, 'quem saiu da oficial também recebe');
select is(
  (select count(*) from public.notifications where type = 'community_alert' and entity_id = 'ac300000-0000-0000-0000-000000000001')::int,
  0, 'post sem alerta não avisa');
select results_eq(
  $$select actor_id, entity_type from public.notifications
    where type = 'community_alert' and entity_id = 'ac300000-0000-0000-0000-000000000002'
      and user_id = 'ac100000-0000-0000-0000-000000000002'$$,
  $$values ('ac100000-0000-0000-0000-000000000001'::uuid, 'post'::text)$$,
  'o aviso tem o autor como ator e aponta para o post');

select is(
  (select count(*) from public.notifications where type = 'community_alert' and entity_id = 'ac300000-0000-0000-0000-000000000003'
     and post_id is distinct from entity_id)::int,
  0, 'os avisos têm post_id igual ao post');

-- Apagar o post apaga os avisos dele e só dele.
delete from public.posts where id = 'ac300000-0000-0000-0000-000000000002';
select is(
  (select count(*) from public.notifications where entity_id = 'ac300000-0000-0000-0000-000000000002')::int,
  0, 'apagar o post apaga os avisos');
select is(
  (select count(*) from public.notifications where type = 'community_alert' and entity_id = 'ac300000-0000-0000-0000-000000000003')::int,
  (select count(*)::int - 1 from public.profiles), 'os avisos de outro alerta ficam');

-- Card: is_alert e community.is_official.
select is((select is_alert from public.get_post_cards(array['ac300000-0000-0000-0000-000000000003']::uuid[])), true, 'card traz is_alert');
select is((select community->>'is_official' from public.get_post_cards(array['ac300000-0000-0000-0000-000000000003']::uuid[])), 'true', 'card traz community.is_official');
select is((select is_alert from public.get_post_cards(array['ac300000-0000-0000-0000-000000000001']::uuid[])), false, 'post comum não é alerta');

-- Apagar o perfil do autor apaga os posts dele e, em cascata, os avisos.
delete from public.profiles where id = 'ac100000-0000-0000-0000-000000000001';
select is(
  (select count(*) from public.notifications where type = 'community_alert' and entity_id = 'ac300000-0000-0000-0000-000000000003')::int,
  0, 'apagar o perfil do autor apaga os avisos do alerta');

select * from finish();
rollback;
