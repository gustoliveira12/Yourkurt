import type { createClient } from "@/lib/supabase/client";

type SupabaseClient = ReturnType<typeof createClient>;

// Avatar e capa ficam em `<bucket>/<id do usuário>/<arquivo>`.
export const PROFILE_IMAGE_BUCKETS = ["avatars", "headers"] as const;

/**
 * Apaga os arquivos da pasta do usuário num bucket, menos `keepPath`.
 *
 * Usado ao trocar a foto (para a antiga não continuar pública pela URL) e ao
 * excluir a conta (LGPD: os dados pessoais saem junto com a conta).
 */
export async function removeUserFiles(
  supabase: SupabaseClient,
  bucket: string,
  userId: string,
  keepPath?: string,
) {
  const { data, error } = await supabase.storage.from(bucket).list(userId, { limit: 1000 });
  if (error) throw new Error(error.message);

  const paths = (data ?? [])
    .map((file) => `${userId}/${file.name}`)
    .filter((path) => path !== keepPath);
  if (paths.length === 0) return;

  const { error: removeError } = await supabase.storage.from(bucket).remove(paths);
  if (removeError) throw new Error(removeError.message);
}

const LIST_PAGE_SIZE = 100;

// Junta os caminhos de todos os arquivos sob `prefix`, descendo nas subpastas
// (no Storage, pasta é o item sem `id`). Só lista; apagar no meio da paginação
// deslocaria o `offset`.
async function listFilesRecursively(
  supabase: SupabaseClient,
  bucket: string,
  prefix: string,
): Promise<string[]> {
  const files: string[] = [];
  for (let offset = 0; ; offset += LIST_PAGE_SIZE) {
    const { data, error } = await supabase.storage
      .from(bucket)
      .list(prefix, { limit: LIST_PAGE_SIZE, offset });
    if (error) throw new Error(error.message);
    const page = data ?? [];
    for (const item of page) {
      const path = `${prefix}/${item.name}`;
      if (item.id === null) {
        files.push(...(await listFilesRecursively(supabase, bucket, path)));
      } else {
        files.push(path);
      }
    }
    if (page.length < LIST_PAGE_SIZE) return files;
  }
}

/**
 * Apaga tudo o que a pessoa tem sob `<userId>/` no bucket, em qualquer
 * subpasta (fotos de posts e de `comentarios/`). Usado ao excluir a conta.
 */
export async function removeUserFolder(
  supabase: SupabaseClient,
  bucket: string,
  userId: string,
) {
  const paths = await listFilesRecursively(supabase, bucket, userId);
  for (let i = 0; i < paths.length; i += LIST_PAGE_SIZE) {
    const { error } = await supabase.storage
      .from(bucket)
      .remove(paths.slice(i, i + LIST_PAGE_SIZE));
    if (error) throw new Error(error.message);
  }
}
