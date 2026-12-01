-- Tags de usuário, dadas só pelo super admin na tela de gerenciamento.
-- Lista fixa num enum: uma tag nova no futuro é só um valor a mais.
--   yourkurt: pessoas oficiais do projeto; também é a permissão para postar na
--             comunidade oficial (policies da parte 3 usam has_profile_tag).
--   dev:      já entra no enum, mas o Dev continua em is_test_account até a
--             parte 2 das comunidades mover a tag para cá.

create type public.profile_tag as enum ('dev', 'yourkurt');

alter table public.profiles
  add column if not exists tags public.profile_tag[] not null default '{}';

-- Leitura liberada para quem está logado, como is_test_account. A coluna NÃO
-- entra em nenhum grant de update: ninguém se marca pelo cliente (erro 42501).
grant select (tags) on public.profiles to authenticated;

-- ===========================================================================
-- 1. Escrita: só o super admin, pela função
-- ===========================================================================
-- Security definer: roda como dono da tabela, então o grant de coluna não a
-- afeta. Idempotente: ligar uma tag que já existe ou desligar uma ausente
-- não muda nada (mas a chamada fica na auditoria, como set_user_test_account).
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

  -- O Dev ainda vive em is_test_account (set_user_test_account).
  if p_tag is null or p_enabled is null or p_tag = 'dev' then
    raise exception 'invalid_value' using errcode = '22023';
  end if;

  update public.profiles
  set tags = case
    when p_enabled then array(
      select distinct t from unnest(tags || p_tag) as t order by t
    )
    else array_remove(tags, p_tag)
  end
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
-- 2. Consulta para as policies (parte 3: postar na comunidade oficial)
-- ===========================================================================
-- Security definer para não depender da RLS de profiles dentro de policies.
create or replace function public.has_profile_tag(
  p_user_id uuid,
  p_tag public.profile_tag
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select p_tag = any(p.tags)
    from public.profiles p
    where p.id = p_user_id
  ), false);
$$;

revoke execute on function public.has_profile_tag(uuid, public.profile_tag) from public, anon;
grant execute on function public.has_profile_tag(uuid, public.profile_tag) to authenticated;

-- ===========================================================================
-- 3. Leituras que exibem os selos passam a devolver as tags
-- ===========================================================================
-- O tipo de retorno muda, então as funções são recriadas. O resto fica
-- idêntico à definição mais recente de cada uma, com os mesmos revoke/grant.

-- De 20261127120400_test_account_tag.sql.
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
    p.is_test_account,
    p.tags
  from public.profiles p
  where public.is_current_user_super_admin()
  order by p.created_at desc;
$$;

revoke execute on function public.list_manageable_users() from public, anon;
grant execute on function public.list_manageable_users() to authenticated;

-- De 20261128120200_search_filters.sql.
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
    select pr.id, pr.name, pr.username, pr.avatar_url, pr.is_test_account, pr.tags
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

-- De 20261201120100_comment_media_and_likes.sql. O marcador de comentário
-- apagado continua com autor nulo (author_tags nulo também).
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
    p.is_test_account,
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
