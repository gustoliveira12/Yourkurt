import Link from "next/link";
import type { ReactNode } from "react";
import { HASHTAG_PATTERN, hashtagHref, normalizeHashtag } from "@/lib/hashtags";

const MAX_LINKED_TAGS = 10;

// Links digitados no texto: com http(s):// ou começando por www.
const URL_PATTERN = /\b(?:https?:\/\/|www\.)[^\s<>"]+/giu;
// Pontuação que costuma fechar a frase e não faz parte do link.
const TRAILING_PUNCTUATION = /[.,;:!?'"…]+$/u;

type RichTextProps = {
  text: string;
  className?: string;
  // Quando o texto fica sobre um link "esticado" (cartão do feed), só as
  // hashtags e os links recebem cliques; o resto deixa o clique passar para o
  // link de baixo.
  overLink?: boolean;
};

// Tira do fim a pontuação e os parênteses que não foram abertos dentro do link,
// como em "(veja https://site.com/pagina)".
function trimUrl(raw: string): string {
  let url = raw.replace(TRAILING_PUNCTUATION, "");
  while (url.endsWith(")") || url.endsWith("]")) {
    const close = url.at(-1)!;
    const open = close === ")" ? "(" : "[";
    if (url.split(open).length >= url.split(close).length) break;
    url = url.slice(0, -1).replace(TRAILING_PUNCTUATION, "");
  }
  return url;
}

// Só http e https viram link; qualquer outra coisa fica como texto.
function safeHref(url: string): string | null {
  try {
    const parsed = new URL(/^https?:\/\//i.test(url) ? url : `https://${url}`);
    if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return null;
    if (!parsed.hostname.includes(".")) return null;
    return parsed.href;
  } catch {
    return null;
  }
}

export function RichText({ text, className = "", overLink = false }: RichTextProps) {
  const normalized = text.normalize("NFC");
  const parts: ReactNode[] = [];
  const clickable = overLink ? "relative pointer-events-auto" : "";
  // O banco guarda só as 10 primeiras hashtags distintas; as repetidas de uma já
  // linkada continuam linkadas e as novas além do limite ficam como texto.
  const linked = new Set<string>();

  // Hashtags num trecho de texto que não é link.
  function pushWithHashtags(segment: string, offset: number) {
    let last = 0;
    // Regex global com estado: usa uma cópia para não depender do lastIndex compartilhado.
    const pattern = new RegExp(HASHTAG_PATTERN.source, HASHTAG_PATTERN.flags);
    for (const match of segment.matchAll(pattern)) {
      const prefix = match[1];
      const display = match[2];
      const start = match.index + prefix.length;
      const tag = normalizeHashtag(display);
      if (!linked.has(tag) && linked.size >= MAX_LINKED_TAGS) continue;
      linked.add(tag);
      if (start > last) parts.push(segment.slice(last, start));
      parts.push(
        <Link
          key={`tag-${offset + start}`}
          href={hashtagHref(tag)}
          className={`text-foreground-brand hover:underline ${clickable}`}
        >
          #{display}
        </Link>,
      );
      last = start + 1 + display.length;
    }
    if (last < segment.length) parts.push(segment.slice(last));
  }

  // Primeiro separa os links, para um "#" dentro de um endereço não virar hashtag.
  let last = 0;
  for (const match of normalized.matchAll(URL_PATTERN)) {
    const url = trimUrl(match[0]);
    const href = safeHref(url);
    if (!href) continue;
    const start = match.index;
    if (start > last) pushWithHashtags(normalized.slice(last, start), last);
    parts.push(
      <a
        key={`url-${start}`}
        href={href}
        target="_blank"
        rel="noopener noreferrer nofollow ugc"
        className={`text-foreground-brand underline decoration-1 underline-offset-2 break-all hover:decoration-2 ${clickable}`}
      >
        {url}
        <span className="sr-only"> (abre em nova aba)</span>
      </a>,
    );
    last = start + url.length;
  }
  if (last < normalized.length) pushWithHashtags(normalized.slice(last), last);

  return (
    <span
      className={`whitespace-pre-wrap break-words ${overLink ? "pointer-events-none" : ""} ${className}`.trim()}
    >
      {parts}
    </span>
  );
}
