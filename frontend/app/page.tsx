"use client";
import { useCurrentProfile } from "@/lib/hooks/useCurrentProfile";
import { useFeed } from "@/lib/hooks/useFeed";
import { POST_CREATED_EVENT, type Post } from "@/lib/posts";
import LoadMoreButton from "@/components/feed/LoadMoreButton";
import FeedTabs, { type FeedTab } from "@/components/feed/FeedTabs";
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { Suspense, useEffect } from "react";
import PageAside from "@/components/navigation/NavBar";
import ProfileSidebar from "@/components/navigation/ProfileSidebar";
import PostCard from "@/components/UserPost";
import RightNavbar from "@/components/PostComposer";
import MobileNav from "@/components/navigation/MobileNav";
import MobileHeader from "@/components/navigation/MobileHeader";
import RightRail from "@/components/rightrail/RightRail";
import SearchBox from "@/components/rightrail/SearchBox";

const EMPTY_TEXT: Record<FeedTab, string> = {
  main: "Ainda não há posts nas comunidades.",
  communities: "Você ainda não entrou em nenhuma comunidade.",
  following: "Quem você segue ainda não postou nada.",
};

function tabFromParam(value: string | null): FeedTab {
  return value === "comunidades" ? "communities" : value === "seguindo" ? "following" : "main";
}

export default function Home() {
  return (
    <Suspense fallback={null}>
      <HomeContent />
    </Suspense>
  );
}

function HomeContent() {
  const tab = tabFromParam(useSearchParams().get("aba"));
  const { profile } = useCurrentProfile();
  const { posts, loading, loadingMore, error, loadMoreFailed, hasMore, loadMore, prependPost, deletePost, deletingPostId } =
    useFeed({ kind: tab });

  // Post criado pelo botão flutuante do celular: entra no topo da aba aberta, seja de perfil ou de comunidade.
  useEffect(() => {
    function onCreated(event: Event) {
      const post = (event as CustomEvent<Post>).detail;
      if (!post) return;
      prependPost(post);
    }
    window.addEventListener(POST_CREATED_EVENT, onCreated);
    return () => window.removeEventListener(POST_CREATED_EVENT, onCreated);
  }, [prependPost]);

  return (
    <div className="w-dvw min-h-dvh overflow-hidden relative flex h-screen items-center justify-center bg-background font-sans gap-2">
      <PageAside />
      <MobileHeader />
      <main className="overflow-auto h-dvh flex-1 w-full flex items-start justify-center pt-24 gap-6 sm:pt-12 xl:pr-4">
        <ProfileSidebar
          alt="Foto de perfil"
          size={1}
          name={profile?.name ?? "Carregando..."}
          at={profile?.username ?? "usuario"}
          src={profile?.avatarUrl ?? null}
          headerUrl={profile?.headerUrl}
        />
        <div className="flex min-w-0 max-w-174 flex-1 flex-col items-center md:gap-12 md:px-3">
          <div className="flex w-full flex-col gap-4">
            <h1 className="sr-only">Feed</h1>
            {/* Abaixo de xl (1280px) a coluna da direita some: a busca vai para o topo do feed. */}
            <div className="px-2 md:px-0 xl:hidden">
              <SearchBox />
            </div>
            {/* No celular a caixa sai do feed: quem posta usa o botão flutuante. */}
            <RightNavbar onPostCreated={prependPost} className="hidden sm:flex px-2 md:px-0" fullWidth />
            <FeedTabs active={tab} />
            {loading && (
              <p className="text-center text-foreground-muted py-8">Carregando posts...</p>
            )}
            {error && (
              <p className="text-center text-red-600 py-2 text-sm">{error}</p>
            )}
            {!loading && !error && posts.length === 0 && (
              <div className="flex flex-col items-center gap-3 py-8 text-center text-foreground-muted">
                <p>{EMPTY_TEXT[tab]}</p>
                {tab !== "following" && (
                  <Link
                    href="/communities"
                    className="inline-flex min-h-11 items-center font-bold text-foreground-brand underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
                  >
                    Explorar comunidades
                  </Link>
                )}
              </div>
            )}
            {posts.map((post) => (
              <PostCard
                key={post.id}
                post={post}
                canDelete={
                  post.user_id === profile?.id ||
                  (Boolean(profile?.isAdmin) && post.community_id !== null)
                }
                deleting={deletingPostId === post.id}
                onDelete={deletePost}
                detailHref={`/post/${post.id}`}
              />
            ))}
            <LoadMoreButton key={tab} onClick={() => void loadMore()} loading={loadingMore} failed={loadMoreFailed} hasMore={hasMore && !loading} />
          </div>
        </div>
        <RightRail />
      </main>
      <MobileNav />
    </div>
  );
}
