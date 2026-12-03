-- comments_count em posts (mantido por trigger) e get_post_cards, que monta a
-- linha completa do card de post numa só chamada.

-- 1. Contador de comentários vivos (deleted_at is null), respostas incluídas.
-- Sem grant de update para o cliente: só o trigger escreve.
alter table public.posts
  add column comments_count integer not null default 0;

update public.posts p
set comments_count = c.total
from (
  select post_id, count(*)::int as total
  from public.comments
  where deleted_at is null
  group by post_id
) c
where c.post_id = p.id;

create or replace function public.sync_post_comments_count()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    if new.deleted_at is null then
      update public.posts set comments_count = comments_count + 1 where id = new.post_id;
    end if;
  elsif tg_op = 'DELETE' then
    -- Marcador apagado já saiu da conta. Quando o post some, o update não
    -- acha linha e não faz nada.
    if old.deleted_at is null then
      update public.posts set comments_count = greatest(comments_count - 1, 0) where id = old.post_id;
    end if;
  elsif old.deleted_at is null and new.deleted_at is not null then
    update public.posts set comments_count = greatest(comments_count - 1, 0) where id = new.post_id;
  elsif old.deleted_at is not null and new.deleted_at is null then
    update public.posts set comments_count = comments_count + 1 where id = new.post_id;
  end if;
  return null;
end;
$$;

revoke all on function public.sync_post_comments_count() from public, anon, authenticated;

drop trigger if exists comments_count_sync_insert on public.comments;
drop trigger if exists comments_count_sync_delete on public.comments;
drop trigger if exists comments_count_sync_update on public.comments;

create trigger comments_count_sync_insert
after insert on public.comments
for each row execute function public.sync_post_comments_count();

create trigger comments_count_sync_delete
after delete on public.comments
for each row execute function public.sync_post_comments_count();

create trigger comments_count_sync_update
after update of deleted_at on public.comments
for each row when (old.deleted_at is distinct from new.deleted_at)
execute function public.sync_post_comments_count();

-- 2. Linha do card.
create type public.post_card as (
  id uuid,
  user_id uuid,
  author_team_page_id uuid,
  community_id uuid,
  content text,
  created_at timestamptz,
  sort_key timestamptz,
  likes_count int,
  comments_count int,
  reposts_count int,
  liked_by_me boolean,
  author jsonb,
  community jsonb,
  author_badge text,
  media jsonb
);

-- Limite de ids por chamada. A função do card é sql puro, então o erro sai
-- por este auxiliar, usado num filtro que roda uma vez por consulta.
create or replace function public.assert_post_cards_ids(p_ids uuid[])
returns boolean
language plpgsql
stable
set search_path = public
as $$
begin
  if cardinality(p_ids) > 50 or array_ndims(p_ids) > 1 then
    raise exception 'too_many_ids';
  end if;
  return true;
end;
$$;

revoke execute on function public.assert_post_cards_ids(uuid[]) from public, anon;
grant execute on function public.assert_post_cards_ids(uuid[]) to authenticated;

-- Security invoker: a RLS de posts, profiles, communities, reactions e
-- post_media vale como em qualquer select; ids que a pessoa não pode ver somem
-- sem erro. A ordem de p_ids é mantida. p_sort_keys[i] (se vier) vira o
-- sort_key do id i; sem isso, vale o created_at. As etiquetas saem de uma só
-- chamada de get_community_badges com os pares dos posts de comunidade (uma
-- chamada por linha custava metade do tempo da função).
create or replace function public.get_post_cards(
  p_ids uuid[],
  p_sort_keys timestamptz[] default null
)
returns setof public.post_card
language sql
stable
security invoker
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
    p.author_team_page_id,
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
      else jsonb_build_object('name', cm.name, 'slug', cm.slug) end,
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
    ), '[]'::jsonb)
  from base p
  left join public.profiles pr on pr.id = p.user_id
  left join public.communities cm on cm.id = p.community_id
  left join badges b on b.community_id = p.community_id and b.user_id = p.user_id
  order by p.ord;
$$;

revoke execute on function public.get_post_cards(uuid[], timestamptz[]) from public, anon;
grant execute on function public.get_post_cards(uuid[], timestamptz[]) to authenticated;
