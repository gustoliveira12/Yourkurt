-- Busca de posts (texto e hashtag), comunidades e perfis.
-- As três funções são security invoker de propósito: a RLS de quem pergunta
-- decide o que aparece (post de perfil privado, comunidade pendente), sem
-- duplicar regra de visibilidade aqui.

-- Índices. Só expressões imutáveis (immutable_unaccent, lower) entram neles.
create index posts_content_fts_idx on public.posts
  using gin (to_tsvector('portuguese', public.immutable_unaccent(content)));

create index communities_name_trgm_idx on public.communities
  using gin (public.immutable_unaccent(lower(name)) extensions.gin_trgm_ops);
create index communities_slug_trgm_idx on public.communities
  using gin (slug extensions.gin_trgm_ops);

create index profiles_name_trgm_idx on public.profiles
  using gin (public.immutable_unaccent(lower(name)) extensions.gin_trgm_ops);
create index profiles_username_trgm_idx on public.profiles
  using gin (lower(username) extensions.gin_trgm_ops);

-- Posts. "#tag" busca pela hashtag normalizada (a do post ou a de um
-- comentário dele); o resto vira websearch_to_tsquery, que aceita qualquer
-- texto (aspas sem par, &, |, !, :*) sem dar erro. Menos de 2 caracteres
-- úteis devolve vazio. Devolve setof posts para o PostgREST poder embutir
-- media e comunidade na chamada.
create or replace function public.search_posts(
  p_query text,
  p_before timestamptz default null,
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
  v_tag text;
begin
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
        and (p_before is null or p.created_at < p_before)
      order by p.created_at desc, p.id desc
      limit v_limit;
  else
    return query
      select p.*
      from public.posts p
      where to_tsvector('portuguese', public.immutable_unaccent(p.content))
            @@ websearch_to_tsquery('portuguese', public.immutable_unaccent(v_q))
        and (p_before is null or p.created_at < p_before)
      order by p.created_at desc, p.id desc
      limit v_limit;
  end if;
end;
$$;

-- Comunidades aprovadas, por nome (sem acento) ou slug. A comunidade pendente
-- não aparece nem para o criador aqui: a busca é só de comunidades públicas.
create or replace function public.search_communities(p_query text, p_limit int default 10)
returns setof public.communities
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_q text := public.immutable_unaccent(lower(left(btrim(coalesce(p_query, '')), 200)));
  v_limit int := least(greatest(coalesce(p_limit, 10), 1), 50);
  -- % e _ digitados pela pessoa não podem virar curinga do like.
  v_like text;
begin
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
    order by extensions.similarity(public.immutable_unaccent(lower(c.name)), v_q) desc,
             c.members_count desc, c.id
    limit v_limit;
end;
$$;

-- Perfis por nome (sem acento) ou username. Só as colunas com grant de select
-- para authenticated em profiles.
create or replace function public.search_profiles(p_query text, p_limit int default 10)
returns table (id uuid, name text, username text, avatar_url text, is_test_account boolean)
language plpgsql
stable
security invoker
set search_path = public, extensions
as $$
declare
  v_q text := public.immutable_unaccent(lower(left(btrim(coalesce(p_query, '')), 200)));
  v_limit int := least(greatest(coalesce(p_limit, 10), 1), 50);
  v_like text;
begin
  if char_length(v_q) < 2 then
    return;
  end if;
  v_like := '%' || replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_') || '%';

  return query
    select pr.id, pr.name, pr.username, pr.avatar_url, pr.is_test_account
    from public.profiles pr
    where public.immutable_unaccent(lower(pr.name)) operator(extensions.%) v_q
       or public.immutable_unaccent(lower(pr.name)) like v_like
       or lower(pr.username) like v_like
    order by extensions.similarity(public.immutable_unaccent(lower(pr.name)), v_q) desc,
             extensions.similarity(lower(pr.username), v_q) desc, pr.id
    limit v_limit;
end;
$$;

revoke all on function public.search_posts(text, timestamptz, int) from public, anon;
revoke all on function public.search_communities(text, int) from public, anon;
revoke all on function public.search_profiles(text, int) from public, anon;
grant execute on function public.search_posts(text, timestamptz, int) to authenticated;
grant execute on function public.search_communities(text, int) to authenticated;
grant execute on function public.search_profiles(text, int) to authenticated;
