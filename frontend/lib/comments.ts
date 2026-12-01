// Árvore de comentários de um post: tipos, ordenação e caminho até um comentário.
// Sem estado de tela; o hook usePostComments e os componentes usam estas funções.

import type { ProfileTag } from "@/lib/profileTags";

export type CommentSort = "relevant" | "recent" | "oldest";

// Nível máximo com recuo; o que passa disso fica no 3º nível, com "respondendo a u/fulano".
export const MAX_VISUAL_DEPTH = 3;
// Respostas mostradas por ramo antes de "Ver mais N respostas".
export const REPLIES_PREVIEW = 3;

export type CommentMediaItem = {
  type: "image" | "gif";
  storage_path: string | null;
  external_id: string | null;
  width: number | null;
  height: number | null;
};

/** Uma linha de get_post_comments (RPC recriada em 20261201130000, com as tags). */
export type CommentRow = {
  id: string;
  parent_id: string | null;
  /** Nulo no marcador de comentário apagado. */
  user_id: string | null;
  created_at: string;
  deleted: boolean;
  content: string;
  likes_count: number;
  replies_count: number;
  liked_by_me: boolean;
  author_name: string | null;
  author_username: string | null;
  author_avatar_url: string | null;
  author_is_test: boolean | null;
  /** Nulo no marcador de comentário apagado. */
  author_tags: ProfileTag[] | null;
  media: CommentMediaItem[];
};

export type CommentNode = CommentRow & { children: CommentNode[] };

export function relevance(row: CommentRow): number {
  return row.likes_count + row.replies_count;
}

function time(row: CommentRow): number {
  return new Date(row.created_at).getTime();
}

function compareBy(sort: CommentSort, rank?: ReadonlyMap<string, number>) {
  return (a: CommentRow, b: CommentRow): number => {
    if (sort === "oldest") return time(a) - time(b);
    if (sort === "recent") return time(b) - time(a);
    // Mais relevantes; no empate, o mais recente primeiro.
    const score = (row: CommentRow) => rank?.get(row.id) ?? relevance(row);
    return score(b) - score(a) || time(b) - time(a);
  };
}

/**
 * Monta a árvore. A ordem escolhida vale em todos os níveis; os ids em
 * `pinnedIds` (comentários que a pessoa acabou de publicar) vêm primeiro
 * dentro da lista de irmãos. `rank` (opcional) congela a relevância usada na
 * ordenação, para a lista não se reordenar a cada curtida. Linha cujo pai não veio na lista (o limite da
 * RPC corta comentários) é tratada como de primeiro nível.
 */
export function buildCommentTree(
  rows: CommentRow[],
  sort: CommentSort,
  pinnedIds: string[],
  rank?: ReadonlyMap<string, number>,
): CommentNode[] {
  const nodes = new Map<string, CommentNode>();
  for (const row of rows) nodes.set(row.id, { ...row, children: [] });

  const roots: CommentNode[] = [];
  for (const node of nodes.values()) {
    const parent = node.parent_id ? nodes.get(node.parent_id) : undefined;
    (parent ? parent.children : roots).push(node);
  }

  const pinned = new Set(pinnedIds);
  const compare = compareBy(sort, rank);
  const order = (a: CommentNode, b: CommentNode) =>
    Number(pinned.has(b.id)) - Number(pinned.has(a.id)) || compare(a, b);

  const sortLevel = (list: CommentNode[]) => {
    list.sort(order);
    for (const node of list) sortLevel(node.children);
  };
  sortLevel(roots);
  return roots;
}

/** Ids do primeiro nível até o comentário `id`, inclusive; vazio se não existe. */
export function pathToComment(tree: CommentNode[], id: string): string[] {
  for (const node of tree) {
    if (node.id === id) return [node.id];
    const rest = pathToComment(node.children, id);
    if (rest.length > 0) return [node.id, ...rest];
  }
  return [];
}
