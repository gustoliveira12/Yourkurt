import { createClient } from "@/lib/supabase/server";
import { GIPHY_ID_PATTERN } from "@/lib/giphy";

export const runtime = "nodejs";

const PAGE_SIZE = 24;
const MAX_OFFSET = 4999;
const MAX_QUERY_LENGTH = 50;
const GIPHY_BASE = "https://api.giphy.com/v1/gifs";

type GiphyItem = {
  id?: unknown;
  title?: unknown;
  images?: { fixed_width?: { width?: unknown; height?: unknown } };
};

function json(body: unknown, status = 200, headers?: Record<string, string>) {
  return Response.json(body, { status, headers });
}

// A busca passa pelo servidor para a GIPHY não receber o IP de quem pesquisa
// nem ver a chave no navegador.
export async function GET(request: Request) {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return json({ error: "unauthorized" }, 401);

  const apiKey = process.env.GIPHY_API_KEY;
  if (!apiKey) return json({ error: "gifs_unavailable" }, 503);

  const params = new URL(request.url).searchParams;
  const q = (params.get("q") ?? "").trim().slice(0, MAX_QUERY_LENGTH);
  const rawOffset = Number.parseInt(params.get("offset") ?? "", 10);
  const offset = Number.isFinite(rawOffset) ? Math.min(Math.max(rawOffset, 0), MAX_OFFSET) : 0;

  const url = new URL(`${GIPHY_BASE}/${q ? "search" : "trending"}`);
  url.searchParams.set("api_key", apiKey);
  if (q) url.searchParams.set("q", q);
  url.searchParams.set("limit", String(PAGE_SIZE));
  url.searchParams.set("offset", String(offset));
  // PG: a rede é da empresa e tem aprendizes a partir de 14 anos.
  url.searchParams.set("rating", "pg");
  url.searchParams.set("lang", "pt");

  try {
    // Os "em alta" são iguais para todo mundo: ficam 10 min no cache de dados do
    // Next (só no servidor; a chave da GIPHY, que está na URL, não vai ao
    // navegador). A rota continua dinâmica porque lê os cookies de sessão acima.
    // Busca por texto nunca é cacheada.
    const res = await fetch(
      url,
      q
        ? { cache: "no-store", signal: AbortSignal.timeout(8000) }
        : { cache: "force-cache", next: { revalidate: 600 }, signal: AbortSignal.timeout(8000) },
    );
    // Limite de uso da GIPHY: a tela mostra "GIFs indisponíveis no momento.".
    if (res.status === 429) return json({ error: "gifs_unavailable" }, 503);
    if (!res.ok) return json({ error: "gifs_failed" }, 502);

    const payload = (await res.json()) as {
      data?: GiphyItem[];
      pagination?: { total_count?: number; count?: number; offset?: number };
    };

    const items = (payload.data ?? []).flatMap((item) => {
      const width = Number(item.images?.fixed_width?.width);
      const height = Number(item.images?.fixed_width?.height);
      if (
        typeof item.id !== "string" ||
        !GIPHY_ID_PATTERN.test(item.id) ||
        !Number.isInteger(width) ||
        !Number.isInteger(height) ||
        width < 1 ||
        height < 1 ||
        width > 4000 ||
        height > 4000
      ) {
        return [];
      }
      return [{ id: item.id, title: typeof item.title === "string" ? item.title : "", width, height }];
    });

    const pageOffset = payload.pagination?.offset ?? offset;
    const reached = pageOffset + (payload.pagination?.count ?? items.length);
    const total = payload.pagination?.total_count ?? 0;
    const nextOffset = reached < total && reached <= MAX_OFFSET && items.length > 0 ? reached : null;

    return json({ items, next_offset: nextOffset }, 200, {
      "Cache-Control": "private, max-age=300",
    });
  } catch {
    return json({ error: "gifs_failed" }, 502);
  }
}
