import imageCompression from "browser-image-compression";
import { EXTENSION_BY_MIME } from "@/lib/mediaUpload";
import type { createClient } from "@/lib/supabase/client";

type SupabaseClient = ReturnType<typeof createClient>;

export type ProfileImageKind = "avatar" | "header";

const BUCKET_BY_KIND: Record<ProfileImageKind, string> = {
  avatar: "avatars",
  header: "headers",
};

/** Formato fora de JPG, PNG ou WebP (o Storage só aceita essas extensões). */
export class UnsupportedImageError extends Error {
  constructor() {
    super("unsupported_image");
  }
}

/**
 * Comprime e envia a foto ou a capa para `<bucket>/<id do usuário>/`.
 * A extensão vem do tipo real do arquivo, não do nome: uma foto salva como
 * `.jfif` pelo Windows é um JPEG e sobe como `.jpg`, que a policy do bucket aceita.
 * Devolve o caminho no bucket e a URL pública.
 */
export async function uploadProfileImage(
  supabase: SupabaseClient,
  userId: string,
  kind: ProfileImageKind,
  original: File,
): Promise<{ path: string; publicUrl: string }> {
  if (!EXTENSION_BY_MIME[original.type]) throw new UnsupportedImageError();

  const compressed = await imageCompression(original, {
    maxSizeMB: kind === "avatar" ? 0.5 : 1,
    maxWidthOrHeight: kind === "avatar" ? 512 : 1920,
    useWebWorker: true,
  });
  const extension = EXTENSION_BY_MIME[compressed.type] ?? "jpg";
  const path = `${userId}/${Date.now()}.${extension}`;
  const bucket = BUCKET_BY_KIND[kind];

  const { error } = await supabase.storage
    .from(bucket)
    .upload(path, compressed, { upsert: false, contentType: compressed.type });
  if (error) throw new Error(error.message);

  return { path, publicUrl: supabase.storage.from(bucket).getPublicUrl(path).data.publicUrl };
}
