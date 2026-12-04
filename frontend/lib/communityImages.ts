import type { createClient } from "@/lib/supabase/client";
import imageCompression from "browser-image-compression";

type SupabaseClient = ReturnType<typeof createClient>;

const BUCKET = "community-images";

const EXTENSION_BY_MIME: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
};

export type CommunityImageKind = "avatar" | "header";

/**
 * Comprime e envia a imagem para `community-images/<id da comunidade>/`.
 * Devolve a URL pública. Quem pode enviar é decidido pelo banco (policies do bucket).
 */
export async function uploadCommunityImage(
  supabase: SupabaseClient,
  communityId: string,
  kind: CommunityImageKind,
  original: File,
): Promise<string> {
  const compressed = await imageCompression(original, {
    maxSizeMB: kind === "avatar" ? 0.5 : 1,
    maxWidthOrHeight: kind === "avatar" ? 512 : 1920,
    useWebWorker: true,
  });
  const extension = EXTENSION_BY_MIME[compressed.type] ?? "jpg";
  const path = `${communityId}/${kind}-${Date.now()}.${extension}`;
  const { error } = await supabase.storage
    .from(BUCKET)
    .upload(path, compressed, { upsert: false, contentType: compressed.type });
  if (error) throw new Error(error.message);
  return supabase.storage.from(BUCKET).getPublicUrl(path).data.publicUrl;
}

/** Caminho no bucket, se a URL for um arquivo da pasta desta comunidade; senão, null. */
export function communityImagePath(url: string | null, communityId: string): string | null {
  if (!url) return null;
  const marker = `/${BUCKET}/`;
  const index = url.indexOf(marker);
  if (index === -1) return null;
  const path = decodeURIComponent(url.slice(index + marker.length).split("?")[0]);
  return path.startsWith(`${communityId}/`) ? path : null;
}

/** Apaga do Storage os arquivos (de URLs desta comunidade) que ficaram sem uso. */
export async function removeCommunityImages(
  supabase: SupabaseClient,
  communityId: string,
  urls: (string | null)[],
) {
  const paths = urls
    .map((url) => communityImagePath(url, communityId))
    .filter((path): path is string => path !== null);
  if (paths.length === 0) return;
  const { error } = await supabase.storage.from(BUCKET).remove(paths);
  if (error) throw new Error(error.message);
}
