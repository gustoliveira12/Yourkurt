-- Comentários como resultado da busca (como as respostas na busca do Twitter) e
-- "Assuntos do momento" contando publicações (posts + comentários).

-- Busca de texto nos comentários usa o mesmo índice funcional dos posts.
create index if not exists comments_content_fts_idx on public.comments
  using gin (to_tsvector('portuguese', public.immutable_unaccent(content)));

-- Mistura posts e comentários. Mesmas regras de search_posts (200 caracteres, mínimo
-- de 2, "#tag" pelo primeiro token, websearch_to_tsquery, invalid_filter, offset 0..500,
-- cursor (created_at, id) em 'recent', p_now como âncora do 'top'). Um comentário que
-- combina vira item próprio e o post dele só aparece se ele mesmo combinar. A
-- visibilidade vem da RLS de quem pergunta (security invoker): o comentário só é
-- visível quando o post dele é visível. Comentário não tem imagem: some com p_media_only.
-- Pontuação 'top' do comentário: 1 / (1 + horas / 24) ^ 1,2 (sem curtidas).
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
            (1 + p.likes_count + 2 * (select count(*) from public.comments c where c.post_id = p.id))::float8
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
            (1 + p.likes_count + 2 * (select count(*) from public.comments c where c.post_id = p.id))::float8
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

-- Assuntos do momento: posts_count passa a contar publicações distintas (um post e
-- cada comentário contam, cada um uma vez). Só muda a expressão da contagem.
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
