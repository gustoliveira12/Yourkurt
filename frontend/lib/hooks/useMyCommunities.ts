"use client";

import { createClient } from "@/lib/supabase/client";
import { useEffect, useState } from "react";

export type MyCommunity = { id: string; name: string; slug: string };

const supabase = createClient();

type Row = {
  communities: { id: string; name: string; slug: string; status: string } | { id: string; name: string; slug: string; status: string }[];
};

// Comunidades aprovadas em que a pessoa entrou, em ordem de nome ("Publicar em").
export function useMyCommunities(userId: string | null) {
  const [state, setState] = useState<{ userId: string; communities: MyCommunity[] } | null>(null);

  useEffect(() => {
    if (!userId) return;
    let cancelled = false;
    supabase
      .from("community_memberships")
      .select("communities!inner(id, name, slug, status)")
      .eq("user_id", userId)
      .eq("communities.status", "approved")
      .order("name", { referencedTable: "communities", ascending: true })
      .then(({ data, error }) => {
        if (cancelled) return;
        const list = error
          ? []
          : ((data ?? []) as unknown as Row[])
              .map((row) => (Array.isArray(row.communities) ? row.communities[0] : row.communities))
              .filter(Boolean)
              .map(({ id, name, slug }) => ({ id, name, slug }))
              .sort((a, b) => a.name.localeCompare(b.name, "pt-BR"));
        setState({ userId, communities: list });
      });
    return () => {
      cancelled = true;
    };
  }, [userId]);

  const ready = state !== null && state.userId === userId;
  return { communities: ready ? state.communities : [], loading: !!userId && !ready };
}
