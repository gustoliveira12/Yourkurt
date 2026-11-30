"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { Pause, Play } from "lucide-react";
import { GIPHY_ID_PATTERN, gifUrls } from "@/lib/giphy";
import { usePrefersReducedMotion } from "@/lib/hooks/usePrefersReducedMotion";

const MAX_HEIGHT = 384; // 24rem, o mesmo teto das imagens dos posts

type GifMediaProps = {
  id: string;
  width: number;
  height: number;
  /** Quando presente, o GIF leva a essa página (como as imagens do post). */
  href?: string;
  className?: string;
};

// Fração do GIF que precisa estar na tela para ele tocar.
const VISIBLE_RATIO = 0.5;

// GIF da GIPHY num post. Não usa next/image: a otimização perderia a animação.
// Toca sozinho quando pelo menos metade dele está na tela e volta ao quadro
// parado quando sai (um <img> de GIF não tem pausa; trocar pelo quadro parado
// para a animação e o trabalho do navegador). Com "reduzir movimento" ligado,
// fica parado até a pessoa tocar no botão.
export default function GifMedia({ id, width, height, href, className = "" }: GifMediaProps) {
  const reduced = usePrefersReducedMotion();
  const [playing, setPlaying] = useState(false);
  const [inView, setInView] = useState(false);
  const boxRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const box = boxRef.current;
    if (!box) return;
    const observer = new IntersectionObserver(
      ([entry]) => setInView(entry.isIntersecting && entry.intersectionRatio >= VISIBLE_RATIO),
      { threshold: [0, VISIBLE_RATIO, 1] },
    );
    observer.observe(box);
    return () => observer.disconnect();
  }, [id]);

  // O id vem do banco; sem o padrão, nada de montar endereço com ele.
  if (!GIPHY_ID_PATTERN.test(id) || !(width > 0) || !(height > 0)) return null;

  const urls = gifUrls(id);
  const showStill = !inView || (reduced && !playing);
  const image = (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      src={showStill ? urls.still : urls.animated}
      alt="GIF"
      width={width}
      height={height}
      loading="lazy"
      decoding="async"
      referrerPolicy="no-referrer"
      className="block h-full w-full object-contain"
    />
  );

  return (
    <div
      ref={boxRef}
      // Reserva a caixa pela proporção real (sem pulo de layout e sem esticar):
      // a largura é limitada para que a altura nunca passe de 384px.
      style={{ aspectRatio: `${width} / ${height}`, width: `min(100%, ${(MAX_HEIGHT * width) / height}px)` }}
      className={`relative block overflow-hidden rounded-lg border border-border-base bg-background ${className}`}
    >
      {href ? (
        <Link href={href} className="block h-full w-full" aria-label="Abrir o post">
          {image}
        </Link>
      ) : (
        image
      )}
      <span className="pointer-events-none absolute left-2 top-2 rounded-sm bg-black/70 px-1.5 py-0.5 text-[10px] font-bold tracking-wide text-white">
        GIF
      </span>
      {reduced && (
        <button
          type="button"
          onClick={() => setPlaying((value) => !value)}
          className="absolute bottom-2 left-2 z-10 flex min-h-11 min-w-11 items-center justify-center gap-1.5 rounded-control bg-black/75 px-3 text-xs font-bold text-white hover:bg-black/90 focus-visible:outline-2 focus-visible:outline-offset-2"
        >
          {playing ? <Pause size={16} aria-hidden="true" /> : <Play size={16} aria-hidden="true" />}
          {playing ? "Pausar GIF" : "Reproduzir GIF"}
        </button>
      )}
    </div>
  );
}
