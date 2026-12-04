-- Tema "Avisos do Espro" reservado aos administradores do site: pessoa comum
-- não cria comunidade com ele nem troca para ele. Quem já tem uma comunidade
-- com o tema segue editando o resto, pois só a troca de tema é recusada.
-- Recria guard_community_changes (20261127120000) com a regra nova; o resto fica igual.
create or replace function public.guard_community_changes()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    -- O pedido sempre nasce pendente, em nome de quem está logado e sem dados
    -- de revisão nem contagem herdados do payload.
    new.status := 'pending';
    new.created_by := auth.uid();
    new.members_count := 0;
    new.reviewed_by := null;
    new.reviewed_at := null;
    new.rejection_reason := null;

    if not public.is_current_user_admin() then
      -- yourkurt é do site: fica para a comunidade oficial, criada por admin.
      if new.slug = 'yourkurt' then
        raise exception 'reserved_slug';
      end if;
      -- Avisos do Espro é o tema do canal oficial.
      if new.theme = 'avisos_espro' then
        raise exception 'reserved_theme';
      end if;
      -- Freio contra spam de pedidos para a moderação.
      if (select count(*) from public.communities
          where created_by = auth.uid() and status = 'pending') >= 3 then
        raise exception 'too_many_pending_requests';
      end if;
    end if;
    return new;
  end if;

  if not public.is_current_user_admin() then
    if new.status is distinct from old.status then
      raise exception 'Only admins can change community status';
    end if;
    -- A única troca permitida é para nulo: é o set null da exclusão de conta.
    if new.created_by is not null and new.created_by is distinct from old.created_by then
      raise exception 'created_by is immutable';
    end if;
    -- reviewed_by também pode virar nulo: é o set null quando o revisor exclui a conta.
    if (new.reviewed_by is not null and new.reviewed_by is distinct from old.reviewed_by)
       or new.reviewed_at is distinct from old.reviewed_at
       or new.rejection_reason is distinct from old.rejection_reason then
      raise exception 'Only admins can change community review data';
    end if;
    -- O slug reservado também não entra por update (pendente ou recusada).
    if new.slug = 'yourkurt' and new.slug is distinct from old.slug then
      raise exception 'reserved_slug';
    end if;
    -- O tema reservado só entra por troca de tema; manter o atual não é erro.
    if new.theme = 'avisos_espro' and new.theme is distinct from old.theme then
      raise exception 'reserved_theme';
    end if;
    -- Depois de aprovada, o nome e o slug aparecem em links e menções.
    if old.status = 'approved'
       and (new.name is distinct from old.name or new.slug is distinct from old.slug) then
      raise exception 'community_name_locked';
    end if;
  end if;
  return new;
end;
$$;

-- Mesmas permissões da função original.
revoke all on function public.guard_community_changes() from public, anon, authenticated;
