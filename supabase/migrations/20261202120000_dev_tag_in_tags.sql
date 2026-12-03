-- O Dev passa de profiles.is_test_account para o array profiles.tags; o Dev
-- agora é dado por set_user_tag(..., 'dev', ...).
--
-- Expandir/contrair: esta migration só ACRESCENTA. A coluna is_test_account e
-- set_user_test_account continuam existindo, sincronizadas com tags, porque o
-- frontend em produção ainda lê a coluna (e o campo is_test_account/
-- author_is_test das RPCs) e chama set_user_test_account. O banco pode ser
-- migrado antes do deploy do novo frontend sem quebrar nada.
-- CONTRAIR (parte 3, depois que o novo frontend estiver no ar): remover a
-- coluna, set_user_test_account e os campos is_test_account/author_is_test
-- das RPCs abaixo.

-- ===========================================================================
-- 1. Copia as contas de teste para tags (sem duplicar), e o inverso, para as
--    duas fontes começarem iguais
-- ===========================================================================
update public.profiles
set tags = array(select distinct t from unnest(tags || 'dev'::public.profile_tag) as t order by t)
where is_test_account and not ('dev' = any(tags));

update public.profiles
set is_test_account = true
where 'dev' = any(tags) and not is_test_account;

-- ===========================================================================
-- 2. set_user_tag passa a aceitar o Dev (e, durante a transição, espelha o
--    Dev em is_test_account)
-- ===========================================================================
create or replace function public.set_user_tag(
  p_user_id uuid,
  p_tag public.profile_tag,
  p_enabled boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.is_current_user_super_admin() then
    raise exception 'not_super_admin' using errcode = '42501';
  end if;

  if p_tag is null or p_enabled is null then
    raise exception 'invalid_value' using errcode = '22023';
  end if;

  update public.profiles
  set tags = case
    when p_enabled then array(
      select distinct t from unnest(tags || p_tag) as t order by t
    )
    else array_remove(tags, p_tag)
  end,
  -- Transição: mantém a coluna antiga igual ao Dev em tags (sai na parte 3).
  is_test_account = case when p_tag = 'dev' then p_enabled else is_test_account end
  where id = p_user_id;

  if not found then
    raise exception 'user_not_found' using errcode = 'P0002';
  end if;

  insert into public.admin_audit_logs (actor_id, target_user_id, action, details)
  values (auth.uid(), p_user_id, 'set_tag',
          jsonb_build_object('tag', p_tag, 'enabled', p_enabled));
end;
$$;

revoke execute on function public.set_user_tag(uuid, public.profile_tag, boolean) from public, anon;
grant execute on function public.set_user_tag(uuid, public.profile_tag, boolean) to authenticated;

-- ===========================================================================
-- 3. Leituras: o novo frontend usa só as tags. O campo is_test_account
--    (author_is_test em get_post_comments) continua no retorno para o frontend
--    antigo, mas calculado de tags, sem ler a coluna. Sai na parte 3.
-- ===========================================================================
drop function if exists public.list_manageable_users();

create function public.list_manageable_users()
returns table (
  id uuid,
  email text,
  name text,
  username text,
  is_admin boolean,
  is_super_admin boolean,
  created_at timestamptz,
  is_test_account boolean,
  tags public.profile_tag[]
)
language sql
stable
security definer
set search_path = public
as $$
  select
    p.id,
    p.email,
    p.name,
    p.username,
    p.is_admin,
    p.is_super_admin,
    p.created_at,
    'dev' = any(p.tags),
    p.tags
  from public.profiles p
  where public.is_current_user_super_admin()
  order by p.created_at desc;
$$;

revoke execute on function public.list_manageable_users() from public, anon;
grant execute on function public.list_manageable_users() to authenticated;

-- De 20261201130000_profile_tags.sql, com is_test_account calculado de tags.
drop function if exists public.search_profiles(text, int, text);

create function public.search_profiles(
  p_query text,
  p_limit int default 10,
  p_people text default 'anyone'
)
returns table (
  id uuid,
  name text,
  username text,
  avatar_url text,
  is_test_account boolean,
  tags public.profile_tag[]
)
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_q text := public.immutable_unaccent(lower(left(btrim(coalesce(p_query, '')), 200)));
  v_limit int := least(greatest(coalesce(p_limit, 10), 1), 50);
  v_people text := coalesce(p_people, 'anyone');
  v_like text;
begin
  if v_people not in ('anyone', 'following') then
    raise exception 'invalid_filter' using errcode = '22023';
  end if;
  if char_length(v_q) < 2 then
    return;
  end if;
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  return query
    select pr.id, pr.name, pr.username, pr.avatar_url, 'dev' = any(pr.tags), pr.tags
    from public.profiles pr
    where (public.immutable_unaccent(lower(pr.name)) operator(extensions.%) v_q
        or public.immutable_unaccent(lower(pr.name)) like v_like
        or lower(pr.username) like v_like)
      and (v_people = 'anyone' or pr.id in (
            select f.following_id from public.follows f
            where f.follower_id = auth.uid() and f.status = 'accepted'))
    order by extensions.similarity(public.immutable_unaccent(lower(pr.name)), v_q) desc,
             extensions.similarity(lower(pr.username), v_q) desc, pr.id
    limit v_limit;
end;
$$;

revoke all on function public.search_profiles(text, int, text) from public, anon;
grant execute on function public.search_profiles(text, int, text) to authenticated;

-- De 20261201130000_profile_tags.sql, com author_is_test calculado de tags. O
-- marcador de comentário apagado continua com autor nulo (author_is_test e
-- author_tags nulos também).
drop function if exists public.get_post_comments(uuid);

create function public.get_post_comments(p_post_id uuid)
returns table (
  id uuid,
  parent_id uuid,
  user_id uuid,
  created_at timestamptz,
  deleted boolean,
  content text,
  likes_count integer,
  replies_count integer,
  liked_by_me boolean,
  author_name text,
  author_username text,
  author_avatar_url text,
  author_is_test boolean,
  author_tags public.profile_tag[],
  media jsonb
)
language sql
stable
security invoker
set search_path = public
as $$
  select
    c.id,
    c.parent_id,
    c.user_id,
    c.created_at,
    c.deleted_at is not null,
    c.content,
    c.likes_count,
    c.replies_count,
    exists (
      select 1 from public.comment_reactions r
      where r.comment_id = c.id and r.user_id = auth.uid()
    ),
    p.name,
    p.username,
    p.avatar_url,
    'dev' = any(p.tags),
    p.tags,
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'type', m.media_type,
        'storage_path', m.storage_path,
        'external_id', m.external_id,
        'width', m.width,
        'height', m.height
      ) order by m.position_index, m.created_at)
      from public.comment_media m where m.comment_id = c.id
    ), '[]'::jsonb)
  from public.comments c
  left join public.profiles p on p.id = c.user_id
  where c.post_id = p_post_id
  order by c.created_at, c.id
  limit 1000;
$$;
revoke all on function public.get_post_comments(uuid) from public, anon;
grant execute on function public.get_post_comments(uuid) to authenticated;

-- ===========================================================================
-- 4. set_user_test_account fica durante a transição (o frontend em produção a
--    chama): mesma assinatura, grants e erros, mas agora grava também o Dev em
--    tags. Uma linha de auditoria por chamada, como antes.
--    CONTRAIR na parte 3, depois do novo frontend no ar:
--      drop function public.set_user_test_account(uuid, boolean);
--      alter table public.profiles drop column is_test_account;
--    (e recriar as três leituras acima sem is_test_account/author_is_test).
-- ===========================================================================
create or replace function public.set_user_test_account(
  p_user_id uuid,
  p_is_test boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or not public.is_current_user_super_admin() then
    raise exception 'not_super_admin' using errcode = '42501';
  end if;

  if p_is_test is null then
    raise exception 'invalid_value' using errcode = '22023';
  end if;

  update public.profiles
  set is_test_account = p_is_test,
      tags = case
        when p_is_test then array(
          select distinct t from unnest(tags || 'dev'::public.profile_tag) as t order by t
        )
        else array_remove(tags, 'dev'::public.profile_tag)
      end
  where id = p_user_id;

  if not found then
    raise exception 'user_not_found' using errcode = 'P0002';
  end if;

  insert into public.admin_audit_logs (actor_id, target_user_id, action, details)
  values (auth.uid(), p_user_id, 'set_test_account',
          jsonb_build_object('is_test_account', p_is_test));
end;
$$;

revoke execute on function public.set_user_test_account(uuid, boolean) from public, anon;
grant execute on function public.set_user_test_account(uuid, boolean) to authenticated;
