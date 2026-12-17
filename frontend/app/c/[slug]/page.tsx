"use client";

import { Avatar } from "@/components/Avatar";
import { useConfirm } from "@/components/ConfirmDialog";
import MobileHeader from "@/components/navigation/MobileHeader";
import MobileNav from "@/components/navigation/MobileNav";
import PageAside from "@/components/navigation/NavBar";
import ProfileSidebar from "@/components/navigation/ProfileSidebar";
import RightNavbar from "@/components/PostComposer";
import RightRail from "@/components/rightrail/RightRail";
import PostCard from "@/components/UserPost";
import { OfficialBadge } from "@/components/communities/OfficialBadge";
import { ThemeBadge } from "@/components/communities/ThemeBadge";
import { canEditCommunity, canPostInOfficial, communityHref } from "@/lib/communities";
import { useCommunity } from "@/lib/hooks/useCommunity";
import { useCurrentProfile } from "@/lib/hooks/useCurrentProfile";
import { useFeed } from "@/lib/hooks/useFeed";
import LoadMoreButton from "@/components/feed/LoadMoreButton";
import Link from "next/link";
import { CheckIcon, CrownSimpleIcon, PencilSimpleIcon, SignOutIcon, SpinnerGapIcon } from "@phosphor-icons/react";
import { Suspense, useEffect, useState } from "react";
import { useParams, useSearchParams } from "next/navigation";

// Aviso depois de salvar em /c/<slug>/editar (vem em ?atualizada=1). Fica em
// um componente à parte porque useSearchParams pede Suspense.
function UpdatedNotice() {
  const searchParams = useSearchParams();
  const [shown, setShown] = useState(false);
  const flagged = searchParams.get("atualizada") === "1";

  useEffect(() => {
    if (!flagged) return;
    // Tira o parâmetro do endereço para recarregar a página não repetir o aviso.
    window.history.replaceState(null, "", window.location.pathname);
    // A região ao vivo já está na página, vazia; o texto entra depois, para os
    // leitores de tela anunciarem a mudança.
    // Sem limpar o timer: tirar o parâmetro muda `flagged` e refaria o efeito.
    window.setTimeout(() => setShown(true), 150);
  }, [flagged]);

  return (
    <p
      role="status"
      className={shown ? "mx-3 rounded-sm border border-border-base bg-background-raised p-3 text-sm text-foreground md:mx-0" : undefined}
    >
      {shown ? "Comunidade atualizada." : null}
    </p>
  );
}

export default function CommunityPage() {
  const { slug } = useParams<{ slug: string }>();
  const { profile } = useCurrentProfile();
  const { community, role, loading, notFound, error, busy, join, leave } = useCommunity(slug);
  const confirm = useConfirm();
  const {
    posts,
    loading: postsLoading,
    loadingMore,
    hasMore,
    loadMore,
    error: postsError,
    loadMoreFailed,
    prependPost,
    deletePost,
    deletingPostId,
  } = useFeed({ kind: "community", communityId: community?.id ?? null });

  const members = community
    ? `${community.members_count} ${community.members_count === 1 ? "membro" : "membros"}`
    : "";
  // Na oficial quem decide é a permissão de postar (o banco confere); nas outras, ser membro.
  const canPost =
    community?.status === "approved" &&
    (community.is_official ? canPostInOfficial(profile) : role !== null);
  const canEdit = community ? canEditCommunity(profile, community, role) : false;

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
        <div className="flex min-w-0 max-w-174 flex-1 flex-col items-center md:px-3 pb-24 sm:pb-10">
        <section className="flex w-full max-w-2xl flex-col gap-4">
          {loading && <p className="py-8 text-center text-subtitle">Carregando comunidade...</p>}

          {!loading && notFound && (
            <div className="rounded-card border border-border-base bg-surface p-6 text-center shadow-card">
              <h1 className="text-xl font-black text-foreground">Comunidade não encontrada.</h1>
              <Link
                href="/communities"
                className="mt-3 inline-block font-semibold text-foreground-brand underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
              >
                Ver comunidades
              </Link>
            </div>
          )}

          {!loading && !community && !notFound && error && (
            <p role="alert" className="py-8 text-center text-sm text-red-600">{error}</p>
          )}

          {community && (
            <>
              <Suspense fallback={null}>
                <UpdatedNotice />
              </Suspense>
              <div className="mx-3 overflow-hidden rounded-card border border-border-base bg-surface shadow-card md:mx-0">
                {community.header_url ? (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img src={community.header_url} alt="" className="h-32 w-full object-cover sm:h-40" />
                ) : (
                  <div aria-hidden="true" className="h-32 w-full bg-linear-to-l from-purple-600 to-purple-300 sm:h-40" />
                )}
                <div className="flex flex-col gap-3 px-5 pb-5">
                  <div className="flex flex-wrap items-start justify-between gap-x-3">
                    {community.avatar_url ? (
                      <Avatar src={community.avatar_url} name={community.name} decorative className="-mt-8" />
                    ) : (
                      <span
                        aria-hidden="true"
                        className="-mt-8 inline-flex size-16 shrink-0 items-center justify-center rounded-full border-4 border-surface bg-foreground-muted text-2xl font-bold text-foreground-inverted"
                      >
                        {community.name.charAt(0).toUpperCase()}
                      </span>
                    )}
                    <div className="ml-auto flex flex-wrap items-center justify-end gap-2 pt-3">
                    {canEdit && (
                      <Link
                        href={`${communityHref(community.slug)}/editar`}
                        className="inline-flex min-h-11 items-center gap-1.5 rounded-full border border-border-base bg-background-raised px-5 py-2 text-sm font-bold text-foreground hover:bg-surface focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
                      >
                        <PencilSimpleIcon size={16} weight="bold" aria-hidden="true" />
                        Editar comunidade
                      </Link>
                    )}
                    {role === "owner" ? (
                      <span
                        title="Você é o dono desta comunidade"
                        className="btn-gradient inline-flex items-center gap-1.5 rounded-full px-5 py-2 text-sm font-bold"
                      >
                        <CrownSimpleIcon size={16} weight="fill" aria-hidden="true" />
                        Dono
                      </span>
                    ) : community.status === "approved" && profile ? (
                      role ? (
                        <button
                          type="button"
                          onClick={async () => {
                            const confirmed = await confirm({
                              message: `Sair de c/${community.slug}?`,
                              confirmLabel: "Sair",
                              danger: true,
                            });
                            if (confirmed) void leave();
                          }}
                          disabled={busy}
                          aria-label={`Membro de c/${community.slug}. Ativar para sair da comunidade`}
                          className="group inline-flex min-w-52 items-center justify-center gap-1.5 rounded-full border border-border-base bg-background-raised px-5 py-2 text-sm font-bold text-foreground enabled:hover:border-red-700 enabled:hover:bg-red-600 enabled:hover:text-white enabled:focus-visible:border-red-700 enabled:focus-visible:bg-red-600 enabled:focus-visible:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-red-600 disabled:cursor-not-allowed disabled:opacity-60"
                          aria-busy={busy}
                        >
                          {busy ? (
                            <SpinnerGapIcon size={16} className="animate-spin" aria-hidden="true" />
                          ) : (
                            <>
                              <CheckIcon size={16} weight="bold" aria-hidden="true" className="group-enabled:group-hover:hidden group-enabled:group-focus-visible:hidden" />
                              <SignOutIcon size={16} weight="bold" aria-hidden="true" className="hidden group-enabled:group-hover:block group-enabled:group-focus-visible:block" />
                            </>
                          )}
                          <span className="group-enabled:group-hover:hidden group-enabled:group-focus-visible:hidden">Membro</span>
                          <span className="hidden group-enabled:group-hover:inline group-enabled:group-focus-visible:inline">Sair da comunidade</span>
                        </button>
                      ) : (
                        <button
                          type="button"
                          onClick={() => void join()}
                          disabled={busy}
                          aria-busy={busy}
                          className="btn-gradient inline-flex items-center gap-1.5 rounded-full px-5 py-2 text-sm font-bold hover:brightness-110 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand disabled:cursor-not-allowed disabled:opacity-60"
                        >
                          {busy && <SpinnerGapIcon size={16} className="animate-spin" aria-hidden="true" />}
                          Entrar
                        </button>
                      )
                    ) : null}
                    </div>
                  </div>
                  <div>
                    <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
                      <h1 className="min-w-0 break-words text-2xl font-black text-foreground">{community.name}</h1>
                      <ThemeBadge theme={community.theme} />
                      {community.is_official && <OfficialBadge />}
                    </div>
                    <p className="flex flex-wrap items-center gap-2 text-sm text-subtitle">
                      <span>c/{community.slug}</span>
                      <span>{members}</span>
                    </p>
                  </div>
                  {community.description && <p className="text-sm text-foreground">{community.description}</p>}
                  {community.status === "pending" && (
                    <p role="status" className="rounded-sm border border-border-base bg-background-raised p-3 text-sm text-foreground">
                      Aguardando aprovação de um administrador.
                    </p>
                  )}
                  {community.status === "rejected" && (
                    <p role="status" className="rounded-sm border border-border-base bg-background-raised p-3 text-sm text-foreground">
                      Pedido recusado: {community.rejection_reason}
                    </p>
                  )}
                  {error && <p role="alert" className="text-sm text-red-600">{error}</p>}
                </div>
              </div>

              {canPost && (
                <RightNavbar
                  onPostCreated={prependPost}
                  community={{ id: community.id, name: community.name, slug: community.slug, is_official: community.is_official }}
                  className="flex px-3 md:px-0"
                  fullWidth
                />
              )}

              {postsLoading && <p className="py-8 text-center text-foreground-muted">Carregando posts...</p>}
              {postsError && <p className="py-2 text-center text-sm text-red-600">{postsError}</p>}
              {!postsLoading && !postsError && posts.length === 0 && (
                <p className="py-8 text-center text-foreground-muted">Nenhum post ainda nesta comunidade.</p>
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
              <LoadMoreButton onClick={() => void loadMore()} loading={loadingMore} failed={loadMoreFailed} hasMore={hasMore && !postsLoading} />
            </>
          )}
        </section>
        </div>
        <RightRail />
      </main>
      <MobileNav />
    </div>
  );
}
