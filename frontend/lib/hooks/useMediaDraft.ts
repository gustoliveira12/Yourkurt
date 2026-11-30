"use client";

import { useCallback, useMemo, useState } from "react";
import type { PickedGif } from "@/components/composer/GifPicker";

export const MAX_IMAGES = 4;
const ACCEPTED_TYPES = ["image/jpeg", "image/png", "image/webp"];

/**
 * Mídia em edição numa caixa de texto (post, comentário, resposta): até 4 fotos
 * JPEG, PNG ou WebP, ou 1 GIF; foto e GIF nunca juntos.
 * `label` entra nas mensagens de erro ("post", "comentário"...).
 */
export function useMediaDraft(label = "post") {
  const [images, setImages] = useState<File[]>([]);
  const [gif, setGifState] = useState<PickedGif | null>(null);

  const addImages = useCallback(
    (files: ArrayLike<File>): string | null => {
      const list = Array.from(files);
      if (list.length === 0) return null;
      if (gif) return "Um GIF não pode ser publicado junto com fotos.";

      const valid = list.filter((file) => ACCEPTED_TYPES.includes(file.type));
      if (valid.length === 0) return "Use fotos JPEG, PNG ou WebP.";

      const remaining = Math.max(0, MAX_IMAGES - images.length);
      if (remaining === 0) {
        return `Você pode enviar no máximo ${MAX_IMAGES} imagens por ${label}.`;
      }

      setImages((prev) => [...prev, ...valid.slice(0, remaining)]);
      return null;
    },
    [gif, images.length, label],
  );

  const removeImage = useCallback((index: number) => {
    setImages((prev) => prev.filter((_, i) => i !== index));
  }, []);

  const setGif = useCallback(
    (next: PickedGif | null) => {
      // Foto e GIF nunca juntos: com fotos escolhidas o GIF é ignorado.
      if (next && images.length > 0) return;
      setGifState(next);
    },
    [images.length],
  );

  const clear = useCallback(() => {
    setImages([]);
    setGifState(null);
  }, []);

  return useMemo(
    () => ({
      images,
      gif,
      addImages,
      removeImage,
      setGif,
      clear,
      hasMedia: images.length > 0 || gif !== null,
    }),
    [images, gif, addImages, removeImage, setGif, clear],
  );
}

export type MediaDraft = ReturnType<typeof useMediaDraft>;
