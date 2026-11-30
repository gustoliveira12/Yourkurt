// O banco guarda só o id do GIF; os endereços são montados aqui.
// Mesmo padrão da constraint post_media_kind_check.
export const GIPHY_ID_PATTERN = /^[A-Za-z0-9]{5,64}$/;

export function gifUrls(id: string): { animated: string; still: string; preview: string } {
  const base = `https://media.giphy.com/media/${id}`;
  return {
    animated: `${base}/giphy.webp`,
    still: `${base}/giphy_s.gif`,
    preview: `${base}/200w.webp`,
  };
}
