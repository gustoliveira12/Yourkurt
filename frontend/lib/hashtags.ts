import { normalizeSearch } from "@/lib/communities";

// Espelha public.extract_hashtags no banco: o "#" vem no começo do texto ou
// depois de um caractere que não é letra, dígito decimal (\p{Nd}, como o [[:alnum:]] do banco), "_" nem "/" (assim "site.com/#x"
// e "a#b" não contam), seguido de uma letra e mais 1 a 49 letras, números ou "_".
// O lookahead final ignora a sequência inteira se passar de 50, como o banco faz.
export const HASHTAG_PATTERN =
  /(^|[^\p{L}\p{Nd}_/])#(\p{L}[\p{L}\p{Nd}_]{1,49})(?![\p{L}\p{Nd}_])/gu;

export function normalizeHashtag(display: string): string {
  return normalizeSearch(display);
}

export function hashtagHref(tag: string): string {
  return `/busca?q=${encodeURIComponent("#" + tag)}`;
}
