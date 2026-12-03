"use client";

import { Bookmark, Heart, MessageSquare, Repeat2 } from "lucide-react";
import Link from "next/link";
import clsx from "clsx";
import { useState } from "react";
import { useLikes } from "@/lib/hooks/useLikes";

type PostActionsProps = {
  postId: string;
  initialLikes: number;
  initialLiked: boolean;
  commentsCount: number;
  repostsCount: number;
  /** No feed: o balão de comentário leva à página do post. */
  commentHref?: string;
  /** Na página do post: o balão de comentário leva à caixa de resposta. */
  onComment?: () => void;
  className?: string;
};

// Curtir, comentar, repostar e salvar. Usado nos cards do feed e na página do
// post, para os dois terem os mesmos botões. Repost e salvar ainda ficam só no
// navegador (localStorage), como antes.
export default function PostActions({
  postId,
  initialLikes,
  initialLiked,
  commentsCount,
  repostsCount,
  commentHref,
  onComment,
  className,
}: PostActionsProps) {
  const [reposted, setReposted] = useState(() => {
    if (typeof window === "undefined") return false;
    return localStorage.getItem(`reposted-${postId}`) === "true";
  });
  const [bookmarked, setBookmarked] = useState(() => {
    if (typeof window === "undefined") return false;
    return localStorage.getItem(`bookmarked-${postId}`) === "true";
  });
  const { liked, likesCount, toggleLike } = useLikes(postId, initialLikes, initialLiked);

  const commentsLabel = `${commentsCount} ${commentsCount === 1 ? "comentário" : "comentários"}`;
  const commentClass = "flex min-h-11 min-w-11 gap-2 items-center justify-center text-foreground hover:text-zinc-600 cursor-pointer";

  function handleRepost() {
    const next = !reposted;
    setReposted(next);
    localStorage.setItem(`reposted-${postId}`, next.toString());
  }

  function handleBookmark() {
    const next = !bookmarked;
    setBookmarked(next);
    localStorage.setItem(`bookmarked-${postId}`, next.toString());
  }

  return (
    <div className={clsx("flex justify-between items-center", className)}>
      <div className="flex gap-6 items-center">
        <button
          type="button"
          onClick={() => void toggleLike()}
          aria-label={`${liked ? "Descurtir" : "Curtir"}, ${likesCount} ${likesCount === 1 ? "curtida" : "curtidas"}`}
          aria-pressed={liked}
          className={clsx(
            "flex min-h-11 min-w-11 gap-2 items-center justify-center group cursor-pointer transition-colors duration-150",
            liked
              ? "text-rose-500 hover:text-rose-600 [&_svg]:fill-rose-500"
              : "text-foreground dark:hover:text-rose-300 hover:text-rose-600",
          )}
        >
          <Heart aria-hidden="true" />
          <span aria-hidden="true">{likesCount}</span>
        </button>

        {commentHref ? (
          <Link href={commentHref} aria-label={`Comentar, ${commentsLabel}`} className={commentClass}>
            <MessageSquare aria-hidden="true" />
            <span aria-hidden="true">{commentsCount}</span>
          </Link>
        ) : onComment ? (
          <button
            type="button"
            onClick={onComment}
            aria-label={`Comentar, ${commentsLabel}`}
            className={commentClass}
          >
            <MessageSquare aria-hidden="true" />
            <span aria-hidden="true">{commentsCount}</span>
          </button>
        ) : (
          <span className="flex min-h-11 min-w-11 gap-2 items-center justify-center text-foreground">
            <MessageSquare aria-hidden="true" />
            <span className="sr-only">{commentsLabel}</span>
            <span aria-hidden="true">{commentsCount}</span>
          </span>
        )}

        <button
          type="button"
          onClick={handleRepost}
          aria-label={`Repostar, ${repostsCount} ${repostsCount === 1 ? "repost" : "reposts"}`}
          aria-pressed={reposted}
          className={clsx(
            "flex min-h-11 min-w-11 gap-2 items-center justify-center cursor-pointer",
            reposted
              ? "text-sky-500 fill-sky-500"
              : "text-foreground dark:hover:text-sky-200 hover:text-sky-600",
          )}
        >
          <Repeat2 aria-hidden="true" />
          <span aria-hidden="true">{repostsCount}</span>
        </button>
      </div>

      <button
        type="button"
        onClick={handleBookmark}
        aria-label={bookmarked ? "Remover dos salvos" : "Salvar post"}
        aria-pressed={bookmarked}
        className="flex min-h-11 min-w-11 items-center justify-center cursor-pointer px-3 text-foreground rounded-sm hover:bg-background-brand/15 hover:text-foreground-brand transition-all duration-150"
      >
        <Bookmark
          aria-hidden="true"
          className={clsx(bookmarked && "fill-background-brand text-foreground-brand")}
        />
      </button>
    </div>
  );
}
