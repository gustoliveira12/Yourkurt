-- Hashtags de posts e comentários, assuntos do momento e a limpeza de privilégios.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(37);

-- Entra como um usuário, como o PostgREST faz com o JWT.
create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

-- 1 a 6: extração (função pura).
select is(
  (select array_agg(tag) from public.extract_hashtags('Ouvindo #Música e #musica, depois #Música_2026')),
  array['musica', 'musica_2026'],
  'extract_hashtags: acha #Música, #musica e #Música_2026, deduplicando pela tag'
);
select is(
  (select display from public.extract_hashtags('#Música #musica') limit 1),
  'Música',
  'extract_hashtags: display é como foi escrito (a primeira ocorrência)'
);
select is(
  (select count(*) from public.extract_hashtags('# #1abc ## a#b site.com/#x #a')),
  0::bigint,
  'extract_hashtags: #, #1abc, ##, a#b, site.com/#x e #a não são hashtag'
);
select is(
  (select array_agg(tag) from public.extract_hashtags('#ab (#cd) "#ef" #gh.')),
  array['ab', 'cd', 'ef', 'gh'],
  'extract_hashtags: aceita 2 caracteres e pontuação em volta'
);
select is(
  (select count(*) from public.extract_hashtags(
    '#t01 #t02 #t03 #t04 #t05 #t06 #t07 #t08 #t09 #t10 #t11 #t12')),
  10::bigint,
  'extract_hashtags: no máximo 10 hashtags'
);
select is(
  (select array_agg(tag order by tag) filter (where tag in ('t10', 't11', 't12'))
   from public.extract_hashtags('#t01 #t02 #t03 #t04 #t05 #t06 #t07 #t08 #t09 #t10 #t11 #t12')),
  array['t10'],
  'extract_hashtags: só as 10 primeiras ficam'
);

select is((select count(*) from public.extract_hashtags('x.com/#ab http://x.com/#frag site.com/#x a/#b')),
  0::bigint, 'extract_hashtags: fragmento de URL (depois de /) não é hashtag');
select is((select array_agg(tag) from public.extract_hashtags('x, #ab (#cd)')),
  array['ab', 'cd'], 'extract_hashtags: vírgula e parêntese antes do # valem');
select is((select array_agg(tag) from public.extract_hashtags('##ab')),
  array['ab'], 'extract_hashtags: ##ab vira ab');
select is((select tag || '|' || display from public.extract_hashtags(normalize('#Música', nfd))),
  'musica|Música', 'extract_hashtags: texto decomposto (NFD) vira a mesma tag, com display em NFC');

-- Usuários: Ana (pública), Bia (privada), Caio (público, de fora), Adm.
insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'eeeeeeee-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ana@test.local', '{"name":"Ana","username":"ana_h"}'),
  ('00000000-0000-0000-0000-000000000000', 'eeeeeeee-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@test.local', '{"name":"Bia","username":"bia_h","profile_visibility":"private"}'),
  ('00000000-0000-0000-0000-000000000000', 'eeeeeeee-0000-0000-0000-000000000003', 'authenticated', 'authenticated', 'caio@test.local', '{"name":"Caio","username":"caio_h"}'),
  ('00000000-0000-0000-0000-000000000000', 'eeeeeeee-0000-0000-0000-000000000004', 'authenticated', 'authenticated', 'adm@test.local', '{"name":"Adm","username":"adm_h"}');
alter table public.profiles disable trigger profiles_privilege_guard;
update public.profiles set is_admin = true where id = 'eeeeeeee-0000-0000-0000-000000000004';
alter table public.profiles enable trigger profiles_privilege_guard;

-- Duas comunidades: uma aprovada pelo admin e uma pendente.
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000004');
insert into public.communities (id, name, slug, theme)
values ('ffffffff-0000-0000-0000-000000000001', 'Aprovada H', 'aprovada-h', 'estudos');
update public.communities set status = 'approved' where id = 'ffffffff-0000-0000-0000-000000000001';
insert into public.communities (id, name, slug, theme)
values ('ffffffff-0000-0000-0000-000000000002', 'Pendente H', 'pendente-h', 'estudos');
select set_config('request.jwt.claims', null, true);

-- 7 a 10: a tabela acompanha o post e o comentário.
insert into public.posts (id, user_id, content)
values ('99999999-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'Olá #teste');
select is((select count(*) from public.post_hashtags where post_id = '99999999-0000-0000-0000-000000000001'),
  1::bigint, 'inserir um post com #teste cria a linha');

update public.posts set content = 'Olá sem tag' where id = '99999999-0000-0000-0000-000000000001';
select is((select count(*) from public.post_hashtags where post_id = '99999999-0000-0000-0000-000000000001'),
  0::bigint, 'editar o post para tirar a hashtag apaga a linha');

update public.posts set content = 'Olá #teste de novo' where id = '99999999-0000-0000-0000-000000000001';
delete from public.posts where id = '99999999-0000-0000-0000-000000000001';
select is((select count(*) from public.post_hashtags where tag = 'teste'),
  0::bigint, 'apagar o post apaga as linhas');

insert into public.posts (id, user_id, content)
values ('99999999-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'Post da Ana #publico1');
insert into public.comments (id, post_id, user_id, content)
values ('88888888-0000-0000-0000-000000000001', '99999999-0000-0000-0000-000000000002',
  'eeeeeeee-0000-0000-0000-000000000003', 'Concordo #teste #publico1');
select is((select count(*) from public.post_hashtags
  where comment_id = '88888888-0000-0000-0000-000000000001' and tag = 'teste'),
  1::bigint, 'comentário com #teste cria linha com comment_id');

-- Posts para os assuntos.
insert into public.posts (id, user_id, content, community_id)
values
  ('99999999-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-000000000001', 'Na comunidade #comunidade1', 'ffffffff-0000-0000-0000-000000000001'),
  ('99999999-0000-0000-0000-000000000004', 'eeeeeeee-0000-0000-0000-000000000001', 'Na pendente #pendente1', 'ffffffff-0000-0000-0000-000000000002');
insert into public.posts (id, user_id, content)
values ('99999999-0000-0000-0000-000000000005', 'eeeeeeee-0000-0000-0000-000000000002', 'Segredo #segredo1');
insert into public.comments (post_id, user_id, content)
values ('99999999-0000-0000-0000-000000000005', 'eeeeeeee-0000-0000-0000-000000000002', 'Comentário #segredo2');

-- 11 a 17: assuntos, vistos por Caio (que não segue a Bia).
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000003');
set local role authenticated;
select ok(exists (select 1 from public.get_trending_hashtags(50) where tag = 'publico1'),
  'assuntos: tag de post público aparece');
select ok(exists (select 1 from public.get_trending_hashtags(50) where tag = 'comunidade1'),
  'assuntos: tag de post de comunidade aprovada aparece');
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'segredo1'),
  'assuntos: tag de post de perfil privado não aparece');
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'pendente1'),
  'assuntos: tag de post de comunidade pendente não aparece');
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'segredo2'),
  'assuntos: tag de comentário em post privado não aparece');
select is((select posts_count from public.get_trending_hashtags(50) where tag = 'publico1'),
  2::bigint, 'contagem: post e comentário com a mesma tag contam 2 publicações');
select is((select posts_count from public.get_trending_hashtags(50) where tag = 'teste'),
  1::bigint, 'contagem: tag só de comentário conta 1 publicação');

-- 18 a 19: acesso direto à tabela segue a visibilidade do post.
select is((select count(*) from public.post_hashtags where tag in ('segredo1', 'segredo2')),
  0::bigint, 'select direto: quem não segue não vê a tag de post privado');
select ok((select count(*) from public.post_hashtags where tag = 'publico1') > 0,
  'select direto: vê a tag de post público');
reset role;

-- 20 a 22: janela. Menos de 5 tags nas últimas 24h abre a janela de 7 dias.
insert into public.posts (user_id, content, created_at)
values
  ('eeeeeeee-0000-0000-0000-000000000001', 'Há três dias #tresdias', now() - interval '3 days'),
  ('eeeeeeee-0000-0000-0000-000000000001', 'Há oito dias #oitodias', now() - interval '8 days');
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000003');
set local role authenticated;
select ok(exists (select 1 from public.get_trending_hashtags(50) where tag = 'tresdias'),
  'janela: com menos de 5 tags em 24h, entra a de 3 dias');
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'oitodias'),
  'janela: a tag de 8 dias não entra');
reset role;

-- Com 5 tags ou mais nas últimas 24h, a janela volta a ser de 24h.
insert into public.posts (user_id, content)
values ('eeeeeeee-0000-0000-0000-000000000001', 'Mais #novo1 #novo2 #novo3 #novo4 #novo5');
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000003');
set local role authenticated;
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'tresdias'),
  'janela: com 5 tags ou mais em 24h, a de 3 dias sai');
reset role;

-- Ordem, display e visibilidade por is_public (já na janela de 24h).
insert into public.posts (user_id, content, created_at)
values
  ('eeeeeeee-0000-0000-0000-000000000001', 'a1 #Ord_a', now() - interval '5 hours'),
  ('eeeeeeee-0000-0000-0000-000000000001', 'a2 #ord_a', now() - interval '4 hours'),
  ('eeeeeeee-0000-0000-0000-000000000001', 'b #ord_b', now() - interval '1 hour'),
  ('eeeeeeee-0000-0000-0000-000000000001', 'c #ord_c', now() - interval '3 hours');
insert into public.posts (user_id, content, is_public)
values ('eeeeeeee-0000-0000-0000-000000000001', 'só seguidores #semipublico', false);
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000003');
set local role authenticated;
select is((select display from public.get_trending_hashtags(50) where tag = 'ord_a'),
  'ord_a', 'assuntos: display é a forma escrita mais recente');
select is(
  (select array_agg(t.tag order by t.n)
   from public.get_trending_hashtags(50) with ordinality as t(tag, display, posts_count, n)
   where t.tag like 'ord\_%'),
  array['ord_a', 'ord_b', 'ord_c'],
  'assuntos: mais posts primeiro, e no empate o uso mais recente'
);
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'semipublico'),
  'assuntos: post com is_public = false de perfil público não aparece');
reset role;

-- Página de equipe: post público da equipe aparece para todos (RLS), mesmo
-- quando o membro que publicou (Bia) tem perfil privado.
insert into public.team_pages (id, name, slug, created_by)
values ('abababab-0000-0000-0000-0000000000aa', 'Equipe H', 'equipe-h', 'eeeeeeee-0000-0000-0000-000000000001');
insert into public.team_memberships (team_page_id, user_id, role, can_post)
values ('abababab-0000-0000-0000-0000000000aa', 'eeeeeeee-0000-0000-0000-000000000002', 'member', true);
insert into public.posts (user_id, author_team_page_id, content, is_public)
values
  ('eeeeeeee-0000-0000-0000-000000000002', 'abababab-0000-0000-0000-0000000000aa', 'Aviso da equipe #equipepublica', true),
  ('eeeeeeee-0000-0000-0000-000000000002', 'abababab-0000-0000-0000-0000000000aa', 'Rascunho da equipe #equipeprivada', false);
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000003');
set local role authenticated;
select ok(exists (select 1 from public.get_trending_hashtags(50) where tag = 'equipepublica'),
  'assuntos: post público de página de equipe conta, mesmo com o membro de perfil privado');
select ok(not exists (select 1 from public.get_trending_hashtags(50) where tag = 'equipeprivada'),
  'assuntos: post de equipe com is_public = false não aparece');
reset role;

-- 23 a 28: privilégios (adendo).
select ok(not has_function_privilege('anon', 'public.is_community_owner(uuid)', 'execute'),
  'anon não executa is_community_owner');
select ok(has_function_privilege('authenticated', 'public.is_community_owner(uuid)', 'execute'),
  'authenticated segue executando is_community_owner');
select ok(not has_function_privilege('anon', 'public.transfer_community_ownership()', 'execute'),
  'anon não executa transfer_community_ownership');
select ok(not has_function_privilege('authenticated', 'public.sync_post_hashtags()', 'execute'),
  'a função de trigger das hashtags não é chamável por RPC');
select ok(not has_function_privilege('authenticated', 'public.delete_unreviewed_communities_of_profile()', 'execute'),
  'a função de trigger de exclusão de conta não é chamável por RPC');
select is(
  (select count(*) from pg_proc
   where proname in ('touch_communities_updated_at', 'prevent_community_membership_hijack')
     and pronamespace = 'public'::regnamespace
     and proconfig @> array['search_path=public']),
  2::bigint, 'as funções de trigger das comunidades têm search_path fixo'
);

select * from finish();
rollback;
