"use client";

import { createClient } from "@/lib/supabase/client";
import { fetchCommunityBadges, type CommunityBadgeKind } from "@/lib/communities";
import { mapPosts, POST_SELECT, type Post, type RawPost } from "@/lib/hooks/usePosts";
import type { ProfileTag } from "@/lib/profileTags";
import { useCallback, useEffect, useRef, useState } from "react";

const supabase = createClient();

export type SearchFeedParams = {
  query: string;
  sort: "top" | "recent";
  people: "anyone" | "following";
  where: "anywhere" | "my_communities";
  mediaOnly: boolean;
};

export type CommentHit = {
  id: string;
  post_id: string;
  content: string;
  created_at: string;
  author: {
    name: string;
    username: string;
    avatar_url: string | null;
    is_test_account: boolean;
    tags: ProfileTag[];
  };
  // Quando é resposta: autor do comentário-pai, ou null se o pai foi apagado.
  reply_to: { username: string | null } | null;
  post_author_username: string | null;
  // Nome da equipe quando o post foi publicado por uma página de equipe.
  post_author_team_name: string | null;
  community: { name: string; slug: string } | null;
  author_badge: CommunityBadgeKind | null;
};

export type SearchItem =
  | { kind: "post"; post: Post }
  | { kind: "comment"; comment: CommentHit };

type FeedRow = { kind: "post" | "comment"; id: string; post_id: string; created_at: string };

type One<T> = T | T[] | null;
type RawAuthor = { name: string; username: string; avatar_url: string | null; is_test_account?: boolean | null; tags?: ProfileTag[] | null };
type RawComment = {
  id: string;
  post_id: string;
  user_id: string;
  parent_id: string | null;
  content: string;
  created_at: string;
  profiles: One<RawAuthor>;
  post: One<{
    id: string;
    community_id: string | null;
    author_team_page_id: string | null;
    team_page: One<{ name: string }>;
    profiles: One<{ username: string }>;
    community: One<{ name: string; slug: string }>;
  }>;
};

const PAGE = 20;
// A RPC limita o offset a 500; além disso a página se repetiria.
const TOP_MAX = 500;

const first = <T,>(value: One<T> | undefined): T | null =>
  Array.isArray(value) ? (value[0] ?? null) : (value ?? null);

const itemKey = (item: SearchItem) =>
  item.kind === "post" ? `post:${item.post.id}` : `comment:${item.comment.id}`;

// Carrega, em lote, os posts e comentários que a RPC apontou e devolve na ordem dela.
// O que a RLS esconder entre a busca e o carregamento é omitido.
async function loadItems(rows: FeedRow[]): Promise<SearchItem[]> {
  const postIds = rows.filter((r) => r.kind === "post").map((r) => r.id);
  const commentIds = rows.filter((r) => r.kind === "comment").map((r) => r.id);

  const [postsRes, commentsRes] = await Promise.all([
    postIds.length > 0
      ? supabase.from("posts").select<string, RawPost>(POST_SELECT).in("id", postIds)
      : Promise.resolve({ data: [] as RawPost[], error: null }),
    commentIds.length > 0
      ? supabase
          .from("comments")
          .select<string, RawComment>(
            "id, post_id, user_id, parent_id, content, created_at, profiles!comments_user_id_fkey(name, username, avatar_url, is_test_account, tags), post:posts!comments_post_id_fkey(id, community_id, author_team_page_id, team_page:team_pages(name), profiles(username), community:communities(name, slug))",
          )
          .in("id", commentIds)
          // Marcador de comentário apagado não é resultado.
          .is("deleted_at", null)
      : Promise.resolve({ data: [] as RawComment[], error: null }),
  ]);
  if (postsRes.error) throw postsRes.error;
  if (commentsRes.error) throw commentsRes.error;

  const posts = await mapPosts((postsRes.data as RawPost[] | null) ?? []);
  const postsById = new Map(posts.map((p) => [p.id, p]));

  const rawComments = (commentsRes.data as RawComment[] | null) ?? [];

  // Autores dos comentários-pai numa só consulta (sem N+1). Pai apagado vem com
  // user_id nulo e vira "um comentário apagado" na tela.
  const parentIds = Array.from(new Set(rawComments.flatMap((c) => (c.parent_id ? [c.parent_id] : []))));
  const parentAuthors = new Map<string, string | null>();
  if (parentIds.length > 0) {
    const { data: parents, error: parentsError } = await supabase
      .from("comments")
      .select<string, { id: string; deleted_at: string | null; profiles: One<{ username: string }> }>(
        "id, deleted_at, profiles!comments_user_id_fkey(username)",
      )
      .in("id", parentIds);
    if (parentsError) throw parentsError;
    for (const parent of parents ?? []) {
      parentAuthors.set(parent.id, parent.deleted_at ? null : (first(parent.profiles)?.username ?? null));
    }
  }
  // Etiquetas só para comentários em comunidade; se a RPC falhar, segue sem elas.
  let badges = new Map<string, CommunityBadgeKind>();
  const inCommunity = rawComments.filter((c) => first(c.post)?.community_id);
  if (inCommunity.length > 0) {
    try {
      badges = await fetchCommunityBadges(
        supabase,
        Array.from(new Set(inCommunity.map((c) => first(c.post)!.community_id as string))),
        Array.from(new Set(inCommunity.map((c) => c.user_id))),
      );
    } catch {
      badges = new Map();
    }
  }
  const commentsById = new Map<string, CommentHit>();
  for (const c of rawComments) {
    const author = first(c.profiles);
    const post = first(c.post);
    // Sem autor ou sem post visível não há o que mostrar.
    if (!author || !post) continue;
    commentsById.set(c.id, {
      id: c.id,
      post_id: c.post_id,
      content: c.content,
      created_at: c.created_at,
      author: {
        name: author.name,
        username: author.username,
        avatar_url: author.avatar_url,
        is_test_account: Boolean(author.is_test_account),
        tags: author.tags ?? [],
      },
      reply_to: c.parent_id ? { username: parentAuthors.get(c.parent_id) ?? null } : null,
      // Em post de equipe o autor é a equipe: o membro que escreveu não aparece.
      post_author_username: post.author_team_page_id ? null : (first(post.profiles)?.username ?? null),
      post_author_team_name: post.author_team_page_id ? (first(post.team_page)?.name ?? "uma equipe") : null,
      community: first(post.community),
      author_badge: post.community_id ? (badges.get(`${post.community_id}:${c.user_id}`) ?? null) : null,
    });
  }

  const items: SearchItem[] = [];
  for (const row of rows) {
    if (row.kind === "post") {
      const post = postsById.get(row.id);
      if (post) items.push({ kind: "post", post });
    } else {
      const comment = commentsById.get(row.id);
      if (comment) items.push({ kind: "comment", comment });
    }
  }
  return items;
}

// Resultados da busca: posts e comentários misturados, paginados por "carregar mais".
// `null` significa "ainda não buscar".
export function useSearchFeed(search: SearchFeedParams | null) {
  const [items, setItems] = useState<SearchItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadingMore, setLoadingMore] = useState(false);
  const [hasMore, setHasMore] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [deletingPostId, setDeletingPostId] = useState<string | null>(null);
  const requestId = useRef(0);
  const itemsRef = useRef<SearchItem[]>([]);
  useEffect(() => {
    itemsRef.current = items;
  }, [items]);
  // Quantos itens a busca já trouxe e o "agora" da primeira página (ordem estável em "top").
  const loadedCount = useRef(0);
  const searchNow = useRef<string | null>(null);
  const lastRow = useRef<FeedRow | null>(null);

  // O efeito depende dos valores primitivos, não do objeto, para não buscar a cada render.
  const query = search?.query ?? null;
  const sort = search?.sort ?? "top";
  const people = search?.people ?? "anyone";
  const where = search?.where ?? "anywhere";
  const mediaOnly = search?.mediaOnly ?? false;

  const fetchPage = useCallback(
    async (more: boolean) => {
      if (!more) searchNow.current = sort === "top" ? new Date().toISOString() : null;
      const last = lastRow.current;
      const { data, error } = await supabase.rpc("search_feed", {
        p_query: query,
        p_sort: sort,
        p_people: people,
        p_where: where,
        p_media_only: mediaOnly,
        p_before: more && sort === "recent" && last ? last.created_at : null,
        p_before_id: more && sort === "recent" && last ? last.id : null,
        p_offset: more && sort === "top" ? loadedCount.current : 0,
        p_now: searchNow.current,
        p_limit: PAGE,
      });
      if (error || !data) return { rows: null, items: null, error };
      const rows = data as FeedRow[];
      try {
        return { rows, items: await loadItems(rows), error: null };
      } catch (e) {
        return { rows: null, items: null, error: e as { message?: string } };
      }
    },
    [query, sort, people, where, mediaOnly],
  );

  const refetch = useCallback(async () => {
    if (query === null) return;
    const currentRequest = ++requestId.current;
    setLoading(true);
    setError(null);
    setItems([]);
    setHasMore(false);
    loadedCount.current = 0;
    lastRow.current = null;
    const result = await fetchPage(false);
    if (currentRequest !== requestId.current) return;
    if (!result.rows || !result.items) {
      setError(result.error?.message ?? "Erro ao buscar.");
      setLoading(false);
      return;
    }
    loadedCount.current = result.rows.length;
    lastRow.current = result.rows.length > 0 ? result.rows[result.rows.length - 1] : null;
    setItems(result.items);
    setHasMore(result.rows.length === PAGE);
    setLoading(false);
  }, [query, fetchPage]);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void refetch();
    return () => {
      requestId.current += 1;
    };
  }, [refetch]);

  const loadMore = useCallback(async () => {
    if (query === null || loading || loadingMore || !hasMore) return;
    const currentRequest = requestId.current;
    setLoadingMore(true);
    setError(null);
    const result = await fetchPage(true);
    if (currentRequest !== requestId.current) {
      setLoadingMore(false);
      return;
    }
    if (!result.rows || !result.items) {
      setError(result.error?.message ?? "Erro ao buscar.");
      setLoadingMore(false);
      return;
    }
    const { rows, items: more } = result;
    loadedCount.current += rows.length;
    if (rows.length > 0) lastRow.current = rows[rows.length - 1];
    setItems((prev) => {
      const seen = new Set(prev.map(itemKey));
      return [...prev, ...more.filter((i) => !seen.has(itemKey(i)))];
    });
    setHasMore(rows.length === PAGE && (sort !== "top" || loadedCount.current < TOP_MAX));
    setLoadingMore(false);
  }, [query, sort, fetchPage, loading, loadingMore, hasMore]);

  const deletePost = useCallback(
    async (postId: string) => {
      if (!postId || deletingPostId) return false;
      setDeletingPostId(postId);

      const { error: deleteError } = await supabase.from("posts").delete().eq("id", postId);
      if (deleteError) {
        // Sem setError: o card já avisa a falha; o `error` do hook é o da busca.
        console.error("Erro ao apagar post:", deleteError);
        setDeletingPostId(null);
        return false;
      }

      // Apagar o post leva os comentários dele junto. Na aba Principais a página
      // seguinte usa o total já carregado como offset, que recua um por item que saiu.
      const keep = (i: SearchItem) =>
        i.kind === "post" ? i.post.id !== postId : i.comment.post_id !== postId;
      const removed = itemsRef.current.filter((i) => !keep(i)).length;
      loadedCount.current = Math.max(0, loadedCount.current - removed);
      setItems((prev) => prev.filter(keep));
      setDeletingPostId(null);
      return true;
    },
    [deletingPostId],
  );

  return { items, loading, loadingMore, hasMore, loadMore, error, refetch, deletePost, deletingPostId };
}
