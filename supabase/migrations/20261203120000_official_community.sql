-- Comunidades, parte 3: a comunidade oficial c/yourkurt. Todos entram nela
-- (quem já existe e quem se cadastrar), só admin, super admin ou quem tem a tag
-- yourkurt posta nela, e o Alerta (posts.is_alert) só existe nela.

-- Marca de oficial. Só pode existir uma, e o cliente não grava nem altera a
-- coluna (não há grant de insert/update nela, só de leitura).
alter table public.communities
  add column is_official boolean not null default false;

create unique index communities_single_official_idx
  on public.communities (is_official)
  where is_official;

grant select (is_official) on public.communities to authenticated;

-- Alerta: definido ao publicar e imutável depois (gatilho mais abaixo). Entra
-- no insert do cliente, mas não no update.
alter table public.posts
  add column is_alert boolean not null default false;

grant select (is_alert), insert (is_alert) on public.posts to authenticated;

-- Quem pode postar na oficial: admin, super admin ou quem tem a tag yourkurt.
-- Recebe o id para valer também fora da sessão da pessoa (gatilhos, avisos).
-- SECURITY DEFINER porque o cliente não lê is_admin nem is_super_admin.
create or replace function public.can_post_in_official(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select p.is_admin or p.is_super_admin or 'yourkurt' = any(p.tags)
    from public.profiles p
    where p.id = p_user_id
  ), false);
$$;

revoke all on function public.can_post_in_official(uuid) from public, anon;
grant execute on function public.can_post_in_official(uuid) to authenticated;

-- Id da oficial, para policies, gatilhos e o frontend não repetirem a busca.
create or replace function public.official_community_id()
returns uuid
language sql
stable
set search_path = public
as $$
  select id from public.communities where is_official limit 1;
$$;

revoke all on function public.official_community_id() from public, anon;
grant execute on function public.official_community_id() to authenticated;

-- A oficial nasce aprovada e sem dono. O gatilho de guarda forçaria 'pending'
-- e created_by = auth.uid() (nulo aqui), e o de dono tentaria inserir um dono
-- nulo, então os dois ficam desligados só durante este insert.
alter table public.communities disable trigger communities_guard_changes;
alter table public.communities disable trigger communities_add_owner;

insert into public.communities (name, slug, theme, description, status, created_by, is_official)
values ('Yourkurt', 'yourkurt', 'avisos_espro', 'Avisos oficiais do Yourkurt', 'approved', null, true);

alter table public.communities enable trigger communities_add_owner;
alter table public.communities enable trigger communities_guard_changes;

-- Todo perfil que já existe entra como membro. O gatilho de contagem acerta
-- members_count a cada linha.
insert into public.community_memberships (community_id, user_id, role)
select public.official_community_id(), p.id, 'member'
from public.profiles p
join auth.users u on u.id = p.id
on conflict (community_id, user_id) do nothing;

-- Cadastro novo: mesma definição anterior (20261111140000), mais a entrada
-- na oficial.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
begin
  insert into public.profiles (
    id, email, name, username, bio,
    profile_visibility, theme_preference, receive_product_updates, header_url
  )
  values (
    new.id,
    new.email,
    coalesce(nullif(trim(meta->>'name'), ''), split_part(new.email, '@', 1), 'Novo usuário'),
    nullif(lower(trim(meta->>'username')), ''),
    nullif(trim(meta->>'bio'), ''),
    case when meta->>'profile_visibility' in ('public', 'private')
      then meta->>'profile_visibility' else 'public' end,
    case when meta->>'theme_preference' in ('system', 'light', 'dark')
      then meta->>'theme_preference' else 'system' end,
    -- Consentimento só vale se a pessoa marcou: na dúvida, não recebe.
    coalesce(lower(meta->>'receive_product_updates') = 'true', false),
    nullif(trim(meta->>'header_url'), '')
  )
  on conflict (id) do nothing;

  -- Todo mundo entra na comunidade oficial; depois pode sair e voltar.
  insert into public.community_memberships (community_id, user_id, role)
  select c.id, new.id, 'member'
  from public.communities c
  where c.is_official
  on conflict (community_id, user_id) do nothing;

  return new;
end;
$$;

revoke all on function public.handle_new_user() from public, anon, authenticated;

-- Postar: mesma definição anterior (20261127120500). Na oficial, a permissão
-- vem de can_post_in_official no lugar de ser membro; nas outras comunidades
-- nada muda. As cláusulas de página de equipe ficam como estão.
drop policy if exists posts_insert_own on public.posts;
create policy posts_insert_own
  on public.posts
  for insert
  to authenticated
  with check (
    auth.uid() = user_id
    and (community_id is null or author_team_page_id is null)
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
    and (
      author_team_page_id is null
      or exists (
        select 1
        from public.team_memberships tm
        where tm.team_page_id = posts.author_team_page_id
          and tm.user_id = auth.uid()
          and tm.can_post = true
      )
    )
  );

-- Alerta: só na oficial e só de quem pode postar nela; depois de publicado,
-- a marca não muda (nem pelo banco direto).
create or replace function public.guard_post_alert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if new.is_alert and not (
      new.community_id is not null
      and new.community_id = public.official_community_id()
      and public.can_post_in_official(new.user_id)
    ) then
      raise exception 'alert_not_allowed' using errcode = '42501';
    end if;
    return new;
  end if;

  if new.is_alert is distinct from old.is_alert then
    raise exception 'alert_immutable';
  end if;
  return new;
end;
$$;

revoke all on function public.guard_post_alert() from public, anon, authenticated;

create trigger posts_guard_alert
before insert or update of is_alert on public.posts
for each row execute function public.guard_post_alert();

-- Editar comunidade: o dono continua editando a sua, mas a oficial não tem
-- dono e fica só com os administradores (communities_update_admin). A
-- condição explícita impede que um papel de dono dado por engano a alcance.
drop policy communities_update_owner on public.communities;
create policy communities_update_owner on public.communities
for update to authenticated
using (public.is_community_owner(id) and not is_official)
with check (public.is_community_owner(id) and not is_official);
