-- GIFs da GIPHY em post_media: só id + tamanho, no máximo 1 por post e sem fotos.
-- Rodar: npx supabase test db
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

create function pg_temp.login(p_id uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
$$;

create function pg_temp.rows_changed(p_sql text) returns integer language plpgsql as $$
declare n integer;
begin
  execute p_sql;
  get diagnostics n = row_count;
  return n;
end;
$$;

insert into auth.users (instance_id, id, aud, role, email, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-000000000000', 'eeeeeeee-0000-0000-0000-000000000001', 'authenticated', 'authenticated', 'ana@gif.local', '{"name":"Ana","username":"ana_g"}'),
  ('00000000-0000-0000-0000-000000000000', 'eeeeeeee-0000-0000-0000-000000000002', 'authenticated', 'authenticated', 'bia@gif.local', '{"name":"Bia","username":"bia_g"}');

-- Posts da Ana: um para GIF, um para imagem, um para o limite, um privado.
insert into public.posts (id, user_id, content, is_public) values
  ('ffffffff-0000-0000-0000-000000000001', 'eeeeeeee-0000-0000-0000-000000000001', 'gif', true),
  ('ffffffff-0000-0000-0000-000000000002', 'eeeeeeee-0000-0000-0000-000000000001', 'foto', true),
  ('ffffffff-0000-0000-0000-000000000003', 'eeeeeeee-0000-0000-0000-000000000001', 'dois gifs', true),
  ('ffffffff-0000-0000-0000-000000000004', 'eeeeeeee-0000-0000-0000-000000000001', 'privado', false);

select pg_temp.login('eeeeeeee-0000-0000-0000-000000000001');
set local role authenticated;

-- 1. GIF válido no post do próprio autor.
select lives_ok(
  $$insert into public.post_media (post_id, media_type, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000001', 'gif', 'xT9IgG50Fb7Mi0prBC', 480, 270)$$,
  'GIF válido é aceito');

-- 2. Id com caracteres fora do padrão (evita montar URL com caminho arbitrário).
select throws_ok(
  $$insert into public.post_media (post_id, media_type, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000002', 'gif', 'abc/../x', 480, 270)$$,
  '23514', null, 'external_id com caractere inválido é recusado');

-- 3. GIF não guarda arquivo no Storage.
select throws_ok(
  $$insert into public.post_media (post_id, media_type, storage_path, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000002', 'gif', 'a/b.gif', 'xT9IgG50Fb7Mi0prBC', 480, 270)$$,
  '23514', null, 'GIF com storage_path é recusado');

-- 4. Imagem precisa de arquivo.
select throws_ok(
  $$insert into public.post_media (post_id, media_type) values ('ffffffff-0000-0000-0000-000000000002', 'image')$$,
  '23514', null, 'imagem sem storage_path é recusada');

-- 5. Tamanho fora do intervalo.
select throws_ok(
  $$insert into public.post_media (post_id, media_type, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000002', 'gif', 'xT9IgG50Fb7Mi0prBC', 0, 270)$$,
  '23514', null, 'GIF com largura 0 é recusado');

-- 5b. GIF sem largura/altura (NULL não pode passar pela check).
select throws_ok(
  $$insert into public.post_media (post_id, media_type, external_id)
    values ('ffffffff-0000-0000-0000-000000000002', 'gif', 'xT9IgG50Fb7Mi0prBC')$$,
  '23514', null, 'GIF sem largura e altura é recusado');

-- 5c. GIF sem external_id.
select throws_ok(
  $$insert into public.post_media (post_id, media_type, width, height)
    values ('ffffffff-0000-0000-0000-000000000002', 'gif', 480, 270)$$,
  '23514', null, 'GIF sem external_id é recusado');

-- 6. Segundo GIF no mesmo post.
select throws_ok(
  $$insert into public.post_media (post_id, media_type, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000001', 'gif', 'l0HlBO7eyXzSZkJri', 480, 270)$$,
  'P0001', 'gif_limit', 'segundo GIF no post é recusado');

-- 7. GIF num post que já tem imagem.
insert into public.post_media (post_id, media_type, storage_path)
values ('ffffffff-0000-0000-0000-000000000002', 'image', 'eeeeeeee-0000-0000-0000-000000000001/a.webp');
select throws_ok(
  $$insert into public.post_media (post_id, media_type, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000002', 'gif', 'xT9IgG50Fb7Mi0prBC', 480, 270)$$,
  'P0001', 'gif_with_images', 'GIF em post com imagem é recusado');

-- 8. Imagem num post que já tem GIF.
select throws_ok(
  $$insert into public.post_media (post_id, media_type, storage_path)
    values ('ffffffff-0000-0000-0000-000000000001', 'image', 'eeeeeeee-0000-0000-0000-000000000001/b.webp')$$,
  'P0001', 'gif_with_images', 'imagem em post com GIF é recusada');

-- 9. Outro usuário não insere mídia no post da Ana.
reset role;
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000002');
set local role authenticated;
select throws_ok(
  $$insert into public.post_media (post_id, media_type, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000003', 'gif', 'xT9IgG50Fb7Mi0prBC', 480, 270)$$,
  '42501', null, 'outro usuário não insere GIF no post alheio');

-- 10. Post privado: o GIF só aparece para a autora.
reset role;
insert into public.post_media (post_id, media_type, external_id, width, height)
values ('ffffffff-0000-0000-0000-000000000004', 'gif', 'xT9IgG50Fb7Mi0prBC', 480, 270);
set local role authenticated;
select is(
  (select count(*)::int from public.post_media where post_id = 'ffffffff-0000-0000-0000-000000000004'),
  0, 'quem não vê o post não vê o GIF');

-- 11. Já o GIF do post público é visível.
select is(
  (select count(*)::int from public.post_media where post_id = 'ffffffff-0000-0000-0000-000000000001'),
  1, 'o GIF do post público é visível');

-- 12. Post privado alheio: erro é o da RLS, sem vazar GIF/fotos do post.
--     (Bia ainda é o usuário atual; o post 4 já tem GIF da Ana.)
select throws_ok(
  $$insert into public.post_media (post_id, media_type, external_id, width, height)
    values ('ffffffff-0000-0000-0000-000000000004', 'gif', 'l0HlBO7eyXzSZkJri', 480, 270)$$,
  '42501', null, 'post privado alheio dá 42501 e não gif_limit');
select throws_ok(
  $$insert into public.post_media (post_id, media_type, storage_path)
    values ('ffffffff-0000-0000-0000-000000000004', 'image', 'eeeeeeee-0000-0000-0000-000000000002/x.webp')$$,
  '42501', null, 'imagem em post privado alheio dá 42501 e não gif_with_images');

-- 14. A exportação LGPD inclui o GIF e as imagens com o tipo.
reset role;
select pg_temp.login('eeeeeeee-0000-0000-0000-000000000001');
set local role authenticated;
select is(
  (select p->'media' from jsonb_array_elements(public.export_my_data()->'posts') p
   where p->>'id' = 'ffffffff-0000-0000-0000-000000000001'),
  '[{"type": "gif", "external_id": "xT9IgG50Fb7Mi0prBC"}]'::jsonb,
  'GIF aparece na exportação dos dados');

select * from finish();
rollback;
