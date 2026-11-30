"use client";

import dynamic from "next/dynamic";
import { Smile } from "lucide-react";
import { useCallback, useEffect, useId, useRef, useState } from "react";

// A biblioteca só é baixada no primeiro clique: este arquivo não importa nada
// dela além de tipos (o valor fica em EmojiPickerPanel).
const EmojiPickerPanel = dynamic(() => import("./EmojiPickerPanel"), {
  ssr: false,
  loading: () => (
    <div className="flex h-full min-h-40 items-center justify-center text-sm text-subtitle">
      Carregando emojis...
    </div>
  ),
});

type PickerTheme = "light" | "dark" | "auto";

// O tema do site fica em data-theme; sem ele, vale a preferência do sistema.
function currentTheme(): PickerTheme {
  const theme = document.documentElement.dataset.theme;
  if (theme === "dark" || theme === "light") return theme;
  return "auto";
}

type EmojiButtonProps = {
  onPick: (emoji: string) => void;
  disabled?: boolean;
};

export default function EmojiButton({ onPick, disabled }: EmojiButtonProps) {
  const [open, setOpen] = useState(false);
  const [theme, setTheme] = useState<PickerTheme>("auto");
  const wrapperRef = useRef<HTMLDivElement>(null);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const popoverId = useId();
  // Se a caixa for desabilitada (publicando) com o seletor aberto, ele some.
  const visible = open && !disabled;

  const close = useCallback(() => {
    setOpen(false);
    buttonRef.current?.focus();
  }, []);

  useEffect(() => {
    if (!open) return;

    function onKeyDown(event: KeyboardEvent) {
      if (event.key !== "Escape") return;
      // Dentro do diálogo do celular, o Esc fecharia o diálogo inteiro junto.
      event.preventDefault();
      event.stopPropagation();
      close();
    }
    function onPointerDown(event: PointerEvent) {
      if (!wrapperRef.current?.contains(event.target as Node)) setOpen(false);
    }

    document.addEventListener("keydown", onKeyDown, true);
    document.addEventListener("pointerdown", onPointerDown);
    return () => {
      document.removeEventListener("keydown", onKeyDown, true);
      document.removeEventListener("pointerdown", onPointerDown);
    };
  }, [open, close]);

  function toggle() {
    if (!open) setTheme(currentTheme());
    setOpen((value) => !value);
  }

  return (
    <div ref={wrapperRef} className="relative">
      <button
        ref={buttonRef}
        type="button"
        onClick={toggle}
        disabled={disabled}
        aria-label="Inserir emoji"
        aria-haspopup="dialog"
        aria-expanded={visible}
        aria-controls={visible ? popoverId : undefined}
        className="flex min-h-11 min-w-11 items-center justify-center rounded-sm border border-border-base text-foreground transition-all duration-150 ease-out hover:border-purple-600 hover:bg-purple-200 disabled:cursor-not-allowed disabled:opacity-50 dark:hover:border-purple-400 dark:hover:bg-purple-500/10"
      >
        <Smile size={18} className="text-purple-600 dark:text-purple-400" aria-hidden="true" />
      </button>

      {visible && (
        <div
          id={popoverId}
          role="dialog"
          aria-label="Escolher emoji"
          // No celular é uma folha presa à parte de baixo da tela (fixed escapa
          // do diálogo do botão flutuante); a partir de sm abre ao lado do botão.
          className="fixed inset-x-0 bottom-0 z-[60] flex max-h-[70dvh] justify-center rounded-t-card bg-surface p-2 shadow-card sm:absolute sm:inset-x-auto sm:bottom-auto sm:left-0 sm:top-full sm:mt-2 sm:rounded-card"
        >
          <EmojiPickerPanel theme={theme} onPick={onPick} />
        </div>
      )}
    </div>
  );
}
