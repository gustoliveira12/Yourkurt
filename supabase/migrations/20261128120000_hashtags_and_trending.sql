-- Hashtags de posts e comentários e a lista de assuntos do momento.

create extension if not exists unaccent with schema extensions;
create extension if not exists pg_trgm with schema extensions;

-- unaccent() é só STABLE, e índices exigem IMMUTABLE. Este wrapper fixa o
-- dicionário (e por isso é seguro declarar como immutable).
create or replace function public.immutable_unaccent(p_text text)
returns text
language sql
immutable
parallel safe
set search_path = public
as $$
  select extensions.unaccent('extensions.unaccent'::regdictionary, p_text);
$$;

-- O texto é normalizado para NFC antes (texto colado do macOS vem decomposto, e
-- o "u" + acento solto cortaria a tag). Hashtag = "#" + letra + 1 a 49 letras, números ou "_" (2 a 50 depois do "#").
-- O "#" não pode vir colado em letra, número, "_" ou "/" (a#b, site.com/#x:
-- fragmento de URL não é hashtag), e a hashtag não pode continuar além de 50 caracteres. Distintas pela tag, na
-- ordem em que aparecem, no máximo 10; o que passa disso é ignorado.
create or replace function public.extract_hashtags(p_text text)
returns table (tag text, display text)
language sql
immutable
set search_path = public
as $$
  select t.tag, t.display
  from (
    select distinct on (x.tag) x.tag, x.display, x.ord
    from (
      select
        lower(public.immutable_unaccent(m[1])) as tag,
        m[1] as display,
        n as ord
      from regexp_matches(
        normalize(coalesce(p_text, ''), nfc),
        '(?<![[:alnum:]_/])#([[:alpha:]][[:alnum:]_]{1,49})(?![[:alnum:]_])',
        'g'
      ) with ordinality as r(m, n)
    ) x
    order by x.tag, x.ord
  ) t
  order by t.ord
  limit 10;
$$;

create table public.post_hashtags (
  id bigint generated always as identity primary key,
  tag text not null,
  display text not null,
  post_id uuid not null references public.posts (id) on delete cascade,
  -- Nulo quando a hashtag vem do próprio post.
  comment_id uuid references public.comments (id) on delete cascade,
  created_at timestamptz not null default now()
);

create index post_hashtags_tag_created_idx on public.post_hashtags (tag, created_at desc);
create index post_hashtags_created_idx on public.post_hashtags (created_at desc);
create index post_hashtags_post_idx on public.post_hashtags (post_id);
create index post_hashtags_comment_idx on public.post_hashtags (comment_id);

alter table public.post_hashtags enable row level security;
revoke all on public.post_hashtags from public, anon, authenticated;
grant select on public.post_hashtags to authenticated;

-- Herda a visibilidade do post: se a RLS de posts esconde o post, esconde a tag.
create policy post_hashtags_select_visible
  on public.post_hashtags
  for select
  to authenticated
  using (exists (select 1 from public.posts p where p.id = post_id));

-- Mantém a tabela em dia. Roda como dono porque o usuário só tem select nela.
create or replace function public.sync_post_hashtags()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_table_name = 'posts' then
    delete from public.post_hashtags where post_id = new.id and comment_id is null;
    insert into public.post_hashtags (tag, display, post_id, comment_id, created_at)
    select h.tag, h.display, new.id, null, new.created_at
    from public.extract_hashtags(new.content) h;
  else
    delete from public.post_hashtags where comment_id = new.id;
    insert into public.post_hashtags (tag, display, post_id, comment_id, created_at)
    select h.tag, h.display, new.post_id, new.id, new.created_at
    from public.extract_hashtags(new.content) h;
  end if;
  return new;
end;
$$;

revoke all on function public.sync_post_hashtags() from public, anon, authenticated;

create trigger posts_sync_hashtags
after insert or update of content on public.posts
for each row execute function public.sync_post_hashtags();

create trigger comments_sync_hashtags
after insert or update of content on public.comments
for each row execute function public.sync_post_hashtags();

-- O que já existe.
insert into public.post_hashtags (tag, display, post_id, comment_id, created_at)
select h.tag, h.display, p.id, null, p.created_at
from public.posts p
cross join lateral public.extract_hashtags(p.content) h;

insert into public.post_hashtags (tag, display, post_id, comment_id, created_at)
select h.tag, h.display, c.post_id, c.id, c.created_at
from public.comments c
cross join lateral public.extract_hashtags(c.content) h;

-- Assuntos do momento. Só conta o que qualquer pessoa pode ver: posts de
-- comunidade aprovada e posts de perfil público (e os comentários desses
-- posts). Security definer porque o resultado é agregado e não depende de
-- quem pergunta; por isso a visibilidade é aplicada aqui, à mão.
-- Janela de 24h; com menos de 5 tags nela, passa a 7 dias.
create or replace function public.get_trending_hashtags(p_limit int default 10)
returns table (tag text, display text, posts_count bigint)
language sql
stable
security definer
set search_path = public
as $$
  with visible as (
    select ph.tag, ph.display, ph.post_id, ph.created_at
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
    count(distinct v.post_id) as posts_count
  from visible v, janela j
  where v.created_at >= j.desde
  group by v.tag
  order by posts_count desc, max(v.created_at) desc, v.tag
  limit least(greatest(coalesce(p_limit, 10), 1), 50);
$$;

revoke all on function public.get_trending_hashtags(int) from public, anon;
grant execute on function public.get_trending_hashtags(int) to authenticated;

-- Limpeza apontada pelo Supabase Advisor (parte 1 das comunidades).
-- Funções de trigger nunca devem ser chamadas por RPC. O trigger continua
-- disparando: o privilégio de execute só é checado ao criar o trigger.
revoke execute on function public.add_community_owner() from public, anon, authenticated;
revoke execute on function public.guard_community_changes() from public, anon, authenticated;
revoke execute on function public.sync_community_members_count() from public, anon, authenticated;
revoke execute on function public.transfer_community_ownership() from public, anon, authenticated;
revoke execute on function public.delete_unreviewed_communities_of_profile() from public, anon, authenticated;

-- As policies e o Storage usam estas duas como "authenticated"; "anon" não
-- precisa delas. Como o default do Postgres dá execute a "public", ele sai
-- também (senão o revoke de anon não teria efeito).
revoke execute on function public.is_community_manager(uuid) from public, anon;
revoke execute on function public.is_community_owner(uuid) from public, anon;
grant execute on function public.is_community_manager(uuid) to authenticated;
grant execute on function public.is_community_owner(uuid) to authenticated;

-- Sem search_path fixo, o Advisor reclama (função mutável por quem chama).
alter function public.touch_communities_updated_at() set search_path = public;
alter function public.prevent_community_membership_hijack() set search_path = public;
