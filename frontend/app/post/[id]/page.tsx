"use client";

import MobileHeader from "@/components/navigation/MobileHeader";
import MobileNav from "@/components/navigation/MobileNav";
import PageAside from "@/components/navigation/NavBar";
import RightRail from "@/components/rightrail/RightRail";
import ProfileSidebar from "@/components/navigation/ProfileSidebar";
import { ProfileLink } from "@/components/ProfileLink";
import { Avatar } from "@/components/Avatar";
import { useCurrentProfile } from "@/lib/hooks/useCurrentProfile";
import PostActions from "@/components/PostActions";
import { useComments, type CommentItem } from "@/lib/hooks/useComments";
import GifMedia from "@/components/GifMedia";
import { type Post, type PostMedia } from "@/lib/hooks/usePosts";
import { createClient } from "@/lib/supabase/client";
import { MAX_CONTENT_LENGTH } from "@/lib/constants";
import { CommunityBadge } from "@/components/communities/CommunityBadge";
import { DevBadge } from "@/components/DevBadge";
import { communityHref, fetchCommunityBadges, type CommunityBadgeKind } from "@/lib/communities";
import { profileHref } from "@/lib/profile";
import {
  ArrowLeftIcon,
  CalendarDotsIcon,
  ChatCircleIcon,
  PaperPlaneRightIcon,
} from "@phosphor-icons/react";
import { ChevronLeft, ChevronRight, X } from "lucide-react";
import Image from "next/image";
import Link from "next/link";
import { useParams } from "next/navigation";
import { RichText } from "@/components/RichText";
import { isMediaPlaceholder } from "@/lib/mediaPlaceholder";
import { useEffect, useMemo, useRef, useState } from "react";

const supabase = createClient();



function timeAgo(dateStr: string): string {
  const diff = Math.floor((Date.now() - new Date(dateStr).getTime()) / 1000);
  if (diff < 60) return "Agora mesmo";
  if (diff < 3600) return `Há ${Math.floor(diff / 60)} min`;
  if (diff < 86400) return `Há ${Math.floor(diff / 3600)} h`;
  return `Há ${Math.floor(diff / 86400)} dias`;
}

function normalizeImages(post: Post | null) {
  if (!post) return [] as string[];

  return post.media.flatMap((item) => {
    if (item.media_type !== "image") return [];
    if (item.public_url) return [item.public_url];
    if (!item.storage_path) return [];
    return [supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl];
  });
}

type RawPostDetail = {
  id: string;
  user_id: string;
  author_team_page_id?: string | null;
  community_id?: string | null;
  community?: { name: string; slug: string } | { name: string; slug: string }[] | null;
  content: string;
  media?: PostMedia[] | null;
  created_at: string;
  likes_count: number;
  profiles:
    | {
        name: string;
        username: string;
        avatar_url: string | null;
        is_test_account?: boolean;
      }
    | Array<{
        name: string;
        username: string;
        avatar_url: string | null;
        is_test_account?: boolean;
      }>
    | null;
};

function mapCommentToItem(comment: CommentItem): CommentItem {
  return comment;
}

export default function PostDetailPage() {
  const params = useParams<{ id: string }>();
  const postId = Array.isArray(params.id) ? params.id[0] : params.id;
  const { profile } = useCurrentProfile();
  const replyRef = useRef<HTMLTextAreaElement>(null);
  const { comments, loading: commentsLoading, error: commentsError, addComment } =
    useComments(postId);
  const [post, setPost] = useState<Post | null>(null);
  const [loadingPost, setLoadingPost] = useState(true);
  const [postError, setPostError] = useState<string | null>(null);
  const [commentContent, setCommentContent] = useState("");
  const [submittingComment, setSubmittingComment] = useState(false);
  const [commentSubmitError, setCommentSubmitError] = useState<string | null>(null);
  const [viewerIndex, setViewerIndex] = useState<number | null>(null);
  const [viewerZoomed, setViewerZoomed] = useState(false);

  // Etiquetas do autor do post e dos comentaristas, sem derrubar a tela se a RPC falhar.
  const [badges, setBadges] = useState<Map<string, CommunityBadgeKind>>(new Map());
  const badgeCommunityId = post?.community_id ?? null;
  const badgeUserKey = [
    post?.user_id ?? "",
    ...Array.from(new Set(comments.map((comment) => comment.user_id))),
  ].join(",");
  useEffect(() => {
    if (!badgeCommunityId) {
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setBadges(new Map());
      return;
    }
    let cancelled = false;
    const userIds = badgeUserKey.split(",").filter(Boolean);
    fetchCommunityBadges(supabase, [badgeCommunityId], userIds)
      .then((result) => {
        if (!cancelled) setBadges(result);
      })
      .catch(() => {
        if (!cancelled) setBadges(new Map());
      });
    return () => {
      cancelled = true;
    };
  }, [badgeCommunityId, badgeUserKey]);
  const badgeFor = (userId: string) =>
    badgeCommunityId ? (badges.get(`${badgeCommunityId}:${userId}`) ?? null) : null;

  const postImages = useMemo(() => normalizeImages(post), [post]);
  const postGif = post?.media.find(
    (item) => item.media_type === "gif" && item.external_id && item.width && item.height,
  );

  // Âncoras vindas da busca: #comentario-<id> rola até o comentário e o destaca por
  // uns 2 s; #responder leva o foco à caixa de resposta. Roda quando a publicação e
  // os comentários terminam de carregar e de novo se só o hash mudar.
  const [highlightedId, setHighlightedId] = useState<string | null>(null);
  const ready = !loadingPost && !commentsLoading;
  useEffect(() => {
    if (!ready) return;
    function applyHash() {
      const hash = window.location.hash;
      if (hash === "#responder") {
        replyRef.current?.focus();
        return;
      }
      if (!hash.startsWith("#comentario-")) return;
      const id = hash.slice("#comentario-".length);
      const element = document.getElementById(`comentario-${id}`);
      if (!element) return;
      const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      element.scrollIntoView({ block: "center", behavior: reduceMotion ? "auto" : "smooth" });
      setHighlightedId(id);
    }
    applyHash();
    window.addEventListener("hashchange", applyHash);
    return () => window.removeEventListener("hashchange", applyHash);
  }, [ready]);
  useEffect(() => {
    if (!highlightedId) return;
    const timer = window.setTimeout(() => setHighlightedId(null), 2000);
    return () => window.clearTimeout(timer);
  }, [highlightedId]);

  useEffect(() => {
    async function loadPost() {
      if (!postId) {
        setPostError("Post não encontrado.");
        setLoadingPost(false);
        return;
      }

      setLoadingPost(true);
      setPostError(null);

      const { data, error } = await supabase
        .from("posts")
        .select(
          "id, user_id, author_team_page_id, community_id, content, created_at, likes_count, media:post_media(*), community:communities(name, slug), profiles(name, username, avatar_url, is_test_account)",
        )
        .eq("id", postId)
        .maybeSingle();

      if (error) {
        setPostError(error.message);
        setPost(null);
        setLoadingPost(false);
        return;
      }

      if (!data) {
        setPostError("Post não encontrado.");
        setPost(null);
        setLoadingPost(false);
        return;
      }

      const rawPost = data as RawPostDetail;
      let postAuthor =
        rawPost.profiles && Array.isArray(rawPost.profiles)
          ? rawPost.profiles[0]
          : rawPost.profiles;

      if (rawPost.author_team_page_id) {
        const { data: teamPageData } = await supabase
          .from("team_pages")
          .select("id, name, slug, avatar_url")
          .eq("id", rawPost.author_team_page_id)
          .maybeSingle();

        if (teamPageData) {
          postAuthor = {
            name: teamPageData.name,
            username: teamPageData.slug,
            avatar_url: teamPageData.avatar_url,
          };
        }
      }

      setPost({
        id: rawPost.id,
        user_id: rawPost.user_id,
        author_team_page_id: rawPost.author_team_page_id ?? null,
community_id: rawPost.community_id ?? null,
        community: Array.isArray(rawPost.community)
          ? (rawPost.community[0] ?? null)
          : (rawPost.community ?? null),
        author_badge: null,
        media:
          rawPost.media?.map((item) => ({
            ...item,
            public_url: item.storage_path
              ? supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl
              : undefined,
          })) ?? [],
        content: rawPost.content,
        created_at: rawPost.created_at,
        likes_count: rawPost.likes_count,
        profiles: postAuthor,
      });
      setLoadingPost(false);
    }

    void loadPost();
  }, [postId]);

  async function handleSubmitComment() {
    const trimmed = commentContent.trim();
    if (!trimmed || !post || !profile || submittingComment) return;

    setSubmittingComment(true);
    setCommentSubmitError(null);
    const supabase = createClient();

    const { data, error } = await supabase
      .from("comments")
      .insert({
        post_id: post.id,
        user_id: profile.id,
        content: trimmed,
      })
      .select("id, post_id, user_id, content, created_at, profiles(name, username, avatar_url, is_test_account)")
      .single();

    if (error) {
      setCommentSubmitError(error.message || "Erro ao publicar comentário.");
      setSubmittingComment(false);
      return;
    }

    const mappedComment = {
      id: data.id,
      post_id: data.post_id,
      user_id: data.user_id,
      content: data.content,
      created_at: data.created_at,
      profiles:
        data.profiles && Array.isArray(data.profiles) ? data.profiles[0] : data.profiles,
    } satisfies CommentItem;

    addComment(mapCommentToItem(mappedComment));
    setCommentContent("");
    setSubmittingComment(false);
  }

  const currentImage = viewerIndex !== null ? postImages[viewerIndex] : null;


  // Posts de equipe não têm link: ainda não existe tela de equipe.
  const postAuthorHref = post?.author_team_page_id ? null : profileHref(post?.profiles?.username);

  return (
    <div className="w-dvw min-h-dvh overflow-hidden relative flex h-screen items-center justify-center bg-background font-sans gap-4">
      <PageAside />
      <MobileHeader />

      <main className="overflow-auto h-dvh flex-1 w-full flex items-start justify-center pt-24 gap-4 sm:pt-12 xl:pr-4">
        {profile ? (
          <ProfileSidebar
            alt="Foto de perfil"
            size={1}
            name={profile.name}
            at={profile.username}
            src={profile.avatarUrl ?? null}
            headerUrl={profile.headerUrl}
          />
        ) : null}

        <section className="w-full min-w-0 max-w-3xl px-3 md:px-4 pb-24 sm:pb-10">
          <div className="rounded-card border border-border-base bg-surface shadow-card overflow-hidden">
            <div className="flex items-center gap-3 border-b border-border-base px-4 py-3">
              <Link href="/" className="inline-flex items-center gap-2 rounded-full px-3 py-2 text-sm font-semibold text-foreground hover:bg-background">
                <ArrowLeftIcon size={16} weight="bold" />
                Voltar
              </Link>
              <div>
                <h1 className="text-lg font-black text-foreground">Publicação</h1>
                <p className="text-sm text-subtitle">Veja os detalhes e comentários</p>
              </div>
            </div>

            {loadingPost ? (
              <div className="p-6 text-sm text-subtitle">Carregando publicação...</div>
            ) : postError ? (
              <div className="p-6 text-sm text-red-600">{postError}</div>
            ) : post ? (
              <article className="p-4 md:p-6 border-b border-border-base">
                <div className="flex items-start gap-3">
                  <ProfileLink
                    href={postAuthorHref}
                    tabIndex={-1}
                    aria-hidden="true"
                    className="shrink-0 rounded-full"
                  >
                    <Avatar src={post.profiles?.avatar_url} name={post.profiles?.name ?? "Usuário"} sizes="sm" />
                  </ProfileLink>
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
                      <h2 className="font-bold text-foreground">
                        <ProfileLink href={postAuthorHref} className="hover:underline">
                          {post.profiles?.name ?? "Usuário"}
                        </ProfileLink>
                      </h2>
                      {badgeFor(post.user_id) && <CommunityBadge kind={badgeFor(post.user_id)!} />}
                      {post.profiles?.is_test_account && <DevBadge />}
                      <span className="text-subtitle">u/{post.profiles?.username ?? "usuario"}</span>
                      {post.community && (
                        <Link
                          href={communityHref(post.community.slug)}
                          className="text-foreground-brand hover:underline"
                        >
                          em c/{post.community.slug}
                        </Link>
                      )}
                      <span className="text-subtitle">·</span>
                      <span className="text-subtitle">{timeAgo(post.created_at)}</span>
                    </div>
                    {!isMediaPlaceholder(post.content) && (
                      <p className="mt-3 text-foreground leading-relaxed">
                        <RichText text={post.content} />
                      </p>
                    )}
                  </div>
                </div>

                {postGif && postGif.external_id && postGif.width && postGif.height && (
                  <div className="mt-4">
                    <GifMedia id={postGif.external_id} width={postGif.width} height={postGif.height} />
                  </div>
                )}

                {postImages.length > 0 && (
                  <div className={postImages.length === 1 ? "mt-4" : "mt-4 grid gap-2 md:grid-cols-2"}>
                    {postImages.map((imageUrl, index) => (
                      <button
                        key={`${post.id}-viewer-${index}`}
                        type="button"
                        onClick={() => {
                          setViewerIndex(index);
                          setViewerZoomed(false);
                        }}
                        className={
                          postImages.length === 1
                            ? "relative aspect-video w-full overflow-hidden rounded-2xl border border-border-base bg-background"
                            : "relative aspect-square w-full overflow-hidden rounded-2xl border border-border-base bg-background"
                        }
                      >
                        <Image
                          fill
                          src={imageUrl}
                          alt={`Imagem ${index + 1} da publicação`}
                          className="object-cover transition-transform duration-300 hover:scale-[1.03]"
                          sizes="(max-width: 768px) 100vw, 720px"
                          unoptimized={process.env.NODE_ENV === "development"}
                        />
                      </button>
                    ))}
                  </div>
                )}

                <div className="mt-4 flex flex-wrap gap-4 text-sm text-subtitle">
                  <time dateTime={post.created_at} className="inline-flex items-center gap-1.5">
                    <CalendarDotsIcon size={16} weight="fill" aria-hidden="true" />
                    {new Date(post.created_at).toLocaleString("pt-BR", {
                      dateStyle: "short",
                      timeStyle: "short",
                    })}
                  </time>
                </div>

                <PostActions
                  key={post.id}
                  postId={post.id}
                  initialLikes={post.likes_count}
                  commentsCount={commentsLoading || commentsError ? undefined : comments.length}
                  onComment={() => replyRef.current?.focus()}
                  className="mt-5 border-t border-border-base pt-4"
                />
              </article>
            ) : null}

            <section className="border-b border-border-base p-4 md:p-6">
              <div className="flex items-start gap-3">
                <Avatar src={profile?.avatarUrl} name={profile?.name ?? "Seu perfil"} sizes="sm" />
                <div className="flex-1">
                  <textarea
                    ref={replyRef}
                    value={commentContent}
                    onChange={(e) => setCommentContent(e.target.value)}
                    placeholder="Publicar sua resposta"
                    aria-label="Sua resposta"
                    maxLength={MAX_CONTENT_LENGTH}
                    className="min-h-24 w-full resize-none rounded-2xl border border-border-base bg-background px-4 py-3 text-foreground placeholder:text-subtitle outline-none focus-visible:border-orange-400 focus-visible:ring-2 focus-visible:ring-orange-400/30"
                  />
                  <div className="mt-3 flex items-center justify-between gap-3">
                    <p className="text-xs text-subtitle">
                      {postImages.length > 0 ? "Dê duplo clique na imagem para ampliar." : ""}
                    </p>
                    <button
                      type="button"
                      onClick={() => void handleSubmitComment()}
                      disabled={!commentContent.trim() || submittingComment || !profile}
                      className="inline-flex items-center gap-2 rounded-full px-4 py-2 text-sm font-bold btn-gradient disabled:opacity-60"
                    >
                      <PaperPlaneRightIcon size={16} weight="fill" />
                      Responder
                    </button>
                  </div>
                  {commentSubmitError && (
                    <p className="mt-2 text-sm text-red-600">{commentSubmitError}</p>
                  )}
                </div>
              </div>
            </section>

            <section className="p-4 md:p-6">
              <div className="mb-4 flex items-center gap-2 text-sm font-bold uppercase tracking-wider text-subtitle">
                <ChatCircleIcon size={16} weight="fill" />
                Comentários
              </div>

              {commentsLoading ? (
                <div className="text-sm text-subtitle">Carregando comentários...</div>
              ) : commentsError ? (
                <div className="text-sm text-red-600">{commentsError}</div>
              ) : comments.length === 0 ? (
                <div className="text-sm text-subtitle">Ainda não há comentários.</div>
              ) : (
                <div className="flex flex-col gap-4">
                  {comments.map((comment) => (
                    <div
                      key={comment.id}
                      id={`comentario-${comment.id}`}
                      className={`flex scroll-mt-24 gap-3 rounded-2xl border border-border-base p-4 transition-colors motion-reduce:transition-none ${
                        highlightedId === comment.id ? "bg-background-raised" : "bg-background"
                      }`}
                    >
                      <ProfileLink
                        href={profileHref(comment.profiles?.username)}
                        tabIndex={-1}
                        aria-hidden="true"
                        className="shrink-0 rounded-full"
                      >
                        <Avatar src={comment.profiles?.avatar_url} name={comment.profiles?.name ?? "Usuário"} sizes="sm" />
                      </ProfileLink>
                      <div className="min-w-0 flex-1">
                        <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
                          <ProfileLink
                            href={profileHref(comment.profiles?.username)}
                            className="font-bold text-foreground hover:underline"
                          >
                            {comment.profiles?.name ?? "Usuário"}
                          </ProfileLink>
                          {badgeFor(comment.user_id) && <CommunityBadge kind={badgeFor(comment.user_id)!} />}
                          {comment.profiles?.is_test_account && <DevBadge />}
                          <span className="text-subtitle">u/{comment.profiles?.username ?? "usuario"}</span>
                          <span className="text-subtitle">·</span>
                          <span className="text-subtitle">{timeAgo(comment.created_at)}</span>
                        </div>
                        <p className="mt-2 text-sm leading-relaxed text-foreground">
                          <RichText text={comment.content} />
                        </p>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </section>
          </div>
        </section>
        <RightRail />
      </main>

      <MobileNav />

      {currentImage && (
        <div
          className="fixed inset-0 z-50 bg-black/80 backdrop-blur-sm"
          onClick={() => {
            setViewerIndex(null);
            setViewerZoomed(false);
          }}
        >
          <div
            className="flex h-full w-full items-center justify-center p-4"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="relative max-h-[92vh] max-w-[92vw]">
              <button
                type="button"
                onClick={() => {
                  setViewerIndex(null);
                  setViewerZoomed(false);
                }}
                className="absolute right-2 top-2 z-10 rounded-full bg-black/70 p-2 text-white"
              >
                <X size={18} />
              </button>
              {postImages.length > 1 && viewerIndex !== null && (
                <>
                  <button
                    type="button"
                    onClick={() => setViewerIndex((prev) => (prev === null ? prev : (prev - 1 + postImages.length) % postImages.length))}
                    className="absolute left-2 top-1/2 z-10 -translate-y-1/2 rounded-full bg-black/70 p-2 text-white"
                  >
                    <ChevronLeft size={18} />
                  </button>
                  <button
                    type="button"
                    onClick={() => setViewerIndex((prev) => (prev === null ? prev : (prev + 1) % postImages.length))}
                    className="absolute right-2 top-1/2 z-10 -translate-y-1/2 rounded-full bg-black/70 p-2 text-white"
                  >
                    <ChevronRight size={18} />
                  </button>
                </>
              )}
              <button
                type="button"
                onClick={() => setViewerZoomed((prev) => !prev)}
                onDoubleClick={() => setViewerZoomed((prev) => !prev)}
                className="relative max-h-[92vh] max-w-[92vw] overflow-hidden rounded-2xl outline-none"
              >
                <Image
                  src={currentImage}
                  alt="Imagem ampliada da publicação"
                  width={1600}
                  height={1600}
                  unoptimized={process.env.NODE_ENV === "development"}
                  className={`max-h-[92vh] max-w-[92vw] object-contain transition-transform duration-200 ${
                    viewerZoomed ? "scale-150 cursor-zoom-out" : "scale-100 cursor-zoom-in"
                  }`}
                />
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
