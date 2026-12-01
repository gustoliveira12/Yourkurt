import Link from "next/link";
import { Avatar } from "@/components/Avatar";
import { DevBadge } from "@/components/DevBadge";
import { YourkurtBadge } from "@/components/YourkurtBadge";
import { RichText } from "@/components/RichText";
import { CommunityBadge } from "@/components/communities/CommunityBadge";
import { communityHref } from "@/lib/communities";
import type { CommentHit } from "@/lib/hooks/useSearchFeed";
import { isMediaPlaceholder } from "@/lib/mediaPlaceholder";
import { profileHref } from "@/lib/profile";
import { hasYourkurtTag } from "@/lib/profileTags";

function timeAgo(dateStr: string): string {
  const diff = Math.floor((Date.now() - new Date(dateStr).getTime()) / 1000);
  if (diff < 60) return "Agora mesmo";
  if (diff < 3600) return `Há ${Math.floor(diff / 60)} min`;
  if (diff < 86400) return `Há ${Math.floor(diff / 3600)} h`;
  return `Há ${Math.floor(diff / 86400)} dias`;
}

const linkFocus =
  "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand";

// Comentário que apareceu como resultado da busca (como uma resposta na busca do Twitter).
// Não tem curtir nem repostar porque comentários não têm isso. Nenhum link fica dentro de outro.
export default function CommentResultCard({ comment }: { comment: CommentHit }) {
  const { author } = comment;
  const authorHref = profileHref(author.username);
  const postAuthorHref = profileHref(comment.post_author_username);
  const parentAuthorHref = profileHref(comment.reply_to?.username);
  const postHref = `/post/${comment.post_id}`;

  return (
    <article className="flex flex-col md:py-4 md:w-full md:rounded-card md:bg-surface md:shadow-card gap-2 w-full min-w-0">
      <div className="flex flex-col gap-3 px-3">
        <div className="flex gap-4 min-w-0">
          {authorHref ? (
            <Link href={authorHref} tabIndex={-1} aria-hidden="true" className="shrink-0">
              <Avatar src={author.avatar_url} />
            </Link>
          ) : (
            <div className="shrink-0">
              <Avatar src={author.avatar_url} />
            </div>
          )}
          <div className="flex flex-col min-w-0">
            <div className="flex items-center gap-2 min-w-0">
              <h2 className="text-lg font-bold text-foreground truncate">
                {authorHref ? (
                  <Link href={authorHref} className={`hover:underline ${linkFocus}`}>
                    {author.name}
                  </Link>
                ) : (
                  author.name
                )}
              </h2>
              {comment.author_badge && <CommunityBadge kind={comment.author_badge} />}
              {hasYourkurtTag(author.tags) && <YourkurtBadge />}
              {author.is_test_account && <DevBadge />}
            </div>
            <div className="flex gap-4 text-subtitle flex-wrap">
              <span>u/{author.username}</span>
              {comment.community && (
                <Link
                  href={communityHref(comment.community.slug)}
                  className={`hover:underline text-foreground-brand ${linkFocus}`}
                >
                  em c/{comment.community.slug}
                </Link>
              )}
              <span>{timeAgo(comment.created_at)}</span>
            </div>
          </div>
        </div>

        <p className="flex min-h-11 flex-wrap items-center gap-x-1 text-sm text-subtitle">
          <span className="inline-flex min-h-11 items-center gap-1">
            Respondendo a
            {comment.reply_to ? (
              comment.reply_to.username && parentAuthorHref ? (
                <Link href={parentAuthorHref} className={`inline-flex min-h-11 items-center font-bold text-foreground-brand hover:underline ${linkFocus}`}>
                  u/{comment.reply_to.username}
                </Link>
              ) : (
                <span className="font-bold">um comentário apagado</span>
              )
            ) : comment.post_author_team_name ? (
              <span className="inline-flex min-h-11 items-center font-bold">{comment.post_author_team_name}</span>
            ) : comment.post_author_username && postAuthorHref ? (
              <Link href={postAuthorHref} className={`inline-flex min-h-11 items-center font-bold text-foreground-brand hover:underline ${linkFocus}`}>
                u/{comment.post_author_username}
              </Link>
            ) : (
              <span className="font-bold">
                {comment.post_author_username ? `u/${comment.post_author_username}` : "uma publicação"}
              </span>
            )}
          </span>
          <span aria-hidden="true">·</span>
          <Link
            href={`${postHref}#comentario-${comment.id}`}
            className={`inline-flex min-h-11 items-center font-bold text-foreground-brand hover:underline ${linkFocus}`}
          >
            Ver publicação
          </Link>
        </p>

        {!isMediaPlaceholder(comment.content) && (
          <div>
            <RichText text={comment.content} className="font-medium" />
          </div>
        )}

        <div>
          <Link
            href={`${postHref}#responder`}
            className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full px-4 text-sm font-bold text-foreground hover:bg-background-raised ${linkFocus}`}
          >
            Responder
          </Link>
        </div>
      </div>
    </article>
  );
}
