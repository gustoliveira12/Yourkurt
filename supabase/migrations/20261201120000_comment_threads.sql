-- Comentários encadeados: respostas, marcador de comentário apagado,
-- contadores e avisos de resposta.
--
-- "Apagar" continua sendo `delete from comments`, pela policy do autor. Se o
-- comentário tem respostas, o trigger o transforma num marcador (sem autor e
-- sem texto) para a conversa não se partir; sem respostas, ele sai de verdade.

-- Colunas novas. likes_count é mantido pela Task 2 (curtidas); replies_count
-- conta as respostas diretas, marcadores inclusive.
alter table public.comments
  add column parent_id uuid references public.comments (id) on delete cascade,
  add column deleted_at timestamptz,
  add column likes_count integer not null default 0,
  add column replies_count integer not null default 0;

create index idx_comments_parent_id on public.comments (parent_id);

-- O marcador não tem autor: ao apagar a conta, o comentário com respostas
-- vira marcador em vez de sumir com a conversa. Os comentários da conta são
-- tratados antes (trigger em profiles, abaixo); o set null é a rede de
-- segurança do FK.
alter table public.comments alter column user_id drop not null;
alter table public.comments drop constraint comments_user_id_fkey;
alter table public.comments
  add constraint comments_user_id_fkey
  foreign key (user_id) references public.profiles (id) on delete set null;

alter table public.comments drop constraint comments_content_length;
alter table public.comments
  add constraint comments_content_or_deleted check (
    (deleted_at is null and user_id is not null and char_length(content) between 1 and 2500)
    or (deleted_at is not null and user_id is null and content = '')
  );

-- Quem escreve só informa a que comentário responde; deleted_at, likes_count
-- e replies_count ficam por conta dos triggers.
revoke insert on public.comments from authenticated;
grant insert (post_id, user_id, content, parent_id) on public.comments to authenticated;

-- Resposta: o comentário-pai tem de ser do mesmo post e não pode ser marcador.
create or replace function public.validate_comment_parent()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_post uuid;
  v_deleted timestamptz;
begin
  if new.parent_id is null then
    return new;
  end if;

  select post_id, deleted_at into v_post, v_deleted
  from public.comments where id = new.parent_id
  for share;  -- trava o pai: resposta que corre com a exclusão dele espera e depois vê o marcador

  if not found or v_post <> new.post_id then
    raise exception 'parent_other_post' using errcode = '22023';
  end if;
  if v_deleted is not null then
    raise exception 'parent_deleted' using errcode = '22023';
  end if;

  return new;
end;
$$;
revoke all on function public.validate_comment_parent() from public, anon, authenticated;

create trigger trg_comments_validate_parent
  before insert on public.comments
  for each row execute function public.validate_comment_parent();

-- replies_count: respostas diretas. Sobe ao inserir e desce ao apagar de
-- verdade (a conversão em marcador não mexe: o marcador continua sendo filho).
create or replace function public.bump_parent_replies_count()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if new.parent_id is not null then
      update public.comments set replies_count = replies_count + 1 where id = new.parent_id;
    end if;
  elsif old.parent_id is not null then
    update public.comments set replies_count = greatest(replies_count - 1, 0) where id = old.parent_id;
  end if;
  return null;
end;
$$;
revoke all on function public.bump_parent_replies_count() from public, anon, authenticated;

create trigger trg_comments_replies_count_insert
  after insert on public.comments
  for each row execute function public.bump_parent_replies_count();

create trigger trg_comments_replies_count_delete
  after delete on public.comments
  for each row execute function public.bump_parent_replies_count();

-- Apagar um comentário com respostas vira marcador: sem autor, sem texto,
-- sem hashtags e sem os avisos ligados a ele; o delete é cancelado (return
-- null). Sem respostas, o delete segue. Quando o post inteiro está sendo
-- apagado (cascata), o post já não existe e o trigger não age, mesmo padrão
-- de transfer_community_ownership.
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
  delete from public.notifications
  where entity_type = 'comment' and entity_id = old.id;

  return null;
end;
$$;
revoke all on function public.soft_delete_comment_with_replies() from public, anon, authenticated;

create trigger trg_comments_soft_delete
  before delete on public.comments
  for each row execute function public.soft_delete_comment_with_replies();

-- Marcador sem respostas não serve para nada: sai junto com a última resposta
-- e, em cadeia, o marcador de cima, se também ficar sem respostas.
create or replace function public.purge_orphan_deleted_parent()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.parent_id is null
     or not exists (select 1 from public.posts where id = old.post_id) then
    return null;
  end if;

  delete from public.comments p
  where p.id = old.parent_id
    and p.deleted_at is not null
    and not exists (select 1 from public.comments c where c.parent_id = p.id);

  return null;
end;
$$;
revoke all on function public.purge_orphan_deleted_parent() from public, anon, authenticated;

create trigger trg_comments_purge_orphan_parent
  after delete on public.comments
  for each row execute function public.purge_orphan_deleted_parent();

-- Exclusão de conta: apaga os comentários da pessoa antes do set null do FK,
-- para o trigger acima decidir entre marcador (tem respostas de outros) e
-- remoção. Sem isso o set null deixaria comentários com texto e sem autor.
create or replace function public.delete_comments_of_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.comments where user_id = old.id;
  return old;
end;
$$;
revoke all on function public.delete_comments_of_profile() from public, anon, authenticated;

create trigger trg_profiles_delete_comments
  before delete on public.profiles
  for each row execute function public.delete_comments_of_profile();

-- Avisos: resposta avisa o autor do comentário-pai (comment_reply); o autor
-- do post, se for a mesma pessoa, recebe só esse aviso. Versão anterior em
-- 20261113120100_like_comment_notifications.sql.
create or replace function public.notify_post_comment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_author uuid;
  v_parent_author uuid;
begin
  select user_id into v_author from public.posts where id = new.post_id;

  if new.parent_id is not null then
    select user_id into v_parent_author from public.comments where id = new.parent_id;

    if v_parent_author is not null
       and v_parent_author <> new.user_id
       and public.wants_notification(v_parent_author, 'comment') then
      insert into public.notifications (user_id, actor_id, type, entity_id, entity_type, post_id)
      values (v_parent_author, new.user_id, 'comment_reply', new.id, 'comment', new.post_id);
    end if;
  end if;

  if v_author is not null
     and v_author <> new.user_id
     and v_author is distinct from v_parent_author
     and public.wants_notification(v_author, 'comment') then
    insert into public.notifications (user_id, actor_id, type, entity_id, entity_type, post_id)
    values (v_author, new.user_id, 'comment', new.id, 'comment', new.post_id);
  end if;

  return new;
end;
$$;
revoke all on function public.notify_post_comment() from public, anon, authenticated;

create or replace function public.cleanup_post_comment_notification()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.notifications
  where type in ('comment', 'comment_reply')
    and entity_id = old.id;
  return old;
end;
$$;
revoke all on function public.cleanup_post_comment_notification() from public, anon, authenticated;
