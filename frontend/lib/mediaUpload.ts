import imageCompression from "browser-image-compression";
import type { createClient } from "@/lib/supabase/client";

export const EXTENSION_BY_MIME: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
};

/**
 * Comprime as fotos (até 1 MB e 1920 px) e envia para
 * `post-images/<pathPrefix>/<timestamp>-<n>.<ext>`. Devolve os `storage_path`.
 * Se alguma falhar, apaga as que já subiram e lança o erro (sem deixar órfãs).
 */
export async function compressAndUploadImages(
  supabase: ReturnType<typeof createClient>,
  files: File[],
  pathPrefix: string,
): Promise<string[]> {
  const results = await Promise.allSettled(
    files.map(async (original, index) => {
      const compressed = await imageCompression(original, {
        maxSizeMB: 1,
        maxWidthOrHeight: 1920,
        useWebWorker: true,
      });

      const extension = EXTENSION_BY_MIME[compressed.type] ?? "jpg";
      const storagePath = `${pathPrefix}/${Date.now()}-${index}.${extension}`;

      const { error: uploadError } = await supabase.storage
        .from("post-images")
        .upload(storagePath, compressed, {
          upsert: false,
          contentType: compressed.type,
        });

      if (uploadError) throw new Error(uploadError.message);
      return storagePath;
    }),
  );

  const paths = results.flatMap((r) => (r.status === "fulfilled" ? [r.value] : []));
  if (paths.length < results.length) {
    if (paths.length > 0) await supabase.storage.from("post-images").remove(paths);
    throw new Error("Falha ao enviar as fotos.");
  }
  return paths;
}
