import { createClient } from "@/lib/supabase/client";
import type { CommunityBadgeKind } from "@/lib/communities";

const supabase = createClient();

export type PostAuthor = {
  name: string;
  username: string;
  avatar_url: string | null;
  tags: string[];
};

export type PostMedia = {
  id: string;
  post_id: string;
  // Nulo nos GIFs: eles não ficam no Storage, só o id da GIPHY (external_id).
  storage_path: string | null;
  media_type: "image" | "video" | "gif";
  external_id?: string | null;
  width?: number | null;
  height?: number | null;
  created_at: string;
  public_url?: string;
};

// Disparado na janela quando um post é criado fora da página (botão flutuante
// do celular). As páginas que mostrariam o post o acrescentam no topo.
export const POST_CREATED_EVENT = "yourkurt:post-created";

// Linha devolvida pelo tipo post_card do banco (get_post_cards e os feeds).
export type PostCardRow = {
  id: string;
  user_id: string;
  author_team_page_id: string | null;
  community_id: string | null;
  content: string;
  created_at: string;
  sort_key: string;
  likes_count: number;
  comments_count: number;
  reposts_count: number;
  liked_by_me: boolean;
  author: PostAuthor | null;
  community: { name: string; slug: string } | null;
  author_badge: CommunityBadgeKind | null;
  media: PostMedia[] | null;
};

export type Post = {
  id: string;
  user_id: string;
  author_team_page_id: string | null;
  community_id: string | null;
  community: { name: string; slug: string } | null;
  author_badge: CommunityBadgeKind | null;
  content: string;
  media: PostMedia[];
  created_at: string;
  sort_key: string;
  likes_count: number;
  comments_count: number;
  reposts_count: number;
  liked_by_me: boolean;
  profiles: PostAuthor | null;
};

export function rowToPost(row: PostCardRow): Post {
  return {
    id: row.id,
    user_id: row.user_id,
    author_team_page_id: row.author_team_page_id,
    community_id: row.community_id,
    community: row.community,
    author_badge: row.author_badge,
    content: row.content,
    media: (row.media ?? []).map((item) => ({
      ...item,
      public_url: item.storage_path
        ? supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl
        : undefined,
    })),
    created_at: row.created_at,
    sort_key: row.sort_key,
    likes_count: row.likes_count,
    comments_count: row.comments_count,
    reposts_count: row.reposts_count,
    liked_by_me: row.liked_by_me,
    profiles: row.author ? { ...row.author, tags: row.author.tags ?? [] } : null,
  };
}

// Uma chamada só (máximo 50 ids). O que a pessoa não pode ver some do resultado.
export async function fetchPostCards(ids: string[]): Promise<Post[]> {
  if (ids.length === 0) return [];
  const { data, error } = await supabase.rpc("get_post_cards", { p_ids: ids });
  if (error) throw error;
  return ((data as PostCardRow[] | null) ?? []).map(rowToPost);
}
