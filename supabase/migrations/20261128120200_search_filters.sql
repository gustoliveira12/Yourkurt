-- Filtros e ordenação "Principais" da busca. Recria as três funções da busca
-- (drop da assinatura antiga) mantendo as regras anteriores: limite de 200
-- caracteres, mínimo de 2, "#tag" pelo primeiro token, websearch_to_tsquery,
-- security invoker (a RLS de quem pergunta decide o que aparece) e execute só
-- para authenticated.

drop function public.search_posts(text, timestamptz, int);
drop function public.search_communities(text, int);
drop function public.search_profiles(text, int);

-- Posts. Filtros:
--   p_sort   'recent' (created_at desc, id desc; cursor por (p_before, p_before_id))
--            ou 'top' (pontuação abaixo; paginação por p_offset, 0..500; p_now fixa
--            o "agora" da pontuação para o offset ficar estável entre as páginas);
--   p_people 'anyone' ou 'following' (autores seguidos com status accepted);
--   p_where  'anywhere' ou 'my_communities' (posts de comunidades em que sou membro);
--   p_media_only: só posts com ao menos uma imagem.
-- Valor desconhecido levanta invalid_filter (22023), mesmo com consulta curta.
create or replace function public.search_posts(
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
returns setof public.posts
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  -- Limita o tamanho: consulta enorme estoura a pilha do websearch_to_tsquery (54001).
  v_q text := left(btrim(coalesce(p_query, '')), 200);
  v_limit int := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_sort text := coalesce(p_sort, 'recent');
  v_people text := coalesce(p_people, 'anyone');
  v_where text := coalesce(p_where, 'anywhere');
  v_media boolean := coalesce(p_media_only, false);
  -- O offset só vale em 'top'; em 'recent' a paginação é pelo cursor.
  v_offset int := case when coalesce(p_sort, 'recent') = 'top'
                       then least(greatest(coalesce(p_offset, 0), 0), 500) else 0 end;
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
    -- Só o primeiro token depois do(s) "#", com a mesma regra de extract_hashtags
    -- ("#Música galera" e "#música!" buscam "musica"). Sem token válido, vazio.
    v_tag := lower(public.immutable_unaccent(
      substring(normalize(v_q, nfc) from '^#+([[:alpha:]][[:alnum:]_]{1,49})')));
    if v_tag is null then
      return;
    end if;
    if char_length(v_tag) < 2 then
      return;
    end if;
    return query
      select p.*
      from public.posts p
      where p.id in (select ph.post_id from public.post_hashtags ph where ph.tag = v_tag)
        and (v_people = 'anyone' or p.user_id in (
              select f.following_id from public.follows f
              where f.follower_id = auth.uid() and f.status = 'accepted'))
        and (v_where = 'anywhere' or p.community_id in (
              select m.community_id from public.community_memberships m
              where m.user_id = auth.uid()))
        and (not v_media or exists (
              select 1 from public.post_media pm
              where pm.post_id = p.id and pm.media_type = 'image'))
        and (v_sort <> 'recent' or p_before is null
             or case when p_before_id is null then p.created_at < p_before
                     else (p.created_at, p.id) < (p_before, p_before_id) end)
      order by
        -- Pontuação "Principais": (1 + curtidas + 2 * comentários) dividida por
        -- (1 + horas desde o post / 24) ^ 1,2. Curtida e comentário puxam para
        -- cima; a idade puxa para baixo, então um post velho perde para um novo
        -- com as mesmas curtidas. Em 'recent' vira null e só valem as datas.
        case when v_sort = 'top' then
          (1 + p.likes_count + 2 * (select count(*) from public.comments c where c.post_id = p.id))::float8
          / power(1 + greatest(extract(epoch from (coalesce(p_now, now()) - p.created_at)), 0) / 3600 / 24, 1.2)
        end desc nulls last,
        p.created_at desc, p.id desc
      offset v_offset
      limit v_limit;
  else
    return query
      select p.*
      from public.posts p
      where to_tsvector('portuguese', public.immutable_unaccent(p.content))
            @@ websearch_to_tsquery('portuguese', public.immutable_unaccent(v_q))
        and (v_people = 'anyone' or p.user_id in (
              select f.following_id from public.follows f
              where f.follower_id = auth.uid() and f.status = 'accepted'))
        and (v_where = 'anywhere' or p.community_id in (
              select m.community_id from public.community_memberships m
              where m.user_id = auth.uid()))
        and (not v_media or exists (
              select 1 from public.post_media pm
              where pm.post_id = p.id and pm.media_type = 'image'))
        and (v_sort <> 'recent' or p_before is null
             or case when p_before_id is null then p.created_at < p_before
                     else (p.created_at, p.id) < (p_before, p_before_id) end)
      order by
        case when v_sort = 'top' then
          (1 + p.likes_count + 2 * (select count(*) from public.comments c where c.post_id = p.id))::float8
          / power(1 + greatest(extract(epoch from (coalesce(p_now, now()) - p.created_at)), 0) / 3600 / 24, 1.2)
        end desc nulls last,
        p.created_at desc, p.id desc
      offset v_offset
      limit v_limit;
  end if;
end;
$$;

-- Comunidades aprovadas, por nome (sem acento) ou slug. A comunidade pendente
-- não aparece nem para o criador aqui. 'my_communities' limita às de que sou membro.
create or replace function public.search_communities(
  p_query text,
  p_limit int default 10,
  p_where text default 'anywhere'
)
returns setof public.communities
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_q text := public.immutable_unaccent(lower(left(btrim(coalesce(p_query, '')), 200)));
  v_limit int := least(greatest(coalesce(p_limit, 10), 1), 50);
  v_where text := coalesce(p_where, 'anywhere');
  -- % e _ digitados pela pessoa não podem virar curinga do like.
  v_like text;
begin
  if v_where not in ('anywhere', 'my_communities') then
    raise exception 'invalid_filter' using errcode = '22023';
  end if;
  if char_length(v_q) < 2 then
    return;
  end if;
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  return query
    select c.*
    from public.communities c
    where c.status = 'approved'
      and (
        public.immutable_unaccent(lower(c.name)) operator(extensions.%) v_q
        or public.immutable_unaccent(lower(c.name)) like v_like
        or c.slug ilike v_like
      )
      and (v_where = 'anywhere' or c.id in (
            select m.community_id from public.community_memberships m
            where m.user_id = auth.uid()))
    order by extensions.similarity(public.immutable_unaccent(lower(c.name)), v_q) desc,
             c.members_count desc, c.id
    limit v_limit;
end;
$$;

-- Perfis por nome (sem acento) ou username. Só as colunas com grant de select
-- para authenticated em profiles. 'following' limita a quem sigo (accepted).
create or replace function public.search_profiles(
  p_query text,
  p_limit int default 10,
  p_people text default 'anyone'
)
returns table (id uuid, name text, username text, avatar_url text, is_test_account boolean)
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
    select pr.id, pr.name, pr.username, pr.avatar_url, pr.is_test_account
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

revoke all on function public.search_posts(text, text, text, text, boolean, timestamptz, uuid, int, timestamptz, int) from public, anon;
revoke all on function public.search_communities(text, int, text) from public, anon;
revoke all on function public.search_profiles(text, int, text) from public, anon;
grant execute on function public.search_posts(text, text, text, text, boolean, timestamptz, uuid, int, timestamptz, int) to authenticated;
grant execute on function public.search_communities(text, int, text) to authenticated;
grant execute on function public.search_profiles(text, int, text) to authenticated;
