"use client";

import { Search, X } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { GIPHY_ID_PATTERN, gifUrls } from "@/lib/giphy";
import { usePrefersReducedMotion } from "@/lib/hooks/usePrefersReducedMotion";

export type PickedGif = { id: string; title: string; width: number; height: number };

type Status = "loading" | "ready" | "error" | "unavailable";

type GifResponse = { items: PickedGif[]; next_offset: number | null };

type GifPickerProps = {
  onPick: (gif: PickedGif) => void;
  onClose: () => void;
};

const DEBOUNCE_MS = 350;

export default function GifPicker({ onPick, onClose }: GifPickerProps) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const requestRef = useRef(0);
  const reduced = usePrefersReducedMotion();

  const [query, setQuery] = useState("");
  const [debounced, setDebounced] = useState("");
  const [items, setItems] = useState<PickedGif[]>([]);
  const [nextOffset, setNextOffset] = useState<number | null>(null);
  const [status, setStatus] = useState<Status>("loading");
  const [loadingMore, setLoadingMore] = useState(false);
  const [moreError, setMoreError] = useState(false);

  // Abre como modal (funciona também dentro do diálogo do botão flutuante).
  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;
    if (!dialog.open) dialog.showModal();
    inputRef.current?.focus();
    // Sem cleanup que feche o diálogo: o close() dispararia onClose e, no modo
    // estrito do dev, desmontaria o seletor. Ao desmontar, o diálogo sai do DOM.
  }, []);

  useEffect(() => {
    const timer = window.setTimeout(() => setDebounced(query.trim()), DEBOUNCE_MS);
    return () => window.clearTimeout(timer);
  }, [query]);

  // Cada busca ganha um número; respostas de buscas antigas são descartadas.
  const load = useCallback(async (q: string, offset: number, append: boolean) => {
    const requestId = ++requestRef.current;
    setMoreError(false);
    if (append) setLoadingMore(true);
    else setStatus("loading");

    try {
      const params = new URLSearchParams({ q, offset: String(offset) });
      const response = await fetch(`/api/gifs?${params.toString()}`);
      if (requestId !== requestRef.current) return;

      if (response.status === 503) {
        setItems([]);
        setNextOffset(null);
        setStatus("unavailable");
        return;
      }
      if (!response.ok) throw new Error("gifs_failed");

      const data = (await response.json()) as GifResponse;
      data.items = data.items.filter((item) => GIPHY_ID_PATTERN.test(item.id));
      if (requestId !== requestRef.current) return;

      setItems((current) => {
        if (!append) return data.items;
        const seen = new Set(current.map((item) => item.id));
        return [...current, ...data.items.filter((item) => !seen.has(item.id))];
      });
      setNextOffset(data.next_offset);
      setStatus("ready");
    } catch {
      if (requestId !== requestRef.current) return;
      // Ao carregar mais, a grade continua e o botão serve de nova tentativa.
      if (append) setMoreError(true);
      else {
        setItems([]);
        setStatus("error");
      }
    } finally {
      if (requestId === requestRef.current) setLoadingMore(false);
    }
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- busca ao digitar
    void load(debounced, 0, false);
  }, [debounced, load]);

  return (
    <dialog
      ref={dialogRef}
      aria-label="Escolher GIF"
      onClose={onClose}
      onClick={(event) => {
        // Clique no fundo escuro (fora do conteúdo) fecha.
        if (event.target === event.currentTarget) event.currentTarget.close();
      }}
      className="m-auto h-[min(36rem,85dvh)] w-[min(34rem,calc(100dvw-1rem))] flex-col overflow-hidden rounded-card bg-surface p-0 text-foreground shadow-card open:flex backdrop:bg-black/60"
    >
      <div className="flex items-center gap-2 border-b border-border-base p-3">
        <div className="relative flex-1">
          <Search
            size={16}
            aria-hidden="true"
            className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-subtitle"
          />
          <input
            ref={inputRef}
            type="search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            aria-label="Buscar GIFs"
            placeholder="Buscar GIFs"
            className="min-h-11 w-full rounded-control border border-border-base bg-background-raised pl-9 pr-3 text-foreground placeholder:text-subtitle"
          />
        </div>
        <button
          type="button"
          onClick={() => dialogRef.current?.close()}
          aria-label="Fechar"
          className="flex min-h-11 min-w-11 items-center justify-center rounded-full text-foreground hover:bg-background-raised"
        >
          <X size={20} aria-hidden="true" />
        </button>
      </div>

      <div className="min-h-0 flex-1 overflow-y-auto p-3" aria-busy={status === "loading"}>
        {status === "loading" && (
          <p role="status" className="py-8 text-center text-sm text-subtitle">
            Carregando GIFs...
          </p>
        )}
        {status === "unavailable" && (
          <p role="alert" className="py-8 text-center text-sm text-subtitle">
            GIFs indisponíveis no momento.
          </p>
        )}
        {status === "error" && (
          <div role="alert" className="flex flex-col items-center gap-3 py-8 text-center text-sm text-subtitle">
            <p>Não foi possível carregar os GIFs.</p>
            <button
              type="button"
              onClick={() => void load(debounced, 0, false)}
              className="min-h-11 min-w-11 rounded-control border border-border-base px-4 font-medium text-foreground hover:bg-background-raised"
            >
              Tentar de novo
            </button>
          </div>
        )}
        {status === "ready" && items.length === 0 && (
          <p className="py-8 text-center text-sm text-subtitle">Nenhum GIF encontrado.</p>
        )}

        {status === "ready" && items.length > 0 && (
          <>
            <ul className="grid grid-cols-2 gap-2 sm:grid-cols-3">
              {items.map((gif) => (
                <li key={gif.id}>
                  <button
                    type="button"
                    onClick={() => {
                      onPick(gif);
                      dialogRef.current?.close();
                    }}
                    className="block min-h-11 min-w-11 w-full overflow-hidden rounded-control border border-border-base bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2"
                  >
                    {/* eslint-disable-next-line @next/next/no-img-element */}
                    <img
                      src={reduced ? gifUrls(gif.id).still : gifUrls(gif.id).preview}
                      alt={gif.title || "GIF"}
                      loading="lazy"
                      referrerPolicy="no-referrer"
                      className="aspect-square w-full object-cover"
                    />
                  </button>
                </li>
              ))}
            </ul>
            {moreError && (
              <p role="alert" className="mt-3 text-center text-sm text-subtitle">
                Não foi possível carregar mais GIFs.
              </p>
            )}
            {nextOffset !== null && (
              <div className="mt-3 flex justify-center">
                <button
                  type="button"
                  onClick={() => void load(debounced, nextOffset, true)}
                  disabled={loadingMore}
                  className="min-h-11 min-w-11 rounded-control border border-border-base px-4 text-sm font-medium text-foreground hover:bg-background-raised disabled:opacity-50"
                >
                  {loadingMore ? "Carregando..." : moreError ? "Tentar de novo" : "Carregar mais"}
                </button>
              </div>
            )}
          </>
        )}
      </div>

      <div className="flex justify-end border-t border-border-base px-3 py-2">
        <span className="rounded-sm bg-black px-2 py-1 text-[11px] font-bold tracking-wide text-white">
          Powered by GIPHY
        </span>
      </div>
    </dialog>
  );
}
