-- Fotos, GIFs e curtidas nos comentários, leitura da árvore em uma chamada e
-- exportação dos dados novos.

-- ===========================================================================
-- 1. Mídia do comentário (mesmas regras de post_media)
-- ===========================================================================
create table public.comment_media (
  id uuid primary key default gen_random_uuid(),
  comment_id uuid not null references public.comments (id) on delete cascade,
  position_index integer not null default 0,
  media_type text not null check (media_type in ('image', 'gif')),
  storage_path text,
  external_id text,
  width integer,
  height integer,
  created_at timestamptz not null default now(),
  -- Mesma regra por tipo de post_media_kind_check (20261128120400); os
  -- "is not null" são necessários porque NULL numa check não reprova.
  constraint comment_media_kind_check check (
    (media_type = 'image'
      and storage_path is not null
      and char_length(storage_path) between 1 and 512
      and external_id is null
      and width is null
      and height is null)
    or
    (media_type = 'gif'
      and storage_path is null
      and external_id is not null
      and width is not null
      and height is not null
      and external_id ~ '^[A-Za-z0-9]{5,64}$'
      and width between 1 and 4000
      and height between 1 and 4000)
  )
);

create index comment_media_comment_id_idx on public.comment_media (comment_id);

alter table public.comment_media enable row level security;

revoke all on table public.comment_media from public, anon, authenticated;
grant select, delete on public.comment_media to authenticated;
grant insert (comment_id, position_index, media_type, storage_path, external_id, width, height)
  on public.comment_media to authenticated;

-- A subconsulta em comments já passa pela RLS do comentário (e, por ela, a do post).
create policy comment_media_select on public.comment_media
for select to authenticated
using (exists (select 1 from public.comments c where c.id = comment_media.comment_id));

-- Só o autor anexa, e não a um marcador (que não tem autor).
create policy comment_media_insert_owner on public.comment_media
for insert to authenticated
with check (exists (
  select 1 from public.comments c
  where c.id = comment_media.comment_id
    and c.user_id = auth.uid()
    and c.deleted_at is null
)
-- Foto só na pasta de quem envia (<uid>/...): a exclusão de conta apaga essa pasta.
and (media_type <> 'image' or storage_path like auth.uid()::text || '/%'));

create policy comment_media_delete_owner on public.comment_media
for delete to authenticated
using (exists (
  select 1 from public.comments c
  where c.id = comment_media.comment_id and c.user_id = auth.uid()
));

-- Até 4 fotos ou 1 GIF por comentário, nunca os dois. Security definer para
-- enxergar toda a mídia do comentário, e não só a que a RLS deixa ver.
create function public.enforce_comment_media_rules()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- O trigger roda antes do WITH CHECK da RLS. Em comentário alheio (ou
  -- marcador), deixa passar para a RLS recusar (42501): o erro não revela o
  -- que o comentário tem e ninguém trava a linha de outra pessoa.
  -- ATENÇÃO: depende de comment_media_insert_owner continuar só para o autor.
  if auth.uid() is not null and not exists (
    select 1 from public.comments where id = new.comment_id and user_id = auth.uid()
  ) then
    return new;
  end if;

  -- Serializa envios simultâneos no mesmo comentário.
  perform 1 from public.comments where id = new.comment_id for no key update;

  -- "id <> new.id" evita contar a própria linha num update.
  if new.media_type = 'gif' then
    if exists (select 1 from public.comment_media
               where comment_id = new.comment_id and media_type = 'gif' and id <> new.id) then
      raise exception 'gif_limit';
    end if;
    if exists (select 1 from public.comment_media
               where comment_id = new.comment_id and id <> new.id) then
      raise exception 'gif_with_images';
    end if;
  else
    if exists (select 1 from public.comment_media
               where comment_id = new.comment_id and media_type = 'gif' and id <> new.id) then
      raise exception 'gif_with_images';
    end if;
    if (select count(*) from public.comment_media
        where comment_id = new.comment_id and media_type = 'image' and id <> new.id) >= 4 then
      raise exception 'image_limit';
    end if;
  end if;

  return new;
end;
$$;
revoke all on function public.enforce_comment_media_rules() from public, anon, authenticated;

create trigger comment_media_rules
before insert or update of media_type, comment_id, storage_path, external_id on public.comment_media
for each row execute function public.enforce_comment_media_rules();

-- ===========================================================================
-- 2. Curtidas de comentário
-- ===========================================================================
-- Chave própria (id) e unicidade à parte, como em public.reactions: uma chave
-- composta só com FKs para comments e profiles faria o PostgREST tratar a tabela
-- como junção N:N e todo embed comments -> profiles(...) viraria HTTP 300.
create table public.comment_reactions (
  id uuid primary key default gen_random_uuid(),
  comment_id uuid not null references public.comments (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint comment_reactions_unique_per_user unique (comment_id, user_id)
);

-- A unicidade cobre (comment_id, user_id); este índice atende "curtidas da
-- pessoa" (exportação, exclusão de conta).
create index comment_reactions_user_id_idx on public.comment_reactions (user_id);

alter table public.comment_reactions enable row level security;

revoke all on table public.comment_reactions from public, anon, authenticated;
grant select, delete on public.comment_reactions to authenticated;
grant insert (comment_id, user_id) on public.comment_reactions to authenticated;

create policy comment_reactions_select on public.comment_reactions
for select to authenticated
using (exists (select 1 from public.comments c where c.id = comment_reactions.comment_id));

-- Curtir exige comentário visível e não apagado: marcador não recebe curtida.
create policy comment_reactions_insert_own on public.comment_reactions
for insert to authenticated
with check (
  user_id = auth.uid()
  and exists (
    select 1 from public.comments c
    where c.id = comment_reactions.comment_id and c.deleted_at is null
  )
);

create policy comment_reactions_delete_own on public.comment_reactions
for delete to authenticated
using (user_id = auth.uid());

create or replace function public.bump_comment_likes_count()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    update public.comments set likes_count = likes_count + 1 where id = new.comment_id;
  else
    update public.comments set likes_count = greatest(likes_count - 1, 0) where id = old.comment_id;
  end if;
  return null;
end;
$$;
revoke all on function public.bump_comment_likes_count() from public, anon, authenticated;

create trigger trg_comment_reactions_likes_count
  after insert or delete on public.comment_reactions
  for each row execute function public.bump_comment_likes_count();

-- Aviso de curtida uma vez por pessoa e comentário (como notify_post_like): o
-- aviso fica quando a curtida é desfeita, e curtir de novo não cria outro.
create unique index notifications_comment_like_once_idx
  on public.notifications (user_id, actor_id, entity_id)
  where type = 'comment_like';

create index notifications_comment_like_entity_idx
  on public.notifications (entity_id)
  where type = 'comment_like';

create or replace function public.notify_comment_like()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_author uuid;
  v_post uuid;
begin
  select user_id, post_id into v_author, v_post
  from public.comments where id = new.comment_id;

  if v_author is not null
     and v_author <> new.user_id
     and public.wants_notification(v_author, 'like') then
    insert into public.notifications (user_id, actor_id, type, entity_id, entity_type, post_id)
    values (v_author, new.user_id, 'comment_like', new.comment_id, 'comment', v_post)
    on conflict (user_id, actor_id, entity_id) where type = 'comment_like' do nothing;
  end if;

  return new;
end;
$$;
revoke all on function public.notify_comment_like() from public, anon, authenticated;

create trigger trg_comment_reactions_notify
  after insert on public.comment_reactions
  for each row execute function public.notify_comment_like();

-- Apagar o comentário leva os avisos de resposta e de curtida dele; apagar a
-- conta leva os avisos de curtida que ela deu (o actor_id viraria nulo).
-- Versões anteriores: 20261201120000_comment_threads.sql e
-- 20261113120300_like_notification_once_and_indexes.sql.
create or replace function public.cleanup_post_comment_notification()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.notifications
  where type in ('comment', 'comment_reply', 'comment_like')
    and entity_id = old.id;
  return old;
end;
$$;
revoke all on function public.cleanup_post_comment_notification() from public, anon, authenticated;

create or replace function public.cleanup_actor_activity_notifications()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.notifications
  where actor_id = old.id
    and type in ('like', 'comment', 'comment_like');
  return old;
end;
$$;
revoke all on function public.cleanup_actor_activity_notifications() from public, anon, authenticated;

drop index public.notifications_actor_activity_idx;
create index notifications_actor_activity_idx
  on public.notifications (actor_id)
  where type in ('like', 'comment', 'comment_like');

-- Marcador de comentário apagado: além do que já saía (hashtags e avisos), leva
-- a mídia, as curtidas (contador a zero) e os avisos de curtida. Mesma função
-- de 20261201120000, só com a limpeza nova.
create or replace function public.soft_delete_comment_with_replies()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.posts where id = old.post_id) then
    return old;
  end if;

  -- Marcador que já perdeu todas as respostas está sendo removido por
  -- purge_orphan_deleted_parent.
  if old.deleted_at is not null then
    return old;
  end if;

  if not exists (select 1 from public.comments where parent_id = old.id) then
    return old;
  end if;

  update public.comments
  set content = '', user_id = null, deleted_at = now()
  where id = old.id;

  -- O update de content já refaz as hashtags (comments_sync_hashtags), mas o
  -- delete explícito garante que nenhuma sobra.
  delete from public.post_hashtags where comment_id = old.id;
  delete from public.comment_media where comment_id = old.id;
  delete from public.comment_reactions where comment_id = old.id;
  update public.comments set likes_count = 0 where id = old.id;
  -- Avisos de comentário, resposta e curtida: todos usam entity_id = comentário.
  delete from public.notifications
  where entity_type = 'comment' and entity_id = old.id;

  return null;
end;
$$;
revoke all on function public.soft_delete_comment_with_replies() from public, anon, authenticated;

-- ===========================================================================
-- 3. Leitura da árvore em uma chamada
-- ===========================================================================
-- SECURITY INVOKER: a RLS de comments, comment_media e comment_reactions vale
-- para quem chama. O marcador volta com autor nulo e sem mídia.
create or replace function public.get_post_comments(p_post_id uuid)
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
-- 4. Exportação LGPD
-- ===========================================================================
-- Igual à versão de 20261128120400; mudam só 'comments' (parent_id e mídia) e
-- a chave nova 'comment_reactions'.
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
        'author_team_page_id', po.author_team_page_id,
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
    'team_memberships', coalesce((
      select jsonb_agg(jsonb_build_object(
        'team', t.name, 'role', tm.role, 'can_post', tm.can_post, 'created_at', tm.created_at
      ))
      from public.team_memberships tm join public.team_pages t on t.id = tm.team_page_id
      where tm.user_id = auth.uid()
    ), '[]'::jsonb),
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

-- ===========================================================================
-- 5. Busca: comentário só com mídia e marcador de apagado não aparecem
-- ===========================================================================
-- Igual à versão de 20261128120300; mudam só o filtro do texto do comentário
-- ("[midia]" e apagados) e a contagem de comentários na pontuação 'top'.
create or replace function public.search_feed(
  p_query text,
  p_sort text default 'recent',
  p_people text default 'anyone',
  p_where text default 'anywhere',
  p_media_only boolean default false,
  p_before timestamptz default null,
  p_before_id uuid default null,
  p_offset int default 0,
  p_now timestamptz default null,
  p_limit int default 20
)
returns table (kind text, id uuid, post_id uuid, created_at timestamptz)
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_q text := left(btrim(coalesce(p_query, '')), 200);
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_sort text := coalesce(p_sort, 'recent');
  v_people text := coalesce(p_people, 'anyone');
  v_where text := coalesce(p_where, 'anywhere');
  v_media boolean := coalesce(p_media_only, false);
  v_offset int := case when coalesce(p_sort, 'recent') = 'top'
                       then least(greatest(coalesce(p_offset, 0), 0), 500) else 0 end;
  v_now timestamptz := coalesce(p_now, now());
  v_tag text;
begin
  if v_sort not in ('recent', 'top')
     or v_people not in ('anyone', 'following')
     or v_where not in ('anywhere', 'my_communities') then
    raise exception 'invalid_filter' using errcode = '22023';
  end if;

  if char_length(v_q) < 2 then
    return;
  end if;

  if left(v_q, 1) = '#' then
    v_tag := lower(public.immutable_unaccent(
      substring(normalize(v_q, nfc) from '^#+([[:alpha:]][[:alnum:]_]{1,49})')));
    if v_tag is null or char_length(v_tag) < 2 then
      return;
    end if;
    return query
      select i.kind, i.id, i.post_id, i.created_at
      from (
        select 'post'::text as kind, p.id, p.id as post_id, p.created_at,
          case when v_sort = 'top' then
            (1 + p.likes_count + 2 * (select count(*) from public.comments c where c.post_id = p.id and c.deleted_at is null))::float8
            / power(1 + greatest(extract(epoch from (v_now - p.created_at)), 0) / 3600 / 24, 1.2)
          end as score
        from public.posts p
        where p.id in (select ph.post_id from public.post_hashtags ph
                       where ph.tag = v_tag and ph.comment_id is null)
          and (v_people = 'anyone' or p.user_id in (
                select f.following_id from public.follows f
                where f.follower_id = auth.uid() and f.status = 'accepted'))
          and (v_where = 'anywhere' or p.community_id in (
                select m.community_id from public.community_memberships m
                where m.user_id = auth.uid()))
          and (not v_media or exists (
                select 1 from public.post_media pm
                where pm.post_id = p.id and pm.media_type in ('image', 'gif')))
        union all
        select 'comment'::text, c.id, c.post_id, c.created_at,
          case when v_sort = 'top' then
            1 / power(1 + greatest(extract(epoch from (v_now - c.created_at)), 0) / 3600 / 24, 1.2)
          end
        from public.comments c
        where not v_media
          and c.deleted_at is null
          and c.id in (select ph.comment_id from public.post_hashtags ph
                       where ph.tag = v_tag and ph.comment_id is not null)
          and (v_people = 'anyone' or c.user_id in (
                select f.following_id from public.follows f
                where f.follower_id = auth.uid() and f.status = 'accepted'))
          and (v_where = 'anywhere' or c.post_id in (
                select p2.id from public.posts p2
                where p2.community_id in (
                  select m.community_id from public.community_memberships m
                  where m.user_id = auth.uid())))
      ) i
      where v_sort <> 'recent' or p_before is null
         or case when p_before_id is null then i.created_at < p_before
                 else (i.created_at, i.id) < (p_before, p_before_id) end
      order by
        case when v_sort = 'top' then i.score end desc nulls last,
        i.created_at desc, i.id desc
      offset v_offset
      limit v_limit;
  else
    return query
      select i.kind, i.id, i.post_id, i.created_at
      from (
        select 'post'::text as kind, p.id, p.id as post_id, p.created_at,
          case when v_sort = 'top' then
            (1 + p.likes_count + 2 * (select count(*) from public.comments c where c.post_id = p.id and c.deleted_at is null))::float8
            / power(1 + greatest(extract(epoch from (v_now - p.created_at)), 0) / 3600 / 24, 1.2)
          end as score
        from public.posts p
        where to_tsvector('portuguese', public.immutable_unaccent(p.content))
              @@ websearch_to_tsquery('portuguese', public.immutable_unaccent(v_q))
          -- Post só com mídia é gravado com o texto "[midia]"; não é conteúdo para achar na busca.
          -- Mesmo valor de MEDIA_PLACEHOLDER em frontend/lib/mediaPlaceholder.ts.
          and p.content <> '[midia]'
          and (v_people = 'anyone' or p.user_id in (
                select f.following_id from public.follows f
                where f.follower_id = auth.uid() and f.status = 'accepted'))
          and (v_where = 'anywhere' or p.community_id in (
                select m.community_id from public.community_memberships m
                where m.user_id = auth.uid()))
          and (not v_media or exists (
                select 1 from public.post_media pm
                where pm.post_id = p.id and pm.media_type in ('image', 'gif')))
        union all
        select 'comment'::text, c.id, c.post_id, c.created_at,
          case when v_sort = 'top' then
            1 / power(1 + greatest(extract(epoch from (v_now - c.created_at)), 0) / 3600 / 24, 1.2)
          end
        from public.comments c
        where not v_media
          -- Comentário só com mídia guarda "[midia]" e o marcador de apagado guarda
          -- texto vazio; nenhum dos dois é conteúdo para achar na busca.
          -- Mesmo valor de MEDIA_PLACEHOLDER em frontend/lib/mediaPlaceholder.ts.
          and c.content <> '[midia]'
          and c.deleted_at is null
          and to_tsvector('portuguese', public.immutable_unaccent(c.content))
              @@ websearch_to_tsquery('portuguese', public.immutable_unaccent(v_q))
          and (v_people = 'anyone' or c.user_id in (
                select f.following_id from public.follows f
                where f.follower_id = auth.uid() and f.status = 'accepted'))
          and (v_where = 'anywhere' or c.post_id in (
                select p2.id from public.posts p2
                where p2.community_id in (
                  select m.community_id from public.community_memberships m
                  where m.user_id = auth.uid())))
      ) i
      where v_sort <> 'recent' or p_before is null
         or case when p_before_id is null then i.created_at < p_before
                 else (i.created_at, i.id) < (p_before, p_before_id) end
      order by
        case when v_sort = 'top' then i.score end desc nulls last,
        i.created_at desc, i.id desc
      offset v_offset
      limit v_limit;
  end if;
end;
$$;

revoke all on function public.search_feed(text, text, text, text, boolean, timestamptz, uuid, int, timestamptz, int) from public, anon;
grant execute on function public.search_feed(text, text, text, text, boolean, timestamptz, uuid, int, timestamptz, int) to authenticated;
