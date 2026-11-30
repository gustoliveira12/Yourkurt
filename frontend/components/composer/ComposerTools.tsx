"use client";

import { Camera } from "lucide-react";
import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import type { ReactNode, RefObject } from "react";
import EmojiButton from "@/components/composer/EmojiButton";
import GifPicker from "@/components/composer/GifPicker";
import { MAX_CONTENT_LENGTH } from "@/lib/constants";
import { GIPHY_ID_PATTERN, gifUrls } from "@/lib/giphy";
import type { MediaDraft } from "@/lib/hooks/useMediaDraft";

type ComposerToolsProps = {
  draft: MediaDraft;
  textareaRef: RefObject<HTMLTextAreaElement | null>;
  /** Texto atual da caixa; o emoji é inserido nele, no cursor. */
  value: string;
  onChange: (next: string) => void;
  disabled?: boolean;
  /** Recebe a mensagem de erro (ou null ao limpar) das fotos e do emoji. */
  onError?: (message: string | null) => void;
  /** Como a caixa se chama nas mensagens ("post", "comentário"...). */
  label?: string;
  /** Ficam à direita da linha dos botões (ex.: o botão de publicar). */
  children?: ReactNode;
};

const TOOL_BUTTON =
  "justify-center min-h-11 min-w-11 text-sm font-medium flex border border-border-base text-foreground rounded-sm px-2 gap-2 items-center hover:bg-purple-200 hover:border-purple-600  dark:hover:border-purple-400 dark:hover:bg-purple-500/10 transition-all duration-150 ease-out disabled:opacity-50 disabled:cursor-not-allowed";

/**
 * Prévias de foto e GIF, botões Foto, GIF e Emoji e o seletor de GIF. Devolve
 * um fragmento: prévias, linha dos botões (com `children` à direita) e seletor.
 */
export default function ComposerTools({
  draft,
  textareaRef,
  value,
  onChange,
  disabled = false,
  onError,
  label = "post",
  children,
}: ComposerToolsProps) {
  const { images, gif, addImages, removeImage, setGif } = draft;
  const [gifPickerOpen, setGifPickerOpen] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const gifButtonRef = useRef<HTMLButtonElement | null>(null);
  const removeGifRef = useRef<HTMLButtonElement | null>(null);
  const gifPickedRef = useRef(false);
  // Posição do cursor guardada ao sair da caixa (o seletor de emoji tira o foco).
  const selectionRef = useRef({ start: 0, end: 0 });
  const pendingCursorRef = useRef<number | null>(null);

  const imagePreviews = useMemo(
    () => images.map((file) => ({ file, url: URL.createObjectURL(file) })),
    [images],
  );

  useEffect(() => {
    return () => {
      imagePreviews.forEach(({ url }) => {
        URL.revokeObjectURL(url);
      });
    };
  }, [imagePreviews]);

  // Acompanha a seleção da caixa: ao vivo enquanto ela tem o foco e ao sair dela.
  useEffect(() => {
    const textarea = textareaRef.current;
    if (!textarea) return;

    function remember() {
      const target = textareaRef.current;
      if (!target) return;
      selectionRef.current = { start: target.selectionStart, end: target.selectionEnd };
    }
    function onSelectionChange() {
      if (document.activeElement === textareaRef.current) remember();
    }

    textarea.addEventListener("blur", remember);
    document.addEventListener("selectionchange", onSelectionChange);
    return () => {
      textarea.removeEventListener("blur", remember);
      document.removeEventListener("selectionchange", onSelectionChange);
    };
  }, [textareaRef]);

  // Depois de inserir um emoji, o cursor vai para logo depois dele.
  useLayoutEffect(() => {
    const cursor = pendingCursorRef.current;
    if (cursor === null) return;
    pendingCursorRef.current = null;
    textareaRef.current?.setSelectionRange(cursor, cursor);
  }, [value, textareaRef]);

  function handleImageSelect(e: React.ChangeEvent<HTMLInputElement>) {
    const files = Array.from(e.target.files ?? []);
    e.target.value = "";
    if (files.length === 0) return;
    onError?.(addImages(files));
  }

  function insertEmoji(emoji: string) {
    // Com o foco na caixa vale a seleção ao vivo; senão, a guardada ao sair dela.
    const textarea = textareaRef.current;
    const live = textarea && document.activeElement === textarea;
    const selection = live
      ? { start: textarea.selectionStart, end: textarea.selectionEnd }
      : selectionRef.current;
    const start = Math.min(selection.start, value.length);
    const end = Math.min(Math.max(selection.end, start), value.length);
    const next = value.slice(0, start) + emoji + value.slice(end);

    if (next.length > MAX_CONTENT_LENGTH) {
      onError?.(`O ${label} pode ter no máximo ${MAX_CONTENT_LENGTH} caracteres.`);
      return;
    }

    const cursor = start + emoji.length;
    selectionRef.current = { start: cursor, end: cursor };
    if (next === value) {
      // Nada muda no texto (emoji igual à seleção): o efeito não rodaria.
      textarea?.setSelectionRange(cursor, cursor);
    } else {
      pendingCursorRef.current = cursor;
      onChange(next);
    }
    onError?.(null);
  }

  return (
    <>
      {imagePreviews.length > 0 && (
        <div className="grid grid-cols-2 gap-2">
          {imagePreviews.map(({ file, url }, index) => (
            <div key={`${file.name}-${index}`} className="relative overflow-hidden rounded-lg border border-border-base bg-background">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={url} alt={`Preview ${index + 1}`} className="h-32 w-full object-cover" />
              <button
                type="button"
                onClick={() => removeImage(index)}
                className="absolute right-2 top-2 flex min-h-11 min-w-11 items-center justify-center rounded-md bg-black/70 px-2 py-1 text-xs font-bold text-white"
              >
                Remover
              </button>
            </div>
          ))}
        </div>
      )}

      {gif && GIPHY_ID_PATTERN.test(gif.id) && (
        <div className="relative w-fit max-w-full overflow-hidden rounded-lg border border-border-base bg-background">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={gifUrls(gif.id).preview}
            alt={gif.title || "GIF escolhido"}
            width={gif.width}
            height={gif.height}
            referrerPolicy="no-referrer"
            className="block h-auto max-h-48 w-auto max-w-full object-contain"
          />
          <button
            ref={removeGifRef}
            type="button"
            onClick={() => setGif(null)}
            disabled={disabled}
            className="absolute right-2 top-2 flex min-h-11 min-w-11 items-center justify-center rounded-md bg-black/70 px-2 py-1 text-xs font-bold text-white disabled:opacity-50"
          >
            Remover
          </button>
        </div>
      )}

      <input
        ref={fileInputRef}
        type="file"
        accept="image/jpeg,image/png,image/webp"
        multiple
        className="hidden"
        onChange={handleImageSelect}
      />

      <div className="flex items-center justify-between gap-4">
        <div className="flex gap-2">
          <button
            type="button"
            onClick={() => fileInputRef.current?.click()}
            disabled={disabled || gif !== null}
            aria-label="Adicionar fotos"
            className={TOOL_BUTTON}
          >
            <Camera size={18} className="dark:text-purple-400 text-purple-600" />
            <span className="hidden md:flex">Foto</span>
          </button>
          <button
            ref={gifButtonRef}
            type="button"
            onClick={() => setGifPickerOpen(true)}
            disabled={disabled || images.length > 0 || gif !== null}
            aria-label="Adicionar GIF"
            aria-haspopup="dialog"
            className={TOOL_BUTTON}
          >
            <span aria-hidden="true" className="text-xs font-bold text-purple-600 dark:text-purple-400">
              GIF
            </span>
          </button>
          <EmojiButton onPick={insertEmoji} disabled={disabled} />
        </div>
        {children}
      </div>

      {gifPickerOpen && (
        <GifPicker
          onPick={(picked) => {
            gifPickedRef.current = true;
            setGif(picked);
          }}
          onClose={() => {
            setGifPickerOpen(false);
            // O botão GIF fica desabilitado depois da escolha: o foco vai para
            // "Remover". Sem escolha, volta para o botão que abriu o seletor.
            const wasPicked = gifPickedRef.current;
            gifPickedRef.current = false;
            window.requestAnimationFrame(() =>
              (wasPicked ? removeGifRef.current : gifButtonRef.current)?.focus(),
            );
          }}
        />
      )}
    </>
  );
}
