-- Comunidades, parte 3, Task 6: o passo "contrair". Saem do banco as páginas
-- de equipe (substituídas pelas comunidades) e a coluna antiga
-- profiles.is_test_account (o Dev vive em profiles.tags desde a
-- 20261202120000).
--
-- Só roda depois do deploy das partes 2 e 3: o frontend no ar já não lê
-- team_pages, team_memberships, author_team_page_id, is_test_account nem
-- author_is_test, nem chama set_user_test_account. Em produção não há linhas
-- nas tabelas de equipe nem post com author_team_page_id.
--
-- Cada função e policy abaixo é a definição mais recente, só sem os trechos de
-- equipe ou de is_test_account. Assinaturas e grants seguem iguais; onde o
-- retorno muda (list_manageable_users, search_profiles, get_post_comments), a
-- função é apagada e criada de novo, com os mesmos grants.
--
-- Junto vai um ajuste em can_manage_community_files: o caminho de dono não
-- vale na comunidade oficial, como na policy communities_update_owner.

-- ===========================================================================
-- 1. Policies de posts sem as cláusulas de página de equipe
-- ===========================================================================

-- De 20261203120000_official_community.sql, sem author_team_page_id.
drop policy if exists posts_insert_own on public.posts;
create policy posts_insert_own
  on public.posts
  for insert
  to authenticated
  with check (
    auth.uid() = user_id
    and (
      community_id is null
      or exists (
        select 1
        from public.communities c
        where c.id = posts.community_id
          and c.status = 'approved'
          and case
            when c.is_official then public.can_post_in_official(auth.uid())
            else exists (
              select 1
              from public.community_memberships cm
              where cm.community_id = posts.community_id
                and cm.user_id = auth.uid()
            )
          end
      )
    )
  );

-- De 20261127120200_community_posts_and_badges.sql, sem a exceção de post de
-- página de equipe: fora de comunidade, vale só a visibilidade do perfil.
drop policy if exists "posts_select_visible" on public.posts;
create policy "posts_select_visible"
  on public.posts for select
  to authenticated
  using (
    case
      when community_id is not null then
        exists (
          select 1 from public.communities c
          where c.id = posts.community_id and c.status = 'approved'
        )
        or public.is_current_user_admin()
      else
        (is_public = true or user_id = auth.uid())
        and public.can_view_profile(user_id)
    end
  );

-- ===========================================================================
-- 2. Páginas de equipe: coluna em posts, tabelas (com policies, gatilhos e
--    índices) e funções
-- ===========================================================================

-- O card de post perde o campo; get_post_cards é refeita na seção 4.
alter type public.post_card drop attribute author_team_page_id;

-- Leva junto a chave estrangeira para team_pages.
alter table public.posts drop column author_team_page_id;

-- set_team_member_permissions devolve linhas de team_memberships, então sai
-- antes da tabela. is_current_user_team_manager (usada nas policies de
-- equipe) e as funções de gatilho saem depois, quando as policies e os
-- gatilhos já foram apagados junto das tabelas.
drop function public.set_team_member_permissions(uuid, uuid, boolean, text);

drop table public.team_memberships;
drop table public.team_pages;

drop function public.is_current_user_team_manager(uuid);
drop function public.prevent_team_membership_identity_change();
drop function public.prevent_team_owner_role_change();
drop function public.prevent_team_page_identity_change();
drop function public.prevent_team_pages_created_by_update();

-- ===========================================================================
-- 3. is_test_account: função e coluna
-- ===========================================================================
drop function public.set_user_test_account(uuid, boolean);

alter table public.profiles drop column is_test_account;

-- ===========================================================================
-- 4. Funções com a mesma assinatura, sem os trechos antigos
-- ===========================================================================

-- De 20261127120000_communities_core.sql, sem a checagem de páginas de equipe.
-- Comunidades não bloqueiam: a posse passa para outro membro ou a comunidade
-- fica sem dono (transfer_community_ownership).
create or replace function public.check_my_account_deletable()
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'not_authenticated';
  end if;

  if public.is_current_user_super_admin() then
    raise exception 'super_admin_cannot_delete';
  end if;
end;
$$;

revoke all on function public.check_my_account_deletable() from public, anon;
grant execute on function public.check_my_account_deletable() to authenticated;

-- De 20261201120100_comment_media_and_likes.sql, sem author_team_page_id nos
-- posts e sem a seção team_memberships.
create or replace function public.export_my_data()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'exported_at', now(),
    'profile', (
      select to_jsonb(p) - 'is_admin' - 'is_super_admin'
      from public.profiles p where p.id = auth.uid()
    ),
    'posts', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', po.id,
        'content', po.content,
        'created_at', po.created_at,
        'community_id', po.community_id,
        'media', (
          select coalesce(jsonb_agg(
            case when pm.media_type = 'gif'
              then jsonb_build_object('type', 'gif', 'external_id', pm.external_id)
              else jsonb_build_object('type', pm.media_type, 'storage_path', pm.storage_path)
            end order by pm.position_index), '[]'::jsonb)
          from public.post_media pm where pm.post_id = po.id
        )
      ) order by po.created_at)
      from public.posts po where po.user_id = auth.uid()
    ), '[]'::jsonb),
    'comments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'post_id', c.post_id, 'parent_id', c.parent_id,
        'content', c.content, 'created_at', c.created_at,
        'media', (
          select coalesce(jsonb_agg(
            case when cm.media_type = 'gif'
              then jsonb_build_object('type', 'gif', 'external_id', cm.external_id)
              else jsonb_build_object('type', cm.media_type, 'storage_path', cm.storage_path)
            end order by cm.position_index), '[]'::jsonb)
          from public.comment_media cm where cm.comment_id = c.id
        )
      ) order by c.created_at)
      from public.comments c where c.user_id = auth.uid()
    ), '[]'::jsonb),
    'comment_reactions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'comment_id', cr.comment_id, 'created_at', cr.created_at
      ) order by cr.created_at)
      from public.comment_reactions cr where cr.user_id = auth.uid()
    ), '[]'::jsonb),
    'reactions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'post_id', r.post_id, 'type', r.type, 'created_at', r.created_at
      ) order by r.created_at)
      from public.reactions r where r.user_id = auth.uid()
    ), '[]'::jsonb),
    'following', coalesce((
      select jsonb_agg(jsonb_build_object(
        'username', p.username, 'status', f.status, 'created_at', f.created_at
      ) order by f.created_at)
      from public.follows f join public.profiles p on p.id = f.following_id
      where f.follower_id = auth.uid()
    ), '[]'::jsonb),
    'followers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'username', p.username, 'status', f.status, 'created_at', f.created_at
      ) order by f.created_at)
      from public.follows f join public.profiles p on p.id = f.follower_id
      where f.following_id = auth.uid()
    ), '[]'::jsonb),
    'notifications', coalesce((
      select jsonb_agg(jsonb_build_object(
        'type', n.type, 'created_at', n.created_at, 'read_at', n.read_at
      ) order by n.created_at)
      from public.notifications n where n.user_id = auth.uid()
    ), '[]'::jsonb),
    'notification_preferences', (
      select to_jsonb(np) from public.get_my_notification_preferences() np
    ),
    'community_memberships', coalesce((
      select jsonb_agg(jsonb_build_object(
        'community', c.name, 'role', cm.role, 'joined_at', cm.joined_at
      ))
      from public.community_memberships cm join public.communities c on c.id = cm.community_id
      where cm.user_id = auth.uid()
    ), '[]'::jsonb)
  )
  where auth.uid() is not null;
$$;

revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;

-- De 20261130120000_trending_team_posts.sql, sem a exceção de post de página
-- de equipe: fora de comunidade, conta só post público de perfil público.
create or replace function public.get_trending_hashtags(p_limit int default 10)
returns table (tag text, display text, posts_count bigint)
language sql
stable
security definer
set search_path = public
as $$
  with visible as (
    select ph.tag, ph.display, ph.post_id, ph.comment_id, ph.created_at
    from public.post_hashtags ph
    join public.posts p on p.id = ph.post_id
    left join public.communities c on c.id = p.community_id
    left join public.profiles pr on pr.id = p.user_id
    where ph.created_at >= now() - interval '7 days'
      and (
        (p.community_id is not null and c.status = 'approved')
        or (
          p.community_id is null
          and p.is_public
          and pr.profile_visibility = 'public'
        )
      )
  ),
  janela as (
    select case
      when (select count(distinct v.tag) from visible v
            where v.created_at >= now() - interval '24 hours') < 5
        then now() - interval '7 days'
      else now() - interval '24 hours'
    end as desde
  )
  select
    v.tag,
    (array_agg(v.display order by v.created_at desc))[1] as display,
    count(distinct coalesce(v.comment_id, v.post_id)) as posts_count
  from visible v, janela j
  where v.created_at >= j.desde
  group by v.tag
  order by posts_count desc, max(v.created_at) desc, v.tag
  limit least(greatest(coalesce(p_limit, 10), 1), 50);
$$;

revoke all on function public.get_trending_hashtags(int) from public, anon;
grant execute on function public.get_trending_hashtags(int) to authenticated;

-- De 20261202120000_dev_tag_in_tags.sql, sem o espelho do Dev em
-- is_test_account.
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

-- De 20261203120100_community_alerts.sql, sem author_team_page_id. Os feeds
-- (select c.* de get_post_cards) seguem como estão.
create or replace function public.get_post_cards(
  p_ids uuid[],
  p_sort_keys timestamptz[] default null
)
returns setof public.post_card
language sql
stable
set search_path = public
as $$
  with base as (
    select p.*, i.ord
    from unnest(p_ids) with ordinality as i(id, ord)
    join public.posts p on p.id = i.id
    where public.assert_post_cards_ids(p_ids)
  ),
  -- Etiquetas numa chamada só, com os pares dos posts de comunidade.
  badges as (
    select gb.community_id, gb.user_id, gb.badge
    from public.get_community_badges(
      (select array_agg(distinct b.community_id) from base b where b.community_id is not null),
      (select array_agg(distinct b.user_id) from base b where b.community_id is not null)
    ) gb
  )
  select
    p.id,
    p.user_id,
    p.community_id,
    p.content,
    p.created_at,
    coalesce(p_sort_keys[p.ord], p.created_at),
    p.likes_count,
    p.comments_count,
    (select count(*)::int from public.reactions r
      where r.post_id = p.id and r.type = 'repost'),
    exists (select 1 from public.reactions r
      where r.post_id = p.id and r.user_id = (select auth.uid()) and r.type = 'like'),
    jsonb_build_object(
      'name', pr.name,
      'username', pr.username,
      'avatar_url', pr.avatar_url,
      'tags', to_jsonb(coalesce(pr.tags, '{}'::public.profile_tag[]))
    ),
    case when cm.id is null then null
      else jsonb_build_object('name', cm.name, 'slug', cm.slug, 'is_official', cm.is_official) end,
    b.badge,
    coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', pm.id,
        'post_id', pm.post_id,
        'storage_path', pm.storage_path,
        'media_type', pm.media_type,
        'external_id', pm.external_id,
        'width', pm.width,
        'height', pm.height,
        'created_at', pm.created_at
      ) order by pm.created_at, pm.id)
      from public.post_media pm
      where pm.post_id = p.id
    ), '[]'::jsonb),
    p.is_alert
  from base p
  left join public.profiles pr on pr.id = p.user_id
  left join public.communities cm on cm.id = p.community_id
  left join badges b on b.community_id = p.community_id and b.user_id = p.user_id
  order by p.ord;
$$;

revoke execute on function public.get_post_cards(uuid[], timestamptz[]) from public, anon;
grant execute on function public.get_post_cards(uuid[], timestamptz[]) to authenticated;

-- ===========================================================================
-- 5. Funções cujo retorno perde o campo antigo (apagar e criar de novo)
-- ===========================================================================

-- De 20261202120000_dev_tag_in_tags.sql, sem is_test_account.
drop function public.list_manageable_users();

create function public.list_manageable_users()
returns table (
  id uuid,
  email text,
  name text,
  username text,
  is_admin boolean,
  is_super_admin boolean,
  created_at timestamptz,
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
    p.tags
  from public.profiles p
  where public.is_current_user_super_admin()
  order by p.created_at desc;
$$;

revoke execute on function public.list_manageable_users() from public, anon;
grant execute on function public.list_manageable_users() to authenticated;

-- De 20261202120000_dev_tag_in_tags.sql, sem is_test_account.
drop function public.search_profiles(text, int, text);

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
  tags public.profile_tag[]
)
language plpgsql
stable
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
    select pr.id, pr.name, pr.username, pr.avatar_url, pr.tags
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

-- De 20261202120000_dev_tag_in_tags.sql, sem author_is_test.
drop function public.get_post_comments(uuid);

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
  author_tags public.profile_tag[],
  media jsonb
)
language sql
stable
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
-- 6. Arquivos de comunidade: o dono não gerencia os da oficial
-- ===========================================================================

-- De 20261127120300_storage_community_images_bucket.sql. Como na policy
-- communities_update_owner (dono, não oficial), o caminho de dono não vale na
-- comunidade oficial; o admin segue gerenciando todas, inclusive a oficial.
create or replace function public.can_manage_community_files(p_folder text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  begin
    v_id := p_folder::uuid;
  exception when invalid_text_representation then
    return false;
  end;
  return public.is_current_user_admin()
    or (
      public.is_community_owner(v_id)
      and not exists (
        select 1 from public.communities c
        where c.id = v_id and c.is_official
      )
    );
end;
$$;

revoke all on function public.can_manage_community_files(text) from public, anon;
grant execute on function public.can_manage_community_files(text) to authenticated;
