// Post só com mídia é gravado com este texto (a coluna content não aceita vazio).
// Na tela, o texto não deve aparecer. A busca (search_feed, na migration
// 20261128120300_search_comments.sql) usa o mesmo valor; mude os dois juntos.
export const MEDIA_PLACEHOLDER = "[midia]";

export function isMediaPlaceholder(content: string | null | undefined): boolean {
  return content === MEDIA_PLACEHOLDER;
}
