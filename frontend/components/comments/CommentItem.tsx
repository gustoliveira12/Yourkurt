"use client";

import { Heart, MoreHorizontal, ChevronDown, ChevronRight } from "lucide-react";
import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { Avatar } from "@/components/Avatar";
import CommentComposer from "@/components/comments/CommentComposer";
import CommentThread, {
  useCommentsContext,
  type ThreadEntry,
} from "@/components/comments/CommentThread";
import { CommunityBadge } from "@/components/communities/CommunityBadge";
import { DevBadge } from "@/components/DevBadge";
import { YourkurtBadge } from "@/components/YourkurtBadge";
import GifMedia from "@/components/GifMedia";
import { ProfileLink } from "@/components/ProfileLink";
import { RichText } from "@/components/RichText";
import { MAX_VISUAL_DEPTH, type CommentNode } from "@/lib/comments";
import { isMediaPlaceholder } from "@/lib/mediaPlaceholder";
import { profileHref } from "@/lib/profile";
import { hasYourkurtTag } from "@/lib/profileTags";
import { createClient } from "@/lib/supabase/client";

const supabase = createClient();

// Do 3º nível em diante as respostas ficam numa lista só, na ordem da árvore.
function flattenDescendants(parent: CommentNode): ThreadEntry[] {
  return parent.children.flatMap((child) => [
    { node: child, replyTo: parent, withChildren: false },
    ...flattenDescendants(child),
  ]);
}

function countDescendants(node: CommentNode): number {
  return node.children.reduce((sum, child) => sum + 1 + countDescendants(child), 0);
}

type CommentItemProps = {
  node: CommentNode;
  level: number;
  replyTo?: CommentNode;
  withChildren: boolean;
};

const ACTION_BUTTON =
  "inline-flex min-h-11 min-w-11 items-center justify-center gap-1.5 rounded-sm px-2 text-sm font-medium text-subtitle hover:text-foreground disabled:opacity-50";

export default function CommentItem({ node, level, replyTo, withChildren }: CommentItemProps) {
  const ctx = useCommentsContext();
  const [collapsed, setCollapsed] = useState(false);
  const [seenForced, setSeenForced] = useState(ctx.forced);
  const [replyOpen, setReplyOpen] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const [actionError, setActionError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const replyButtonRef = useRef<HTMLButtonElement>(null);
  const menuButtonRef = useRef<HTMLButtonElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);

  // Âncora ou resposta nova dentro de um ramo recolhido: abre o ramo.
  if (seenForced !== ctx.forced) {
    setSeenForced(ctx.forced);
    if (ctx.forced.has(node.id)) setCollapsed(false);
  }

  useEffect(() => {
    if (!menuOpen) return;
    function onPointerDown(e: PointerEvent) {
      if (!menuRef.current?.contains(e.target as Node)) {
        setMenuOpen(false);
        setConfirmDelete(false);
      }
    }
    function onKeyDown(e: KeyboardEvent) {
      if (e.key === "Escape") {
        setMenuOpen(false);
        setConfirmDelete(false);
        menuButtonRef.current?.focus();
      }
    }
    document.addEventListener("pointerdown", onPointerDown);
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("pointerdown", onPointerDown);
      document.removeEventListener("keydown", onKeyDown);
    };
  }, [menuOpen]);

  const highlighted = ctx.highlightedId === node.id;
  const isOwn = Boolean(ctx.viewerId) && node.user_id === ctx.viewerId;

  // Respostas: até o 3º nível aninhadas; no 3º, tudo que vem abaixo vira lista achatada.
  const entries: ThreadEntry[] = !withChildren
    ? []
    : level < MAX_VISUAL_DEPTH
      ? node.children.map((child) => ({ node: child, withChildren: true }))
      : flattenDescendants(node);
  const childLevel = Math.min(level + 1, MAX_VISUAL_DEPTH);

  const childrenBlock =
    entries.length > 0 ? (
      <CommentThread entries={entries} level={childLevel} limited />
    ) : null;

  const wrapperClass = `scroll-mt-24 min-w-0 rounded-2xl transition-colors motion-reduce:transition-none ${
    highlighted ? "bg-background-raised ring-2 ring-orange-400/60" : ""
  }`;

  // Marcador: sem avatar, nome, data, curtidas, mídia nem botões.
  if (node.deleted) {
    return (
      <div className="flex min-w-0 flex-col gap-3">
        <div id={`comentario-${node.id}`} className={`${wrapperClass} px-2 py-1`}>
          <p className="text-sm italic text-subtitle">[comentário apagado]</p>
        </div>
        {childrenBlock && (
          <Branch indent={level < MAX_VISUAL_DEPTH}>{childrenBlock}</Branch>
        )}
      </div>
    );
  }

  const username = node.author_username ?? "usuario";
  const name = node.author_name ?? "Usuário";
  const href = profileHref(node.author_username);
  const badge = node.user_id ? ctx.badgeFor(node.user_id) : null;
  const images = node.media.flatMap((item) =>
    item.type === "image" && item.storage_path
      ? [supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl]
      : [],
  );
  const gif = node.media.find(
    (item) => item.type === "gif" && item.external_id && item.width && item.height,
  );
  const repliesLabel = countDescendants(node);

  async function handleLike() {
    setActionError(null);
    const message = await ctx.toggleLike(node.id);
    if (message) setActionError(message);
  }

  async function handleDelete() {
    setMenuOpen(false);
    setConfirmDelete(false);
    setBusy(true);
    setActionError(null);
    const message = await ctx.removeComment(node.id);
    if (message) {
      setActionError(message);
      setBusy(false);
    }
  }

  return (
    <div className="flex min-w-0 flex-col gap-3">
      <article
        id={`comentario-${node.id}`}
        aria-label={`Comentário de ${name}`}
        className={`${wrapperClass} flex gap-3 p-2`}
      >
        <ProfileLink href={href} tabIndex={-1} aria-hidden="true" className="h-fit shrink-0 rounded-full">
          <Avatar src={node.author_avatar_url} name={name} sizes="sm" />
        </ProfileLink>
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
            <ProfileLink href={href} className="font-bold text-foreground hover:underline">
              {name}
            </ProfileLink>
            {badge && <CommunityBadge kind={badge} />}
            {hasYourkurtTag(node.author_tags) && <YourkurtBadge />}
            {node.author_is_test && <DevBadge />}
            <span className="break-all text-subtitle">u/{username}</span>
            <span className="text-subtitle">·</span>
            <span className="text-subtitle">{ctx.timeAgo(node.created_at)}</span>
          </div>

          {replyTo && (
            <p className="mt-1 text-xs text-subtitle">
              {replyTo.deleted ? (
                "respondendo a um comentário apagado"
              ) : (
                <>
                  respondendo a{" "}
                  <a href={`#comentario-${replyTo.id}`} className="font-medium hover:underline">
                    u/{replyTo.author_username ?? "usuario"}
                  </a>
                </>
              )}
            </p>
          )}

          {collapsed ? (
            <p className="mt-1 text-sm text-subtitle">
              Comentário recolhido
              {withChildren && repliesLabel > 0 && ` (${repliesLabel} ${repliesLabel === 1 ? "resposta" : "respostas"})`}
            </p>
          ) : (
            <>
              {!isMediaPlaceholder(node.content) && (
                <p className="mt-2 whitespace-pre-wrap break-words text-sm leading-relaxed text-foreground">
                  <RichText text={node.content} />
                </p>
              )}

              {gif && gif.external_id && gif.width && gif.height && (
                <div className="mt-3">
                  <GifMedia id={gif.external_id} width={gif.width} height={gif.height} />
                </div>
              )}

              {images.length > 0 && (
                <div className={images.length === 1 ? "mt-3" : "mt-3 grid grid-cols-2 gap-2"}>
                  {images.map((url, index) => (
                    <a
                      key={url}
                      href={url}
                      target="_blank"
                      rel="noopener noreferrer"
                      aria-label={`Abrir a foto ${index + 1} do comentário em outra aba`}
                      className={`relative block w-full overflow-hidden rounded-2xl border border-border-base bg-background ${
                        images.length === 1 ? "aspect-video" : "aspect-square"
                      }`}
                    >
                      <Image
                        fill
                        src={url}
                        alt={`Foto ${index + 1} do comentário`}
                        className="object-cover"
                        sizes="(max-width: 768px) 80vw, 360px"
                        unoptimized={process.env.NODE_ENV === "development"}
                      />
                    </a>
                  ))}
                </div>
              )}
            </>
          )}

          <div className="mt-1 flex flex-wrap items-center gap-x-1">
            {!collapsed && (
              <>
                <button
                  type="button"
                  onClick={() => void handleLike()}
                  disabled={busy || !ctx.viewerId}
                  aria-pressed={node.liked_by_me}
                  aria-label={`${node.liked_by_me ? "Descurtir" : "Curtir"}, ${node.likes_count} ${
                    node.likes_count === 1 ? "curtida" : "curtidas"
                  }`}
                  className={`${ACTION_BUTTON} ${
                    node.liked_by_me ? "text-rose-500 hover:text-rose-600 [&_svg]:fill-rose-500" : ""
                  }`}
                >
                  <Heart size={18} aria-hidden="true" />
                  <span aria-hidden="true">{node.likes_count}</span>
                </button>
                {ctx.viewerId && (
                  <button
                    type="button"
                    ref={replyButtonRef}
                    onClick={() => setReplyOpen((open) => !open)}
                    aria-expanded={replyOpen}
                    className={ACTION_BUTTON}
                  >
                    Responder
                  </button>
                )}
              </>
            )}
            {((withChildren && repliesLabel > 0) || collapsed) && (
              <button
                type="button"
                onClick={() => setCollapsed((value) => !value)}
                aria-expanded={!collapsed}
                aria-label="Respostas"
                className={ACTION_BUTTON}
              >
                {collapsed ? (
                  <ChevronRight size={18} aria-hidden="true" />
                ) : (
                  <ChevronDown size={18} aria-hidden="true" />
                )}
              </button>
            )}
            {isOwn && !collapsed && (
              <div ref={menuRef} className="relative">
                <button
                  type="button"
                  ref={menuButtonRef}
                  onClick={() => {
                    setMenuOpen((open) => !open);
                    setConfirmDelete(false);
                  }}
                  disabled={busy}
                  aria-haspopup="menu"
                  aria-expanded={menuOpen}
                  aria-label="Mais opções do comentário"
                  className={ACTION_BUTTON}
                >
                  <MoreHorizontal size={18} aria-hidden="true" />
                </button>
                {menuOpen && (
                  <div
                    role="menu"
                    className="absolute left-0 top-full z-20 mt-1 min-w-32 rounded-control border border-border-base bg-surface p-1 shadow-card"
                  >
                    {confirmDelete ? (
                      <>
                        <button
                          type="button"
                          role="menuitem"
                          autoFocus
                          onClick={() => void handleDelete()}
                          className="flex min-h-11 w-full items-center whitespace-nowrap rounded-sm px-3 text-sm font-bold text-red-600 hover:bg-background-raised dark:text-red-400"
                        >
                          Confirmar apagar
                        </button>
                        <button
                          type="button"
                          role="menuitem"
                          onClick={() => {
                            setConfirmDelete(false);
                            setMenuOpen(false);
                            menuButtonRef.current?.focus();
                          }}
                          className="flex min-h-11 w-full items-center rounded-sm px-3 text-sm font-medium text-foreground hover:bg-background-raised"
                        >
                          Cancelar
                        </button>
                      </>
                    ) : (
                      <button
                        type="button"
                        role="menuitem"
                        onClick={() => setConfirmDelete(true)}
                        className="flex min-h-11 w-full items-center rounded-sm px-3 text-sm font-bold text-red-600 hover:bg-background-raised dark:text-red-400"
                      >
                        Apagar
                      </button>
                    )}
                  </div>
                )}
              </div>
            )}
          </div>

          {actionError && (
            <p role="alert" className="mt-1 text-sm text-red-600 dark:text-red-400">
              {actionError}
            </p>
          )}

          {replyOpen && !collapsed && (
            <div className="mt-2">
              <CommentComposer
                postId={ctx.postId}
                parentId={node.id}
                autoFocus
                onCreated={(row) => {
                  setReplyOpen(false);
                  ctx.onCreated(row);
                }}
                onCancel={() => {
                  setReplyOpen(false);
                  replyButtonRef.current?.focus();
                }}
              />
            </div>
          )}
        </div>
      </article>

      {!collapsed && childrenBlock && (
        <Branch indent={level < MAX_VISUAL_DEPTH} onCollapse={() => setCollapsed(true)}>
          {childrenBlock}
        </Branch>
      )}
    </div>
  );
}

// Recuo com linha vertical que recolhe o ramo ao clicar (o teclado usa a seta do
// comentário). No 3º nível não há recuo: as respostas seguem na mesma coluna.
function Branch({
  children,
  indent,
  onCollapse,
}: {
  children: React.ReactNode;
  indent: boolean;
  onCollapse?: () => void;
}) {
  if (!indent) return <>{children}</>;
  return (
    <div className="relative ml-4 pl-4 sm:ml-5">
      {onCollapse ? (
        <button
          type="button"
          onClick={onCollapse}
          tabIndex={-1}
          aria-hidden="true"
          className="group absolute inset-y-0 left-0 w-3 cursor-pointer"
        >
          <span className="mx-auto block h-full w-0.5 bg-border-base group-hover:bg-foreground-brand" />
        </button>
      ) : (
        <span aria-hidden="true" className="absolute inset-y-0 left-1 w-0.5 bg-border-base" />
      )}
      {children}
    </div>
  );
}
