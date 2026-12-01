"use client";

import { createClient } from "@/lib/supabase/client";
import {
  buildCommentTree,
  type CommentMediaItem,
  type CommentRow,
  relevance,
  type CommentSort,
} from "@/lib/comments";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";

type CommentsState = {
  postId: string;
  rows: CommentRow[];
  error: string | null;
};

const NO_ROWS: CommentRow[] = [];

function makeRank(rows: CommentRow[]): ReadonlyMap<string, number> {
  return new Map(rows.map((row) => [row.id, relevance(row)]));
}

type RawRow = Omit<CommentRow, "media" | "likes_count" | "replies_count"> & {
  likes_count: number;
  replies_count: number;
  media: CommentMediaItem[] | null;
};

/**
 * Comentários de um post em árvore (RPC get_post_comments). `addComment` fixa o
 * comentário novo no topo da lista de irmãos até `setSort` ou `reload`.
 */
export function usePostComments(postId: string) {
  const [reloadKey, setReloadKey] = useState(0);
  const [state, setState] = useState<CommentsState | null>(null);
  const [sort, setSortState] = useState<CommentSort>("relevant");
  const [pinnedIds, setPinnedIds] = useState<string[]>([]);
  // Relevância congelada: curtir ou responder muda os números, mas a ordem só
  // muda em setSort ou reload.
  const [rank, setRank] = useState<ReadonlyMap<string, number> | null>(null);
  // Estado por post: ao trocar de post (navegação sem remontar), volta ao padrão.
  const [statePostId, setStatePostId] = useState(postId);
  if (statePostId !== postId) {
    setStatePostId(postId);
    setSortState("relevant");
    setPinnedIds([]);
    setRank(null);
  }
  const resnapshot = useRef(false);
  const likeBusy = useRef(new Set<string>());

  useEffect(() => {
    if (!postId) return;
    let active = true;
    createClient()
      .rpc("get_post_comments", { p_post_id: postId })
      .then(({ data, error }) => {
        if (!active) return;
        if (error) {
          setState((prev) => ({ postId, rows: prev?.postId === postId ? prev.rows : [], error: error.message }));
          return;
        }
        const rows = ((data ?? []) as RawRow[]).map((row) => ({
          ...row,
          media: row.media ?? [],
        }));
        setState({ postId, rows, error: null });
        if (resnapshot.current) {
          resnapshot.current = false;
          setRank(makeRank(rows));
        } else {
          setRank((prev) => prev ?? makeRank(rows));
        }
      });
    return () => {
      active = false;
    };
  }, [postId, reloadKey]);

  // Recarregar não esvazia a tela: só a primeira carga mostra "carregando".
  const current = state?.postId === postId ? state : null;
  const rows = current?.rows ?? NO_ROWS;

  const tree = useMemo(() => buildCommentTree(rows, sort, pinnedIds, rank ?? undefined),
    [rows, sort, pinnedIds, rank],
  );

  // Mexe nas linhas já carregadas sem perder o resultado atual.
  const patchRows = useCallback((update: (rows: CommentRow[]) => CommentRow[]) => {
    setState((prev) => prev && { ...prev, rows: update(prev.rows) });
  }, []);

  const setSort = useCallback(
    (next: CommentSort) => {
      setSortState(next);
      setPinnedIds([]);
      setRank(makeRank(rows));
    },
    [rows],
  );

  // Recarga que mantém o comentário fixado (usada depois de apagar).
  const refresh = useCallback(() => setReloadKey((n) => n + 1), []);

  const reload = useCallback(() => {
    setPinnedIds([]);
    resnapshot.current = true;
    setReloadKey((n) => n + 1);
  }, []);

  const addComment = useCallback(
    (row: CommentRow) => {
      patchRows((list) => [
        ...list.map((item) =>
          item.id === row.parent_id ? { ...item, replies_count: item.replies_count + 1 } : item,
        ),
        row,
      ]);
      setPinnedIds((ids) => [...ids, row.id]);
    },
    [patchRows],
  );

  /**
   * Apaga o comentário da própria pessoa. Comentário com respostas vira marcador
   * pelo trigger do banco e o delete afeta 0 linhas: só `error` é falha. Só depois
   * de apagar remove as fotos dele do Storage (erro de Storage é ignorado: não
   * pode deixar o comentário com fotos quebradas se o delete falhar). Depois
   * recarrega a árvore. Devolve a mensagem de erro, ou null.
   */
  const removeComment = useCallback(
    async (id: string): Promise<string | null> => {
      const supabase = createClient();
      const row = rows.find((item) => item.id === id);
      const paths = (row?.media ?? []).flatMap((item) =>
        item.type === "image" && item.storage_path ? [item.storage_path] : [],
      );
      const { error } = await supabase.from("comments").delete().eq("id", id);
      if (error) return error.message || "Não foi possível apagar o comentário.";
      if (paths.length > 0) {
        await supabase.storage.from("post-images").remove(paths).catch(() => undefined);
      }
      // Some na hora (ou vira marcador, se tem respostas); a recarga confirma depois.
      patchRows((list) => {
        const hasReplies = list.some((item) => item.parent_id === id);
        return list.flatMap((item) => {
          if (item.id === id) {
            return hasReplies
              ? [{ ...item, deleted: true, user_id: null, content: "", likes_count: 0,
                   liked_by_me: false, author_name: null, author_username: null,
                   author_avatar_url: null, author_is_test: null, author_tags: null, media: [] }]
              : [];
          }
          if (item.id === row?.parent_id) {
            return [{ ...item, replies_count: Math.max(0, item.replies_count - 1) }];
          }
          return [item];
        });
      });
      refresh();
      return null;
    },
    [rows, refresh, patchRows],
  );

  const toggleLike = useCallback(
    async (id: string): Promise<string | null> => {
      if (likeBusy.current.has(id)) return null;
      const target = rows.find((item) => item.id === id);
      if (!target || target.deleted) return null;
      likeBusy.current.add(id);

      const wasLiked = target.liked_by_me;
      const apply = (liked: boolean) =>
        patchRows((list) =>
          list.map((item) =>
            item.id === id
              ? {
                  ...item,
                  liked_by_me: liked,
                  likes_count: Math.max(0, item.likes_count + (liked ? 1 : -1)),
                }
              : item,
          ),
        );
      apply(!wasLiked);

      const supabase = createClient();
      let message: string | null = null;
      const { data } = await supabase.auth.getUser();
      if (!data.user) {
        message = "Entre na sua conta para curtir.";
      } else if (wasLiked) {
        const { error } = await supabase
          .from("comment_reactions")
          .delete()
          .eq("comment_id", id)
          .eq("user_id", data.user.id);
        if (error) message = error.message;
      } else {
        const { error } = await supabase
          .from("comment_reactions")
          .insert({ comment_id: id, user_id: data.user.id });
        if (error) message = error.message;
      }
      if (message) apply(wasLiked);
      likeBusy.current.delete(id);
      return message ? "Não foi possível atualizar a curtida." : null;
    },
    [rows, patchRows],
  );

  return {
    tree,
    count: rows.filter((row) => !row.deleted).length,
    loading: Boolean(postId) && !current,
    error: current?.error ?? null,
    hasRows: rows.length > 0,
    sort,
    setSort,
    reload,
    addComment,
    removeComment,
    toggleLike,
  };
}
