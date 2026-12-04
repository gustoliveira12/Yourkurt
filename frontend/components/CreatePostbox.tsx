"use client";

import { MEDIA_PLACEHOLDER } from "@/lib/mediaPlaceholder";
import { Send } from "lucide-react";
import ComposerTools from "@/components/composer/ComposerTools";
import { useMediaDraft } from "@/lib/hooks/useMediaDraft";
import { compressAndUploadImages } from "@/lib/mediaUpload";
import { Avatar } from "./Avatar";
import { useMemo, useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { MAX_CONTENT_LENGTH } from "@/lib/constants";
import { useMyCommunities } from "@/lib/hooks/useMyCommunities";
import { fetchCommunityBadges, type CommunityBadgeKind } from "@/lib/communities";
import type { Post, PostMedia } from "@/lib/posts";
import type { ProfileTag } from "@/lib/profileTags";

type CreatePostboxProps = {
  avatarUrl: string | null;
  userId: string;
  profile: {
    name: string;
    username: string;
    avatar_url: string | null;
    tags?: ProfileTag[];
  } | null;
  onPostCreated: (post: Post) => void;
  /** Quando presente, o post é publicado nessa comunidade (sempre como a própria pessoa). */
  community?: { id: string; name: string; slug: string; is_official?: boolean };
  /** Só para a tela: a pessoa pode publicar na comunidade oficial (o banco decide). */
  canPostOfficial?: boolean;
  /** Ocupa a largura toda do contêiner em vez de max-w-lg. */
  fullWidth?: boolean;
};

type PostingIdentity = {
  id: string;
  name: string;
  username: string;
  avatar_url: string | null;
};

export default function CreatePostbox({
  avatarUrl,
  userId,
  profile,
  onPostCreated,
  community,
  canPostOfficial = false,
  fullWidth,
}: CreatePostboxProps) {
  const profileIdentity = useMemo<PostingIdentity | null>(() => {
    if (!profile) return null;

    return {
      id: userId,
      name: profile.name,
      username: profile.username || "usuario",
      avatar_url: profile.avatar_url,
    };
  }, [profile, userId]);

  const [content, setContent] = useState("");
  const draft = useMediaDraft();
  // "Publicar em": "" = Meu perfil; senão o id da comunidade escolhida.
  const [targetCommunityId, setTargetCommunityId] = useState("");
  const { communities: myCommunities } = useMyCommunities(community ? null : userId, {
    includeOfficial: canPostOfficial,
  });
  const [isAlert, setIsAlert] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const textareaRef = useRef<HTMLTextAreaElement | null>(null);

  // Comunidade de destino: a fixa da página ou a escolhida no seletor.
  const targetCommunity =
    community ?? myCommunities.find((item) => item.id === targetCommunityId) ?? null;
  // O Alerta só existe na oficial, e só para quem pode postar nela.
  const showAlertOption = canPostOfficial && targetCommunity?.is_official === true;

  // O post é sempre da própria pessoa.
  const selectedIdentity = profileIdentity;

  async function uploadPostMedia(
    supabase: ReturnType<typeof createClient>,
    postId: string,
  ) {
    const paths = await compressAndUploadImages(supabase, draft.images, `${userId}/${postId}`);

    const { data, error: mediaError } = await supabase
      .from("post_media")
      .insert(
        paths.map((storage_path) => ({
          post_id: postId,
          storage_path,
          media_type: "image" as const,
        })),
      )
      .select("id, post_id, storage_path, media_type, created_at");

    if (mediaError || !data) {
      // Files were uploaded but not registered: remove them to avoid orphans.
      await supabase.storage.from("post-images").remove(paths);
      throw new Error(mediaError?.message ?? "Falha ao registrar as fotos.");
    }

    return data as PostMedia[];
  }

  async function handleSubmit() {
    const trimmed = content.trim();
    if (
      (!trimmed && !draft.hasMedia) ||
      submitting ||
      !selectedIdentity
    )
      return;

    setSubmitting(true);
    setError(null);
    const supabase = createClient();

    // 1) Save the post first (text only) so nothing is uploaded for a failed post.
    const { data, error: submitError } = await supabase
      .from("posts")
      .insert({
        user_id: userId,
        community_id: targetCommunity?.id ?? null,
        is_alert: showAlertOption && isAlert,
        content: trimmed || MEDIA_PLACEHOLDER,
        is_public: true,
      })
      .select("id, user_id, community_id, content, created_at, likes_count, is_alert")
      .single();

    if (submitError || !data) {
      // 42501: o banco recusou. Na oficial (ou com Alerta) a permissão de postar foi perdida;
      // numa comunidade comum, a pessoa não é mais membro.
      const denied =
        submitError?.code === "42501" ||
        submitError?.message.includes("alert_not_allowed") ||
        submitError?.message.includes("row-level security");
      const officialDenied =
        submitError?.message.includes("alert_not_allowed") ||
        (denied && ((showAlertOption && isAlert) || targetCommunity?.is_official === true));
      setError(
        officialDenied
          ? "Você não tem mais permissão para publicar na comunidade oficial ou marcar Alerta."
          : denied && targetCommunity
            ? "Você não pode publicar nessa comunidade. Entre nela para publicar."
            : submitError?.message || "Erro ao publicar post",
      );
      setSubmitting(false);
      return;
    }

    // 2) + 3) Upload compressed images, then register them in post_media.
    let media: PostMedia[] = [];
    let uploadFailed = false;
    let gifErrorMessage: string | null = null;
    if (draft.gif) {
      // O GIF não vai para o Storage: só o id da GIPHY e o tamanho ficam no banco.
      const { data: gifRow, error: gifError } = await supabase
        .from("post_media")
        .insert({
          post_id: data.id,
          media_type: "gif" as const,
          external_id: draft.gif.id,
          width: draft.gif.width,
          height: draft.gif.height,
          storage_path: null,
        })
        .select("id, post_id, storage_path, media_type, created_at, external_id, width, height")
        .single();

      if (gifError || !gifRow) {
        uploadFailed = true;
        gifErrorMessage = gifError?.message.includes("gif_limit")
          ? "Cada post pode ter só um GIF."
          : gifError?.message.includes("gif_with_images")
            ? "Um GIF não pode ser publicado junto com fotos."
            : "Falha ao anexar o GIF.";
      } else {
        media = [gifRow as PostMedia];
      }
    } else if (draft.images.length > 0) {
      try {
        media = await uploadPostMedia(supabase, data.id);
      } catch {
        uploadFailed = true;
      }
    }

    if (uploadFailed) {
      const { error: rollbackError } = await supabase
        .from("posts")
        .delete()
        .eq("id", data.id);

      if (rollbackError) {
        setError(
          `Falha ao enviar mídia e ao desfazer o post: ${rollbackError.message}`,
        );
      } else {
        setError(
          gifErrorMessage
            ? `${gifErrorMessage} O post foi removido automaticamente.`
            : "Falha ao enviar mídia. O post foi removido automaticamente.",
        );
      }

      setSubmitting(false);
      return;
    }

    // Etiqueta do próprio autor na comunidade; se falhar, o post sai sem ela.
    let authorBadge: CommunityBadgeKind | null = null;
    if (targetCommunity) {
      try {
        const badges = await fetchCommunityBadges(supabase, [targetCommunity.id], [userId]);
        authorBadge = badges.get(`${targetCommunity.id}:${userId}`) ?? null;
      } catch {
        authorBadge = null;
      }
    }

    onPostCreated({
      ...(data as Pick<
        Post,
        "id" | "user_id" | "community_id" | "content" | "created_at" | "likes_count" | "is_alert"
      >),
      // Post recém-criado: sem comentários, reposts nem curtida.
      sort_key: data.created_at,
      comments_count: 0,
      reposts_count: 0,
      liked_by_me: false,
      community: targetCommunity
        ? { name: targetCommunity.name, slug: targetCommunity.slug, is_official: targetCommunity.is_official === true }
        : null,
      author_badge: authorBadge,
      media: media.map((item) => ({
        ...item,
        public_url: item.storage_path
          ? supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl
          : undefined,
      })),
      profiles: {
        name: selectedIdentity.name,
        username: selectedIdentity.username,
        avatar_url: selectedIdentity.avatar_url,
        tags: profile?.tags ?? [],
      },
    });

    setContent("");
    setIsAlert(false);
    draft.clear();
    setError(null);
    setSubmitting(false);
  }

  function handleKeyDown(e: React.KeyboardEvent<HTMLTextAreaElement>) {
    if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) {
      void handleSubmit();
    }
  }

  return (
    <div className={`flex flex-col w-full px-6 py-4 rounded-card bg-surface shadow-card gap-4 ${fullWidth ? "" : "max-w-lg"}`}>
      {error && (
        <div className="p-3 bg-red-500/10 border border-red-500/30 rounded-sm text-red-600 dark:text-red-400 text-sm">
          {error}
        </div>
      )}
      <div className="flex gap-4">
        <div className="rounded-full flex items-start justify-center w-fit h-fit mt-1">
          <Avatar
            src={selectedIdentity?.avatar_url ?? avatarUrl}
            name={selectedIdentity?.name ?? profile?.name}
          />
        </div>
        <div className="w-full min-w-0 flex flex-col gap-2">
          {!community && myCommunities.length > 0 && (
            <label className="flex items-center gap-2 text-xs text-subtitle">
              <span>Publicar em</span>
              <select
                className="min-h-11 min-w-0 flex-1 rounded-md border border-border-base bg-background px-2 py-1 text-sm text-foreground"
                value={targetCommunity?.id ?? ""}
                onChange={(e) => {
                  setTargetCommunityId(e.target.value);
                  // O Alerta só vale na oficial: trocar o destino desmarca a caixa.
                  setIsAlert(false);
                }}
                disabled={submitting}
              >
                <option value="">Meu perfil</option>
                {myCommunities.map((item) => (
                  <option key={item.id} value={item.id}>
                    {`c/${item.slug} · ${item.name}`}
                  </option>
                ))}
              </select>
            </label>
          )}
          {showAlertOption && (
            <div>
              <label className="flex min-h-11 items-center gap-2 text-sm text-foreground">
                <input
                  type="checkbox"
                  className="size-5 accent-foreground-brand"
                  checked={isAlert}
                  onChange={(e) => setIsAlert(e.target.checked)}
                  disabled={submitting}
                  aria-describedby="alert-help"
                />
                Marcar como Alerta
              </label>
              <p id="alert-help" className="text-xs text-subtitle">
                Avisa todos os usuários no sino. Não dá para desmarcar depois.
              </p>
            </div>
          )}
          <textarea
            aria-label="Escreva seu post"
            placeholder={targetCommunity ? `Publicar em c/${targetCommunity.slug}` : "O que está passando pela sua órbita?"}
            ref={textareaRef}
            className="bg-background-raised w-full rounded-control transition-all duration-100 border border-border-base px-4 py-2 placeholder:text-subtitle text-foreground resize-none min-h-[80px] disabled:opacity-50"
            value={content}
            onChange={(e) => setContent(e.target.value)}
            onKeyDown={handleKeyDown}
            maxLength={MAX_CONTENT_LENGTH}
            disabled={submitting}
          />
        </div>
      </div>

      <ComposerTools
        draft={draft}
        textareaRef={textareaRef}
        value={content}
        onChange={setContent}
        disabled={submitting}
        onError={setError}
      >
        <button
          type="button"
          onClick={() => void handleSubmit()}
          disabled={(!content.trim() && !draft.hasMedia) || submitting}
          aria-label={submitting ? "Publicando" : "Publicar"}
          className="flex justify-center items-center min-h-11 w-12 btn-gradient rounded-sm font-bold hover:brightness-110 disabled:opacity-40 disabled:cursor-not-allowed transition-opacity duration-150"
        >
          <Send size={20} aria-hidden="true" />
        </button>
      </ComposerTools>
    </div>
  );
}
