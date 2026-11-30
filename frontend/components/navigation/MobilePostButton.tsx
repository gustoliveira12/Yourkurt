"use client";

import { PencilSimpleLineIcon, XIcon } from "@phosphor-icons/react";
import { usePathname } from "next/navigation";
import { useEffect, useId, useRef, useState, useSyncExternalStore } from "react";
import RightNavbar from "@/components/PostComposer";
import { POST_CREATED_EVENT, type Post } from "@/lib/hooks/usePosts";

// Botão flutuante do celular (como o do Twitter) que abre a caixa de post num
// diálogo. Só aparece abaixo de `sm`, junto com a barra inferior. Nas páginas
// de comunidade ele fica escondido: lá a própria página tem a caixa que publica
// na comunidade.
const MOBILE_QUERY = "(max-width: 639px)"; // abaixo do `sm` do Tailwind

function subscribeMobile(onChange: () => void) {
  const media = window.matchMedia(MOBILE_QUERY);
  media.addEventListener("change", onChange);
  return () => media.removeEventListener("change", onChange);
}

export default function MobilePostButton() {
  const pathname = usePathname();
  const dialogRef = useRef<HTMLDialogElement>(null);
  const [open, setOpen] = useState(false);
  const [status, setStatus] = useState("");
  const titleId = useId();

  useEffect(() => {
    if (!status) return;
    const timer = window.setTimeout(() => setStatus(""), 3000);
    return () => window.clearTimeout(timer);
  }, [status]);

  // O showModal foca o primeiro botão (fechar); quem abre quer escrever. O
  // conteúdo fica montado mesmo fechado (o perfil já está carregado e o
  // rascunho continua lá se a pessoa fechar sem publicar).
  useEffect(() => {
    if (!open) return;
    const frame = window.requestAnimationFrame(() => {
      dialogRef.current
        ?.querySelector<HTMLTextAreaElement>('textarea[aria-label="Escreva seu post"]')
        ?.focus();
    });
    return () => window.cancelAnimationFrame(frame);
  }, [open]);

  // No computador o botão não existe: nada de montar a caixa (e buscar o perfil)
  // à toa em todas as páginas.
  const isMobile = useSyncExternalStore(
    subscribeMobile,
    () => window.matchMedia(MOBILE_QUERY).matches,
    () => false,
  );

  if (!isMobile || pathname.startsWith("/c/")) return null;

  function openDialog() {
    setStatus("");
    setOpen(true);
    dialogRef.current?.showModal();
  }

  function closeDialog() {
    dialogRef.current?.close();
  }

  function handlePostCreated(post: Post) {
    // As listas abertas (feed, próprio perfil) acrescentam o post novo.
    window.dispatchEvent(new CustomEvent<Post>(POST_CREATED_EVENT, { detail: post }));
    closeDialog();
    setStatus("Post publicado.");
  }

  return (
    <>
      <button
        type="button"
        onClick={openDialog}
        aria-label="Criar post"
        aria-haspopup="dialog"
        className="sm:hidden fixed bottom-24 right-4 z-50 flex size-14 items-center justify-center rounded-full btn-gradient shadow-card hover:brightness-110 focus-visible:outline-2 focus-visible:outline-offset-2"
      >
        <PencilSimpleLineIcon size={26} weight="bold" aria-hidden="true" />
      </button>

      <p role="status" aria-live="polite" className="sr-only">
        {status}
      </p>

      <dialog
        ref={dialogRef}
        aria-labelledby={titleId}
        onClose={(e) => {
          // O "close" do <dialog> do GIF sobe até aqui (bubbling): só vale o do próprio diálogo.
          if (e.target === e.currentTarget) setOpen(false);
        }}
        onClick={(e) => {
          // Clique no fundo escuro (fora do conteúdo) fecha.
          if (e.target === e.currentTarget) closeDialog();
        }}
        className="sm:hidden m-0 mt-14 w-dvw max-w-none bg-transparent p-2 backdrop:bg-black/60"
      >
        <div className="flex flex-col gap-2">
          <div className="flex items-center justify-between rounded-card bg-surface px-4 py-2 shadow-card">
            <h2 id={titleId} className="text-base font-bold text-foreground">
              Novo post
            </h2>
            <button
              type="button"
              onClick={closeDialog}
              aria-label="Fechar"
              className="flex size-11 items-center justify-center rounded-full text-foreground hover:bg-background-raised"
            >
              <XIcon size={22} weight="bold" aria-hidden="true" />
            </button>
          </div>
          <RightNavbar onPostCreated={handlePostCreated} className="flex" fullWidth />
        </div>
      </dialog>
    </>
  );
}
