"use client";

import { hashtagHref } from "@/lib/hashtags";
import { createClient } from "@/lib/supabase/client";
import Link from "next/link";
import { useEffect, useId, useState, useSyncExternalStore } from "react";

type Trending = { tag: string; display: string; posts_count: number };

const supabase = createClient();

const XL_QUERY = "(min-width: 1280px)";
const CACHE_TTL_MS = 60_000;

// Cache do módulo: vale para todas as montagens, então navegar entre telas não
// repete a chamada dentro de 60 s. Chamadas simultâneas dividem a mesma requisição.
let cache: { at: number; items: Trending[] } | null = null;
let inflight: Promise<Trending[]> | null = null;

async function loadTrending(): Promise<Trending[]> {
  if (cache && Date.now() - cache.at < CACHE_TTL_MS) return cache.items;
  if (!inflight) {
    inflight = (async () => {
      const { data, error } = await supabase.rpc("get_trending_hashtags", { p_limit: 10 });
      if (error) throw error;
      const items = (data ?? []) as Trending[];
      cache = { at: Date.now(), items };
      return items;
    })().finally(() => {
      inflight = null;
    });
  }
  return inflight;
}

function useIsXl(): boolean {
  return useSyncExternalStore(
    (notify) => {
      const mql = window.matchMedia(XL_QUERY);
      mql.addEventListener("change", notify);
      return () => mql.removeEventListener("change", notify);
    },
    () => window.matchMedia(XL_QUERY).matches,
    () => false,
  );
}

type TrendingListProps = {
  // Onde esta instância existe: "xl" (coluna da direita), "below-xl" (no meio da
  // página, em telas menores) ou sempre. Fora da faixa nada é montado nem buscado.
  when?: "always" | "xl" | "below-xl";
};

// Assuntos do momento: as hashtags mais usadas (a janela de tempo é decidida no banco).
export default function TrendingList({ when = "always" }: TrendingListProps) {
  const isXl = useIsXl();
  const visible = when === "always" || (when === "xl" ? isXl : !isXl);
  if (!visible) return null;
  return <TrendingContent />;
}

function TrendingContent() {
  const titleId = useId();
  const [items, setItems] = useState<Trending[] | null>(null);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let cancelled = false;
    loadTrending().then(
      (result) => {
        if (!cancelled) setItems(result);
      },
      (error) => {
        if (cancelled) return;
        console.error("Erro ao carregar os assuntos do momento:", error);
        setFailed(true);
      },
    );
    return () => {
      cancelled = true;
    };
  }, []);

  return (
    <section aria-labelledby={titleId}>
      <h2 id={titleId} className="mb-3 text-lg font-black text-foreground">
        Assuntos do momento
      </h2>
      {failed ? (
        <p className="text-sm text-subtitle">Não foi possível carregar os assuntos agora.</p>
      ) : items === null ? (
        <p className="text-sm text-subtitle">Carregando...</p>
      ) : items.length === 0 ? (
        <p className="text-sm text-subtitle">Nenhum assunto em alta agora.</p>
      ) : (
        <ol className="flex flex-col">
          {items.map((item, index) => (
            <li key={item.tag}>
              <Link
                href={hashtagHref(item.tag)}
                className="flex items-baseline gap-3 rounded-lg px-2 py-2 hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
              >
                <span aria-hidden="true" className="w-5 shrink-0 text-sm font-bold text-subtitle">
                  {index + 1}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate font-bold text-foreground">#{item.display}</span>
                  <span className="block text-xs text-subtitle">
                    {item.posts_count} {item.posts_count === 1 ? "publicação" : "publicações"}
                  </span>
                </span>
              </Link>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}
