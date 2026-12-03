"use client";

import { createClient } from "@/lib/supabase/client";
import { rowToPost, type Post, type PostCardRow } from "@/lib/posts";
import { useCallback, useEffect, useRef, useState } from "react";

const supabase = createClient();

const PAGE = 20;

// Um `null` (userId ou communityId) significa "ainda não buscar".
export type FeedSource =
  | { kind: "main" | "communities" | "following" }
  | { kind: "profile"; userId: string | null }
  | { kind: "community"; communityId: string | null };

function sourceKey(source: FeedSource): string | null {
  switch (source.kind) {
    case "profile":
      return source.userId ? `profile:${source.userId}` : null;
    case "community":
      return source.communityId ? `community:${source.communityId}` : null;
    default:
      return source.kind;
  }
}

function rpcFor(key: string): { name: string; args: Record<string, unknown> } {
  const [kind, id] = key.split(":");
  switch (kind) {
    case "profile":
      return { name: "get_profile_posts", args: { p_user_id: id } };
    case "community":
      return { name: "get_community_posts", args: { p_community_id: id } };
    case "communities":
      return { name: "get_feed_my_communities", args: {} };
    case "following":
      return { name: "get_feed_following", args: {} };
    default:
      return { name: "get_feed_main", args: {} };
  }
}

export function useFeed(source: FeedSource) {
  const key = sourceKey(source);
  const [posts, setPosts] = useState<Post[]>([]);
  const [loading, setLoading] = useState(true);
  // Chave a que `posts` pertence: no render em que a chave muda (antes do
  // efeito zerar a lista) os posts da fonte anterior não aparecem.
  const [postsKey, setPostsKey] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [hasMore, setHasMore] = useState(false);
  // `error` é só da primeira página (a lista não carregou). Falha em "Carregar
  // mais" vai em `loadMoreFailed`: a lista continua e o botão avisa.
  const [error, setError] = useState<string | null>(null);
  const [loadMoreFailed, setLoadMoreFailed] = useState(false);
  const [deletingPostId, setDeletingPostId] = useState<string | null>(null);
  const requestId = useRef(0);
  const cursor = useRef<{ key: string; id: string } | null>(null);
  // Posts publicados enquanto a primeira página da fonte atual carrega (null
  // fora disso). Quando a página chega, eles continuam no topo, sem repetir.
  const prependedDuringLoad = useRef<Post[] | null>(null);

  const fetchPage = useCallback(
    async (feedKey: string, before: { key: string; id: string } | null) => {
      const rpc = rpcFor(feedKey);
      const { data, error } = await supabase.rpc(rpc.name, {
        ...rpc.args,
        p_before_key: before?.key ?? null,
        p_before_id: before?.id ?? null,
        p_limit: PAGE,
      });
      if (error) throw error;
      return ((data as PostCardRow[] | null) ?? []).map(rowToPost);
    },
    [],
  );

  useEffect(() => {
    if (key === null) return;
    const currentRequest = ++requestId.current;
    cursor.current = null;
    prependedDuringLoad.current = [];
    /* eslint-disable react-hooks/set-state-in-effect */
    setLoading(true);
    setLoadingMore(false);
    setError(null);
    setLoadMoreFailed(false);
    setPosts([]);
    setPostsKey(key);
    setHasMore(false);
    /* eslint-enable react-hooks/set-state-in-effect */
    fetchPage(key, null)
      .then((page) => {
        if (currentRequest !== requestId.current) return;
        const last = page[page.length - 1];
        cursor.current = last ? { key: last.sort_key, id: last.id } : null;
        const prepended = prependedDuringLoad.current ?? [];
        prependedDuringLoad.current = null;
        const inPage = new Set(page.map((p) => p.id));
        setPosts([...prepended.filter((p) => !inPage.has(p.id)), ...page]);
        setHasMore(page.length === PAGE);
        setLoading(false);
      })
      .catch((e: { message?: string }) => {
        if (currentRequest !== requestId.current) return;
        // Os publicados durante a carga já estão em `posts` e ficam.
        prependedDuringLoad.current = null;
        setError(e.message ?? "Erro ao carregar os posts.");
        setLoading(false);
      });
    return () => {
      requestId.current += 1;
    };
  }, [key, fetchPage]);

  const loadMore = useCallback(async () => {
    if (key === null || loading || loadingMore || !hasMore || !cursor.current) return;
    const currentRequest = requestId.current;
    setLoadingMore(true);
    setLoadMoreFailed(false);
    try {
      const page = await fetchPage(key, cursor.current);
      if (currentRequest !== requestId.current) return;
      const last = page[page.length - 1];
      if (last) cursor.current = { key: last.sort_key, id: last.id };
      setPosts((prev) => {
        const seen = new Set(prev.map((p) => p.id));
        return [...prev, ...page.filter((p) => !seen.has(p.id))];
      });
      setHasMore(page.length === PAGE);
    } catch (e) {
      if (currentRequest !== requestId.current) return;
      console.error("Erro ao carregar mais posts:", e);
      setLoadMoreFailed(true);
    }
    if (currentRequest === requestId.current) setLoadingMore(false);
  }, [key, loading, loadingMore, hasMore, fetchPage]);

  const prependPost = useCallback((post: Post) => {
    const pending = prependedDuringLoad.current;
    if (pending && !pending.some((p) => p.id === post.id)) {
      prependedDuringLoad.current = [post, ...pending];
    }
    setPosts((prev) => (prev.some((p) => p.id === post.id) ? prev : [post, ...prev]));
  }, []);

  const deletePost = useCallback(
    async (postId: string) => {
      if (!postId || deletingPostId) return false;

      setDeletingPostId(postId);
      setError(null);

      const { error: deleteError } = await supabase.from("posts").delete().eq("id", postId);

      if (deleteError) {
        // Sem setError: o card já avisa a falha (onDelete devolve false). O
        // `error` do hook é da busca da lista.
        console.error("Erro ao apagar post:", deleteError);
        setDeletingPostId(null);
        return false;
      }

      if (prependedDuringLoad.current) {
        prependedDuringLoad.current = prependedDuringLoad.current.filter((post) => post.id !== postId);
      }
      setPosts((prev) => prev.filter((post) => post.id !== postId));
      setDeletingPostId(null);
      return true;
    },
    [deletingPostId],
  );

  const stale = key !== null && postsKey !== key;
  return {
    posts: stale ? [] : posts,
    loading: loading || stale,
    loadingMore,
    error,
    loadMoreFailed: loadMoreFailed && !stale,
    hasMore: hasMore && !stale,
    loadMore,
    prependPost,
    deletePost,
    deletingPostId,
  };
}
