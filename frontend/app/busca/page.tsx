"use client";

import { Avatar } from "@/components/Avatar";
import { CommunityCard } from "@/components/communities/CommunityCard";
import { DevBadge } from "@/components/DevBadge";
import { YourkurtBadge } from "@/components/YourkurtBadge";
import MobileHeader from "@/components/navigation/MobileHeader";
import MobileNav from "@/components/navigation/MobileNav";
import PageAside from "@/components/navigation/NavBar";
import ProfileSidebar from "@/components/navigation/ProfileSidebar";
import RightRail from "@/components/rightrail/RightRail";
import SearchBox from "@/components/rightrail/SearchBox";
import TrendingList from "@/components/rightrail/TrendingList";
import SearchFilters, { type SearchFiltersValue } from "@/components/search/SearchFilters";
import CommentResultCard from "@/components/search/CommentResultCard";
import PostCard from "@/components/UserPost";
import type { Community } from "@/lib/communities";
import { useCurrentProfile } from "@/lib/hooks/useCurrentProfile";
import { useSearchFeed } from "@/lib/hooks/useSearchFeed";
import { profileHref } from "@/lib/profile";
import { hasYourkurtTag, type ProfileTag } from "@/lib/profileTags";
import { createClient } from "@/lib/supabase/client";
import { ArrowLeftIcon, FunnelSimpleIcon } from "@phosphor-icons/react";
import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useEffect, useId, useRef, useState } from "react";

const supabase = createClient();
const MIN_CHARS = 2;
const PER_PAGE = 20;

type Tab = "principais" | "recentes" | "pessoas" | "comunidades" | "midia";
const TABS: { id: Tab; label: string }[] = [
  { id: "principais", label: "Principais" },
  { id: "recentes", label: "Recentes" },
  { id: "pessoas", label: "Pessoas" },
  { id: "comunidades", label: "Comunidades" },
  { id: "midia", label: "Mídia" },
];
// Busca por hashtag só faz sentido em posts.
const HASHTAG_TABS: Tab[] = ["principais", "recentes", "midia"];

// Valor desconhecido na URL vira o padrão.
function parseTab(raw: string | null, hashtag: boolean): Tab {
  const found = TABS.find((t) => t.id === raw)?.id ?? "principais";
  return hashtag && !HASHTAG_TABS.includes(found) ? "principais" : found;
}
const parsePeople = (raw: string | null): SearchFiltersValue["people"] =>
  raw === "seguindo" ? "following" : "anyone";
const parseWhere = (raw: string | null): SearchFiltersValue["where"] =>
  raw === "comunidades" ? "my_communities" : "anywhere";

type ProfileHit = {
  id: string;
  name: string;
  username: string;
  avatar_url: string | null;
  is_test_account: boolean;
  tags: ProfileTag[] | null;
};

function Status({ children }: { children: React.ReactNode }) {
  return (
    <p role="status" className="px-2 py-10 text-center text-foreground-muted md:px-0">
      {children}
    </p>
  );
}

function ErrorState({ onRetry }: { onRetry: () => void }) {
  return (
    <div className="flex flex-col items-center gap-3 px-2 py-10 text-center md:px-0">
      <p role="alert" className="text-sm text-subtitle">
        Não foi possível buscar agora.
      </p>
      <button
        type="button"
        onClick={onRetry}
        className="rounded-full border border-border-base px-4 py-2 text-sm font-bold text-foreground hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
      >
        Tentar de novo
      </button>
    </div>
  );
}

type PostResultsProps = {
  query: string;
  sort: "top" | "recent";
  people: SearchFiltersValue["people"];
  where: SearchFiltersValue["where"];
  mediaOnly: boolean;
  currentUserId?: string;
  isAdmin: boolean;
};

// Montado com `key` dos parâmetros: cada busca nova começa do zero, sem resultados da anterior.
function PostResults({ query, sort, people, where, mediaOnly, currentUserId, isAdmin }: PostResultsProps) {
  const { items, loading, loadingMore, hasMore, loadMore, error, refetch, deletePost, deletingPostId } =
    useSearchFeed({ query, sort, people, where, mediaOnly });

  if (loading) return <Status>Buscando...</Status>;
  if (error && items.length === 0) return <ErrorState onRetry={() => void refetch()} />;
  if (items.length === 0) return <Status>Nenhum resultado para &quot;{query}&quot;.</Status>;

  return (
    <div className="flex flex-col gap-4">
      {items.map((item) =>
        item.kind === "post" ? (
          <PostCard
            key={`post:${item.post.id}`}
            post={item.post}
            canDelete={item.post.user_id === currentUserId || (isAdmin && item.post.community_id !== null)}
            deleting={deletingPostId === item.post.id}
            onDelete={deletePost}
            detailHref={`/post/${item.post.id}`}
          />
        ) : (
          <CommentResultCard key={`comment:${item.comment.id}`} comment={item.comment} />
        ),
      )}
      {error && <ErrorState onRetry={() => void loadMore()} />}
      {hasMore && !error && (
        <button
          type="button"
          onClick={() => void loadMore()}
          disabled={loadingMore}
          className="mx-auto rounded-full border border-border-base px-5 py-2 text-sm font-bold text-foreground hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand disabled:opacity-60"
        >
          {loadingMore ? "Carregando..." : "Carregar mais"}
        </button>
      )}
    </div>
  );
}

type ListState<T> = { items: T[] } | "error" | null;

function PeopleResults({ query, people }: { query: string; people: SearchFiltersValue["people"] }) {
  const [state, setState] = useState<ListState<ProfileHit>>(null);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let active = true;
    supabase.rpc("search_profiles", { p_query: query, p_limit: PER_PAGE, p_people: people }).then(({ data, error }) => {
      if (!active) return;
      if (error) {
        console.error("Erro na busca de perfis:", error);
        setState("error");
        return;
      }
      setState({ items: (data ?? []) as ProfileHit[] });
    });
    return () => {
      active = false;
    };
  }, [query, people, attempt]);

  if (state === null) return <Status>Buscando...</Status>;
  if (state === "error") {
    return (
      <ErrorState
        onRetry={() => {
          setState(null);
          setAttempt((n) => n + 1);
        }}
      />
    );
  }
  if (state.items.length === 0) return <Status>Nenhum resultado para &quot;{query}&quot;.</Status>;

  return (
    <ul className="flex flex-col gap-2">
      {state.items.map((p) => (
        <li key={p.id}>
          <Link
            href={profileHref(p.username) ?? "/"}
            className="flex items-center gap-3 rounded-card border border-border-base bg-surface p-4 hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
          >
            <Avatar src={p.avatar_url} name={p.name} decorative />
            <span className="min-w-0 flex-1">
              <span className="flex items-center gap-2">
                <span className="truncate font-bold text-foreground">{p.name}</span>
                {hasYourkurtTag(p.tags) && <YourkurtBadge />}
                {p.is_test_account && <DevBadge />}
              </span>
              <span className="block truncate text-sm text-subtitle">u/{p.username}</span>
            </span>
          </Link>
        </li>
      ))}
    </ul>
  );
}

function CommunityResults({
  query,
  where,
  userId,
}: {
  query: string;
  where: SearchFiltersValue["where"];
  userId?: string;
}) {
  const [state, setState] = useState<ListState<Community>>(null);
  const [attempt, setAttempt] = useState(0);
  const [memberIds, setMemberIds] = useState<ReadonlySet<string>>(new Set());

  useEffect(() => {
    let active = true;
    supabase
      .rpc("search_communities", { p_query: query, p_limit: PER_PAGE, p_where: where })
      .then(({ data, error }) => {
        if (!active) return;
        if (error) {
          console.error("Erro na busca de comunidades:", error);
          setState("error");
          return;
        }
        setState({ items: (data ?? []) as Community[] });
      });
    return () => {
      active = false;
    };
  }, [query, where, attempt]);

  // O id do usuário chega depois do perfil e só serve ao selo "Membro": fica num efeito
  // à parte para não repetir a busca. Se falhar, a lista aparece sem o selo.
  const items = state && state !== "error" ? state.items : null;
  useEffect(() => {
    if (!userId || !items || items.length === 0) return;
    let active = true;
    supabase
      .from("community_memberships")
      .select("community_id")
      .eq("user_id", userId)
      .in("community_id", items.map((c) => c.id))
      .then(({ data }) => {
        if (active) setMemberIds(new Set((data ?? []).map((m) => m.community_id as string)));
      });
    return () => {
      active = false;
    };
  }, [userId, items]);

  if (state === null) return <Status>Buscando...</Status>;
  if (state === "error") {
    return (
      <ErrorState
        onRetry={() => {
          setState(null);
          setAttempt((n) => n + 1);
        }}
      />
    );
  }
  if (state.items.length === 0) return <Status>Nenhum resultado para &quot;{query}&quot;.</Status>;

  return (
    <ul className="flex flex-col gap-2">
      {state.items.map((c) => (
        <li key={c.id}>
          <CommunityCard community={c} isMember={memberIds.has(c.id)} />
        </li>
      ))}
    </ul>
  );
}

function SearchPage() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const uid = useId();
  const { profile } = useCurrentProfile();
  const [filtersOpen, setFiltersOpen] = useState(false);
  const tabRefs = useRef<Partial<Record<Tab, HTMLButtonElement | null>>>({});

  const q = (searchParams.get("q") ?? "").trim();
  const isHashtag = q.startsWith("#");
  const tab = parseTab(searchParams.get("tab"), isHashtag);
  const people = parsePeople(searchParams.get("de"));
  const where = parseWhere(searchParams.get("onde"));
  const visibleTabs = isHashtag ? TABS.filter((t) => HASHTAG_TABS.includes(t.id)) : TABS;

  // Monta a URL mantendo q; o que está no padrão não aparece.
  function navigate(next: { tab?: Tab; people?: SearchFiltersValue["people"]; where?: SearchFiltersValue["where"] }) {
    const t = next.tab ?? tab;
    const pe = next.people ?? people;
    const w = next.where ?? where;
    const params = new URLSearchParams();
    if (q) params.set("q", q);
    if (t !== "principais") params.set("tab", t);
    if (pe === "following") params.set("de", "seguindo");
    if (w === "my_communities") params.set("onde", "comunidades");
    router.replace(`/busca?${params.toString()}`);
  }

  function onTabKeyDown(e: React.KeyboardEvent, index: number) {
    let target = -1;
    if (e.key === "ArrowRight") target = (index + 1) % visibleTabs.length;
    else if (e.key === "ArrowLeft") target = (index - 1 + visibleTabs.length) % visibleTabs.length;
    else if (e.key === "Home") target = 0;
    else if (e.key === "End") target = visibleTabs.length - 1;
    if (target < 0) return;
    e.preventDefault();
    const id = visibleTabs[target].id;
    tabRefs.current[id]?.focus();
    navigate({ tab: id });
  }

  function goBack() {
    if (window.history.length > 1) router.back();
    else router.push("/");
  }

  const filtersValue: SearchFiltersValue = { people, where };
  const onFiltersChange = (v: SearchFiltersValue) => navigate({ people: v.people, where: v.where });
  const tooShort = q.length > 0 && q.length < MIN_CHARS;
  const ready = q.length >= MIN_CHARS;
  const preserve: Record<string, string> = {};
  if (tab !== "principais") preserve.tab = tab;
  if (people === "following") preserve.de = "seguindo";
  if (where === "my_communities") preserve.onde = "comunidades";
  // A chave só leva os filtros que a aba usa: mudar um filtro irrelevante não busca de novo.
  const resultsKey =
    tab === "pessoas"
      ? `${q}|${tab}|${people}`
      : tab === "comunidades"
        ? `${q}|${tab}|${where}`
        : `${q}|${tab}|${people}|${where}`;
  const heading = q.length === 0 ? "Buscar" : isHashtag ? q : `Resultados para "${q}"`;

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
        <div className="flex min-w-0 max-w-174 flex-1 flex-col md:px-3 pb-24">
          <div className="flex items-center gap-2 px-2 pb-3 md:px-0">
            <button
              type="button"
              onClick={goBack}
              aria-label="Voltar"
              className="inline-flex size-10 shrink-0 items-center justify-center rounded-full text-foreground hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
            >
              <ArrowLeftIcon size={20} weight="bold" aria-hidden="true" />
            </button>
            <SearchBox key={q} defaultValue={q} preserveParams={preserve} />
          </div>

          <h1 className="truncate px-4 pb-3 text-xl font-black text-foreground md:px-1">{heading}</h1>

          {q.length > 0 && (
            <>
              <div
                role="tablist"
                aria-label="Tipos de resultado"
                className="mx-2 flex border-b border-border-base md:mx-0"
              >
                {visibleTabs.map((t, index) => {
                  const selected = t.id === tab;
                  return (
                    <button
                      key={t.id}
                      ref={(el) => {
                        tabRefs.current[t.id] = el;
                      }}
                      type="button"
                      role="tab"
                      id={`${uid}-tab-${t.id}`}
                      aria-selected={selected}
                      aria-controls={`${uid}-panel`}
                      tabIndex={selected ? 0 : -1}
                      onClick={() => navigate({ tab: t.id })}
                      onKeyDown={(e) => onTabKeyDown(e, index)}
                      className="relative flex-1 whitespace-nowrap px-1 py-3 text-xs font-bold hover:bg-background-raised focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-foreground-brand sm:text-sm"
                    >
                      <span className={selected ? "text-foreground" : "text-subtitle"}>{t.label}</span>
                      {selected && (
                        <span
                          aria-hidden="true"
                          className="absolute inset-x-1/4 bottom-0 h-1 rounded-full bg-foreground-brand"
                        />
                      )}
                    </button>
                  );
                })}
              </div>

              <div className="px-2 pt-3 md:px-0 xl:hidden">
                <button
                  type="button"
                  aria-expanded={filtersOpen}
                  aria-controls={`${uid}-filters`}
                  onClick={() => setFiltersOpen((o) => !o)}
                  className="inline-flex items-center gap-2 rounded-full border border-border-base px-4 py-2 text-sm font-bold text-foreground hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
                >
                  <FunnelSimpleIcon size={16} weight="bold" aria-hidden="true" />
                  Filtros
                </button>
                <div id={`${uid}-filters`} hidden={!filtersOpen} className="mt-3">
                  <SearchFilters value={filtersValue} onChange={onFiltersChange} />
                </div>
              </div>
            </>
          )}

          <div
            role={q.length > 0 ? "tabpanel" : undefined}
            id={`${uid}-panel`}
            aria-labelledby={q.length > 0 ? `${uid}-tab-${tab}` : undefined}
            className="pt-4"
          >
            {q.length === 0 && (
              <div className="mx-2 rounded-card bg-surface p-4 shadow-card md:mx-0">
                <TrendingList when="below-xl" />
              </div>
            )}
            {tooShort && <Status>Digite pelo menos 2 caracteres.</Status>}
            {ready && (tab === "pessoas" ? (
              <div className="px-2 md:px-0">
                <PeopleResults key={resultsKey} query={q} people={people} />
              </div>
            ) : tab === "comunidades" ? (
              <div className="px-2 md:px-0">
                <CommunityResults key={resultsKey} query={q} where={where} userId={profile?.id} />
              </div>
            ) : (
              <PostResults
                key={resultsKey}
                query={q}
                sort={tab === "principais" ? "top" : "recent"}
                people={people}
                where={where}
                mediaOnly={tab === "midia"}
                currentUserId={profile?.id}
                isAdmin={Boolean(profile?.isAdmin)}
              />
            ))}
          </div>
        </div>
        <RightRail
          showSearch={false}
          filters={q.length > 0 ? <SearchFilters value={filtersValue} onChange={onFiltersChange} /> : undefined}
        />
      </main>
      <MobileNav />
    </div>
  );
}

export default function BuscaPage() {
  // useSearchParams em página prerenderizada exige Suspense.
  return (
    <Suspense fallback={null}>
      <SearchPage />
    </Suspense>
  );
}
