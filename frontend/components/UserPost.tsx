"use client";

import { Ellipsis, Loader2, Trash2 } from "lucide-react";
import { Avatar } from "./Avatar";
import Image from "next/image";
import Link from "next/link";
import { useState } from "react";
import GifMedia from "@/components/GifMedia";
import PostActions from "@/components/PostActions";
import { RichText } from "@/components/RichText";
import { isMediaPlaceholder } from "@/lib/mediaPlaceholder";
import { AlertBadge } from "@/components/AlertBadge";
import { useConfirm } from "@/components/ConfirmDialog";
import { OfficialBadge } from "@/components/communities/OfficialBadge";
import { CommunityBadge } from "@/components/communities/CommunityBadge";
import { ProfileTagBadges } from "@/components/ProfileTagBadges";
import { communityHref } from "@/lib/communities";
import type { Post } from "@/lib/posts";
import { profileHref } from "@/lib/profile";
import { createClient } from "@/lib/supabase/client";

const supabase = createClient();

function timeAgo(dateStr: string): string {
  const diff = Math.floor((Date.now() - new Date(dateStr).getTime()) / 1000);
  if (diff < 60) return "Agora mesmo";
  if (diff < 3600) return `Há ${Math.floor(diff / 60)} min`;
  if (diff < 86400) return `Há ${Math.floor(diff / 3600)} h`;
  return `Há ${Math.floor(diff / 86400)} dias`;
}

type PostCardProps = {
  post: Post;
  canDelete?: boolean;
  deleting?: boolean;
  onDelete?: (postId: string) => Promise<boolean>;
  detailHref?: string;
};

export default function PostCard({
  post,
  canDelete = false,
  deleting = false,
  onDelete,
  detailHref,
}: PostCardProps) {
  const [menuOpen, setMenuOpen] = useState(false);
  const confirm = useConfirm();

  const author = post.profiles;
  const hasText = !isMediaPlaceholder(post.content);
  const authorName = author?.name ?? "Usuário";
  const authorHref = profileHref(author?.username);
  const postImages = post.media.flatMap((item) => {
    if (item.media_type !== "image") return [];
    if (item.public_url) return [item.public_url];
    if (!item.storage_path) return [];
    return [supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl];
  });
  const postGif = post.media.find(
    (item) => item.media_type === "gif" && item.external_id && item.width && item.height,
  );

  const handleDelete = async () => {
    if (!canDelete || !onDelete || deleting) return;

    const shouldDelete = await confirm({
      message: "Apagar este post?",
      detail: "Não dá para desfazer.",
      confirmLabel: "Apagar",
      danger: true,
    });
    if (!shouldDelete) return;

    const deleted = await onDelete(post.id);
    if (!deleted) {
      alert("Não foi possível apagar o post. Tente novamente.");
      return;
    }

    setMenuOpen(false);
  };

  return (
    <div className="flex flex-col md:py-4 md:w-full md:rounded-card md:bg-surface md:shadow-card gap-2 w-full min-w-0">
      <div className="flex flex-col gap-4 px-3">
        <div className="flex justify-between items-center">
          <div className="flex gap-4 min-w-0 flex-1">
            {/* Foto e nome levam ao perfil do autor; texto, imagens e hora, ao post. */}
            {authorHref ? (
              <Link href={authorHref} tabIndex={-1} aria-hidden="true" className="shrink-0">
                <Avatar src={author?.avatar_url ?? null} />
              </Link>
            ) : (
              <div className="shrink-0">
                <Avatar src={author?.avatar_url ?? null} />
              </div>
            )}
            <div className="flex flex-col min-w-0">
              <div className="flex items-center gap-2 min-w-0">
                <h2 className="text-lg font-bold text-foreground truncate">
                  {authorHref ? (
                    <Link href={authorHref} className="hover:underline">
                      {authorName}
                    </Link>
                  ) : (
                    authorName
                  )}
                </h2>
                {post.author_badge && <CommunityBadge kind={post.author_badge} />}
                <ProfileTagBadges tags={author?.tags} />
                {post.is_alert && <AlertBadge />}
              </div>
              <div className="flex gap-4 text-subtitle flex-wrap">
                <span>
                  u/{author?.username ?? "usuario"}
                </span>
                {post.community && (
                  <Link
                    href={communityHref(post.community.slug)}
                    className="hover:underline text-foreground-brand"
                  >
                    em c/{post.community.slug}
                  </Link>
                )}
                {post.community?.is_official && <OfficialBadge />}
                {detailHref ? (
                  <Link href={detailHref} className="hover:underline">
                    {timeAgo(post.created_at)}
                  </Link>
                ) : (
                  <span>{timeAgo(post.created_at)}</span>
                )}
              </div>
            </div>
          </div>
          {/* O menu só tem "Apagar post"; sem permissão, não há o que mostrar. */}
          {canDelete && (
          <div className="relative">
            <button
              type="button"
              aria-label="Abrir menu do post"
              aria-expanded={menuOpen}
              onClick={() => setMenuOpen((prev) => !prev)}
              disabled={deleting}
              className="flex min-h-11 min-w-11 items-center justify-center rounded-sm hover:bg-background transition-all duration-100 ease-out text-foreground cursor-pointer disabled:opacity-60"
            >
              {deleting ? <Loader2 className="animate-spin" /> : <Ellipsis />}
            </button>

            {menuOpen && (
              <div className="absolute right-0 top-11 z-20 min-w-40 rounded-control border border-border-base bg-surface-raised p-1 shadow-card">
                <button
                  type="button"
                  onClick={() => void handleDelete()}
                  disabled={deleting}
                  className="flex w-full items-center gap-2 rounded-md px-3 py-2 text-left text-sm font-medium text-red-600 hover:bg-red-50 dark:hover:bg-red-500/10 disabled:opacity-60"
                >
                  <Trash2 size={16} />
                  Apagar post
                </button>
              </div>
            )}
          </div>
          )}
        </div>
        {hasText &&
          (detailHref ? (
            // Link "esticado": cobre o texto todo e fica por baixo; só as hashtags
            // recebem o clique, para não haver <a> dentro de <a>.
            <div className="group relative">
              <Link
                href={detailHref}
                aria-label="Ver post"
                className="absolute inset-0"
              />
              <RichText
                text={post.content}
                overLink
                className="font-medium group-hover:underline"
              />
            </div>
          ) : (
            <div>
              <RichText text={post.content} className="font-medium" />
            </div>
          ))}
      </div>
      {postImages.length === 1 && (
        detailHref ? (
          <Link href={detailHref} className="w-full relative max-w-full max-h-96 aspect-video md:rounded-2xl overflow-hidden flex justify-center items-center">
            <Image
              className="object-contain"
              fill
              sizes="(max-width: 768px) 100vw, 768px"
              unoptimized={process.env.NODE_ENV === "development"}
              alt="Imagem da publicação"
              src={postImages[0]}
            />
          </Link>
        ) : (
          <div className="w-full relative max-w-full max-h-96 aspect-video md:rounded-2xl overflow-hidden flex justify-center items-center">
            <Image
              className="object-contain"
              fill
              sizes="(max-width: 768px) 100vw, 768px"
              unoptimized={process.env.NODE_ENV === "development"}
              alt="Imagem da publicação"
              src={postImages[0]}
            />
          </div>
        )
      )}
      {postGif && postGif.external_id && postGif.width && postGif.height && (
        <div className="px-3">
          <GifMedia
            id={postGif.external_id}
            width={postGif.width}
            height={postGif.height}
            href={detailHref}
          />
        </div>
      )}
      {postImages.length > 1 && (
        <div className="grid grid-cols-2 gap-2 px-3">
          {postImages.map((url, index) => (
            detailHref ? (
              <Link
                key={`${post.id}-image-${index}`}
                href={detailHref}
                className="relative h-40 overflow-hidden rounded-lg border border-border-base bg-background"
              >
                <Image
                  fill
                  className="object-cover"
                  sizes="(max-width: 768px) 50vw, 320px"
                  unoptimized={process.env.NODE_ENV === "development"}
                  alt={`Imagem ${index + 1} da publicação`}
                  src={url}
                />
              </Link>
            ) : (
              <div
                key={`${post.id}-image-${index}`}
                className="relative h-40 overflow-hidden rounded-lg border border-border-base bg-background"
              >
                <Image
                  fill
                  className="object-cover"
                  sizes="(max-width: 768px) 50vw, 320px"
                  unoptimized={process.env.NODE_ENV === "development"}
                  alt={`Imagem ${index + 1} da publicação`}
                  src={url}
                />
              </div>
            )
          ))}
        </div>
      )}
      <div className="flex flex-col gap-2 px-3">
        <PostActions
          postId={post.id}
          initialLikes={post.likes_count}
          initialLiked={post.liked_by_me}
          commentsCount={post.comments_count}
          repostsCount={post.reposts_count}
          commentHref={detailHref}
        />
      </div>
    </div>
  );
}
