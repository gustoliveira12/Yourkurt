-- Comunidades, parte 3: aviso de Alerta para todos os perfis e o card com
-- is_alert e community.is_official.

-- Aviso de Alerta: um único insert ... select, sem laço. SECURITY DEFINER
-- porque a RLS de notifications só deixa o service_role inserir. Vai para todo
-- perfil (inclusive quem saiu da oficial), menos o autor. post_id (FK com cascade)
-- faz apagar o post apagar os avisos. Não passa por
-- wants_notification: Alerta não tem preferência.
create or replace function public.notify_community_alert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notifications (user_id, actor_id, type, entity_type, entity_id, post_id)
  select p.id, new.user_id, 'community_alert', 'post', new.id, new.id
  from public.profiles p
  where p.id <> new.user_id;
  return new;
end;
$$;

revoke all on function public.notify_community_alert() from public, anon, authenticated;

create trigger posts_notify_community_alert
after insert on public.posts
for each row when (new.is_alert)
execute function public.notify_community_alert();

-- Quem apaga a conta leva os próprios Alertas: sem isto, o actor_id virar nulo
-- (FK on delete set null) falha porque o post já saiu pela cascata do perfil.
create or replace function public.cleanup_actor_alert_notifications()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.notifications
  where actor_id = old.id and type = 'community_alert';
  return old;
end;
$$;

revoke all on function public.cleanup_actor_alert_notifications() from public, anon, authenticated;

create trigger trg_profiles_cleanup_actor_alerts
before delete on public.profiles
for each row execute function public.cleanup_actor_alert_notifications();

create index notifications_actor_alert_idx
  on public.notifications (actor_id)
  where type = 'community_alert';

-- Card: is_alert no fim do tipo. Acrescentar o atributo mantém as funções dos
-- feeds (select c.*) como estão. Só get_post_cards muda: mesma assinatura,
-- grants e corpo da 20261202120100, mais is_alert e community.is_official.
alter type public.post_card add attribute is_alert boolean;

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
