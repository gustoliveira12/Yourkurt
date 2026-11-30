-- GIFs da GIPHY nos posts. Guardamos só o id e o tamanho: a imagem vem direto
-- da GIPHY, então nada vai para o Storage.
alter table public.post_media drop constraint post_media_media_type_check;
alter table public.post_media drop constraint post_media_storage_path_check;

alter table public.post_media
  add column external_id text,
  add column width integer,
  add column height integer,
  alter column storage_path drop not null;

-- Uma regra por tipo. O padrão do id é o mesmo de frontend/lib/giphy.ts e impede
-- que um id forjado monte uma URL com caminho arbitrário.
alter table public.post_media add constraint post_media_kind_check check (
  (media_type in ('image', 'video')
    and storage_path is not null
    and char_length(storage_path) between 1 and 512
    and external_id is null
    and width is null
    and height is null)
  or
  -- Os "is not null" são necessários: numa check, NULL ~ padrão e NULL between
  -- dão NULL, e a regra passaria com os campos vazios.
  (media_type = 'gif'
    and storage_path is null
    and external_id is not null
    and width is not null
    and height is not null
    and external_id ~ '^[A-Za-z0-9]{5,64}$'
    and width between 1 and 4000
    and height between 1 and 4000)
);

-- Um GIF por post e nunca junto de fotos. Security definer para enxergar toda a
-- mídia do post, e não só a que a RLS deixa o usuário ver.
create function public.enforce_post_media_gif_rules()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- O trigger roda antes do WITH CHECK da RLS. Em post alheio, deixa passar para
  -- a RLS recusar (42501): assim o erro não revela se o post tem GIF ou fotos,
  -- e o usuário não trava a linha de outra pessoa.
  -- ATENÇÃO: as regras de GIF dependem de a policy post_media_insert_owner
  -- (migration 20261023110000) continuar só para o dono do post. Se ela for
  -- ampliada (ex.: moderadores), este retorno antecipado precisa ser revisto,
  -- senão quem não é dono escapa das regras de um GIF por post.
  if auth.uid() is not null and not exists (
    select 1 from public.posts where id = new.post_id and user_id = auth.uid()
  ) then
    return new;
  end if;

  -- Serializa envios simultâneos no mesmo post. NO KEY UPDATE basta e não
  -- bloqueia curtidas e comentários (que pegam KEY SHARE pela chave estrangeira).
  perform 1 from public.posts where id = new.post_id for no key update;

  -- "id <> new.id" evita contar a própria linha quando o trigger roda num update.
  if new.media_type = 'gif' then
    if exists (select 1 from public.post_media
               where post_id = new.post_id and media_type = 'gif' and id <> new.id) then
      raise exception 'gif_limit';
    end if;
    if exists (select 1 from public.post_media
               where post_id = new.post_id and id <> new.id) then
      raise exception 'gif_with_images';
    end if;
  elsif exists (select 1 from public.post_media
                where post_id = new.post_id and media_type = 'gif' and id <> new.id) then
    raise exception 'gif_with_images';
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_post_media_gif_rules() from public, anon, authenticated;

-- Também no update: hoje não há policy de UPDATE em post_media, mas se um dia
-- houver, trocar o tipo ou o post de uma linha não pode furar as regras.
create trigger post_media_gif_rules
before insert or update of media_type, post_id, storage_path, external_id on public.post_media
for each row execute function public.enforce_post_media_gif_rules();

-- Exportação LGPD: GIFs não têm storage_path, então a mídia vira objetos
-- {type, storage_path} (imagem/vídeo) ou {type: 'gif', external_id}.
-- O resto da função é idêntico à versão de 20261113120000.
create or replace function public.export_my_data()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'exported_at', now(),
    'profile', (
      select to_jsonb(p) - 'is_admin' - 'is_super_admin'
      from public.profiles p where p.id = auth.uid()
    ),
    'posts', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', po.id,
        'content', po.content,
        'created_at', po.created_at,
        'author_team_page_id', po.author_team_page_id,
        'community_id', po.community_id,
        'media', (
          select coalesce(jsonb_agg(
            case when pm.media_type = 'gif'
              then jsonb_build_object('type', 'gif', 'external_id', pm.external_id)
              else jsonb_build_object('type', pm.media_type, 'storage_path', pm.storage_path)
            end order by pm.position_index), '[]'::jsonb)
          from public.post_media pm where pm.post_id = po.id
        )
      ) order by po.created_at)
      from public.posts po where po.user_id = auth.uid()
    ), '[]'::jsonb),
    'comments', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'post_id', c.post_id, 'content', c.content, 'created_at', c.created_at
      ) order by c.created_at)
      from public.comments c where c.user_id = auth.uid()
    ), '[]'::jsonb),
    'reactions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'post_id', r.post_id, 'type', r.type, 'created_at', r.created_at
      ) order by r.created_at)
      from public.reactions r where r.user_id = auth.uid()
    ), '[]'::jsonb),
    'following', coalesce((
      select jsonb_agg(jsonb_build_object(
        'username', p.username, 'status', f.status, 'created_at', f.created_at
      ) order by f.created_at)
      from public.follows f join public.profiles p on p.id = f.following_id
      where f.follower_id = auth.uid()
    ), '[]'::jsonb),
    'followers', coalesce((
      select jsonb_agg(jsonb_build_object(
        'username', p.username, 'status', f.status, 'created_at', f.created_at
      ) order by f.created_at)
      from public.follows f join public.profiles p on p.id = f.follower_id
      where f.following_id = auth.uid()
    ), '[]'::jsonb),
    'notifications', coalesce((
      select jsonb_agg(jsonb_build_object(
        'type', n.type, 'created_at', n.created_at, 'read_at', n.read_at
      ) order by n.created_at)
      from public.notifications n where n.user_id = auth.uid()
    ), '[]'::jsonb),
    'notification_preferences', (
      select to_jsonb(np) from public.get_my_notification_preferences() np
    ),
    'team_memberships', coalesce((
      select jsonb_agg(jsonb_build_object(
        'team', t.name, 'role', tm.role, 'can_post', tm.can_post, 'created_at', tm.created_at
      ))
      from public.team_memberships tm join public.team_pages t on t.id = tm.team_page_id
      where tm.user_id = auth.uid()
    ), '[]'::jsonb),
    'community_memberships', coalesce((
      select jsonb_agg(jsonb_build_object(
        'community', c.name, 'role', cm.role, 'joined_at', cm.joined_at
      ))
      from public.community_memberships cm join public.communities c on c.id = cm.community_id
      where cm.user_id = auth.uid()
    ), '[]'::jsonb)
  )
  where auth.uid() is not null;
$$;
revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
