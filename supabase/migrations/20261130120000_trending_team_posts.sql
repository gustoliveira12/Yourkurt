-- Assuntos do momento: inclui as hashtags de posts públicos de páginas de equipe
-- fora de comunidade. A posts_select_visible mostra esses posts para qualquer
-- pessoa logada, mesmo quando o membro que publicou tem perfil privado, mas a
-- versão anterior (20261128120300) exigia perfil público e os deixava de fora.
-- Só muda essa condição; o resto da função é igual.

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
          -- Post público de página de equipe aparece para todos na RLS
          -- (posts_select_visible), mesmo com o perfil do membro privado.
          and (p.author_team_page_id is not null or pr.profile_visibility = 'public')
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
