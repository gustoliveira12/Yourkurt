"use client";

import { createClient } from "@/lib/supabase/client";
import { useEffect, useState } from "react";

export type MyCommunity = { id: string; name: string; slug: string; is_official: boolean };

const supabase = createClient();

type CommunityRow = { id: string; name: string; slug: string; status: string; is_official: boolean };
type Row = { communities: CommunityRow | CommunityRow[] };

/**
 * Comunidades aprovadas em que a pessoa entrou, em ordem de nome ("Publicar em").
 * A oficial só entra com `includeOfficial` (quem pode postar nela), mesmo para
 * quem saiu dela: nesse caso é uma consulta a mais, só para quem pode postar.
 */
export function useMyCommunities(userId: string | null, { includeOfficial }: { includeOfficial: boolean }) {
  const [state, setState] = useState<{ key: string; communities: MyCommunity[] } | null>(null);
  const key = `${userId}:${includeOfficial}`;

  useEffect(() => {
    if (!userId) return;
    let cancelled = false;

    async function load(id: string) {
      const { data, error } = await supabase
        .from("community_memberships")
        .select("communities!inner(id, name, slug, status, is_official)")
        .eq("user_id", id)
        .eq("communities.status", "approved")
        .order("name", { referencedTable: "communities", ascending: true });

      let list: MyCommunity[] = error
        ? []
        : ((data ?? []) as unknown as Row[])
            .map((row) => (Array.isArray(row.communities) ? row.communities[0] : row.communities))
            .filter(Boolean)
            .map(({ id, name, slug, is_official }) => ({ id, name, slug, is_official }));

      if (!includeOfficial) {
        list = list.filter((item) => !item.is_official);
      } else if (!error && !list.some((item) => item.is_official)) {
        // Saiu da oficial, mas pode postar nela: busca a oficial à parte.
        const { data: official } = await supabase
          .from("communities")
          .select("id, name, slug")
          .eq("is_official", true)
          .eq("status", "approved")
          .maybeSingle();
        if (official) list.push({ ...official, is_official: true });
      }

      list.sort((a, b) => a.name.localeCompare(b.name, "pt-BR"));
      if (!cancelled) setState({ key: `${id}:${includeOfficial}`, communities: list });
    }

    void load(userId);
    return () => {
      cancelled = true;
    };
  }, [userId, includeOfficial]);

  const ready = state !== null && state.key === key;
  return { communities: ready ? state.communities : [], loading: !!userId && !ready };
}
