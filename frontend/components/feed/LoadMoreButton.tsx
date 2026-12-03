"use client";

import { useEffect, useRef, useState } from "react";

const FAILED_TEXT = "Não foi possível carregar mais posts.";

type LoadMoreButtonProps = {
  onClick: () => void;
  loading: boolean;
  // Quando false o botão some, mas o componente continua montado: assim o aviso
  // falado da última página e o foco não se perdem. Use `key` para zerar o
  // componente ao trocar de lista.
  hasMore: boolean;
  // A última carga falhou: o aviso diz isso (em vez de "Mais posts
  // carregados.") e fica visível ao lado do botão, que continua para tentar de novo.
  failed?: boolean;
  // Elemento raiz: "li" quando o componente fica dentro de uma <ul>.
  as?: "div" | "li";
  className?: string;
};

// Botão do fim das listas paginadas. Desabilitado durante a carga; se tinha o
// foco, o devolve ao botão quando a carga termina (disabled tira o foco). Um
// aviso falado (role="status") conta o início e o fim da carga. Na última
// página o botão dá lugar a "Fim do feed.", que recebe o foco. Se a carga
// falha, o mesmo aviso mostra o erro na tela, abaixo do botão.
export default function LoadMoreButton({ onClick, loading, hasMore, failed = false, as: Root = "div", className }: LoadMoreButtonProps) {
  const ref = useRef<HTMLButtonElement>(null);
  const endRef = useRef<HTMLParagraphElement>(null);
  const hadFocus = useRef(false);
  const focusEnd = useRef(false);
  const loadingRef = useRef(loading);
  const wasLoading = useRef(false);
  const [announcement, setAnnouncement] = useState("");
  const [loadedMore, setLoadedMore] = useState(false);

  useEffect(() => {
    loadingRef.current = loading;
    if (loading) {
      wasLoading.current = true;
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setAnnouncement("Carregando...");
      return;
    }
    if (!wasLoading.current) return;
    wasLoading.current = false;
    if (failed) {
      setAnnouncement(FAILED_TEXT);
      if (hadFocus.current) ref.current?.focus();
      hadFocus.current = false;
      return;
    }
    setLoadedMore(true);
    setAnnouncement(hasMore ? "Mais posts carregados." : "Mais posts carregados. Fim do feed.");
    if (hadFocus.current) {
      if (hasMore) ref.current?.focus();
      else focusEnd.current = true;
      hadFocus.current = false;
    }
    // Só o fim da carga interessa; `hasMore` e `failed` vêm no mesmo render.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [loading]);

  const showEnd = !hasMore && loadedMore;
  const showFailed = failed && !loading && announcement === FAILED_TEXT;
  useEffect(() => {
    if (showEnd && focusEnd.current) {
      endRef.current?.focus();
      focusEnd.current = false;
    }
  }, [showEnd]);

  return (
    <Root className="contents" role={Root === "li" ? "presentation" : undefined}>
      {hasMore && (
        <button
          ref={ref}
          type="button"
          onClick={() => {
            hadFocus.current = true;
            onClick();
            // A carga começa de forma síncrona no clique. Se não começou (o
            // onClick saiu cedo), o foco não precisa voltar depois.
            setTimeout(() => {
              if (!loadingRef.current) hadFocus.current = false;
            }, 0);
          }}
          disabled={loading}
          aria-busy={loading}
          className={`mx-auto my-4 block w-fit min-h-11 min-w-44 cursor-pointer rounded-full border border-border-base bg-background-raised px-5 py-2 text-sm font-bold text-foreground hover:bg-surface focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand disabled:cursor-not-allowed disabled:opacity-60 ${className ?? ""}`}
        >
          {/* O texto do botão não é anunciado: quem avisa é a região abaixo. */}
          <span aria-hidden={loading}>{loading ? "Carregando..." : "Carregar mais"}</span>
        </button>
      )}
      {showEnd && (
        <p ref={endRef} tabIndex={-1} className="py-4 text-center text-sm text-foreground-muted outline-none">
          Fim do feed.
        </p>
      )}
      {/* Uma região só: o erro fica visível sem ser anunciado duas vezes. */}
      <span
        role="status"
        aria-live="polite"
        className={showFailed ? "block pb-4 text-center text-sm text-red-600" : "sr-only"}
      >
        {announcement}
      </span>
    </Root>
  );
}
