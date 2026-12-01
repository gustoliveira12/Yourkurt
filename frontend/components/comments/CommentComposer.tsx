"use client";

import { Send } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import type { RefObject } from "react";
import { Avatar } from "@/components/Avatar";
import ComposerTools from "@/components/composer/ComposerTools";
import type { CommentMediaItem, CommentRow } from "@/lib/comments";
import { MAX_CONTENT_LENGTH } from "@/lib/constants";
import { useCurrentProfile } from "@/lib/hooks/useCurrentProfile";
import { useMediaDraft } from "@/lib/hooks/useMediaDraft";
import { MEDIA_PLACEHOLDER } from "@/lib/mediaPlaceholder";
import { compressAndUploadImages } from "@/lib/mediaUpload";
import { createClient } from "@/lib/supabase/client";

type CommentComposerProps = {
  postId: string;
  /** Presente quando a caixa é uma resposta a outro comentário. */
  parentId?: string;
  autoFocus?: boolean;
  onCreated: (row: CommentRow) => void;
  onCancel?: () => void;
  /** Dá acesso à caixa de texto (a página do post foca a caixa principal). */
  textareaRef?: RefObject<HTMLTextAreaElement | null>;
};

// Mensagens do banco (SQLSTATE 22023) em português.
function insertErrorMessage(message: string | undefined): string {
  if (message?.includes("parent_other_post")) {
    return "Esse comentário é de outra publicação e não pode ser respondido aqui.";
  }
  if (message?.includes("parent_deleted")) {
    return "Esse comentário foi apagado e não pode mais ser respondido.";
  }
  return message || "Erro ao publicar comentário.";
}

function mediaErrorMessage(message: string | undefined): string {
  if (message?.includes("gif_limit")) return "Cada comentário pode ter só um GIF.";
  if (message?.includes("gif_with_images")) {
    return "Um GIF não pode ser publicado junto com fotos.";
  }
  if (message?.includes("image_limit")) return "Cada comentário pode ter até 4 fotos.";
  return "Falha ao anexar a mídia.";
}

export default function CommentComposer({
  postId,
  parentId,
  autoFocus = false,
  onCreated,
  onCancel,
  textareaRef,
}: CommentComposerProps) {
  const { profile } = useCurrentProfile();
  const [content, setContent] = useState("");
  const draft = useMediaDraft("comentário");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const fallbackRef = useRef<HTMLTextAreaElement | null>(null);
  const ownRef = textareaRef ?? fallbackRef;
  const isReply = Boolean(parentId);

  useEffect(() => {
    if (autoFocus) ownRef.current?.focus();
  }, [autoFocus, ownRef]);

  async function handleSubmit() {
    const trimmed = content.trim();
    if ((!trimmed && !draft.hasMedia) || submitting || !profile) return;

    setSubmitting(true);
    setError(null);
    const supabase = createClient();

    // 1) O comentário primeiro (só texto): falha de regra não deixa nada enviado.
    const { data, error: insertError } = await supabase
      .from("comments")
      .insert({
        post_id: postId,
        user_id: profile.id,
        parent_id: parentId ?? null,
        content: trimmed || MEDIA_PLACEHOLDER,
      })
      .select("id, created_at")
      .single();

    if (insertError || !data) {
      setError(insertErrorMessage(insertError?.message));
      setSubmitting(false);
      return;
    }

    // 2) Mídia: o GIF guarda só o id da GIPHY; as fotos sobem comprimidas.
    let media: CommentMediaItem[] = [];
    let mediaError: string | null = null;
    if (draft.gif) {
      const { error: gifError } = await supabase.from("comment_media").insert({
        comment_id: data.id,
        position_index: 0,
        media_type: "gif" as const,
        external_id: draft.gif.id,
        width: draft.gif.width,
        height: draft.gif.height,
      });
      if (gifError) mediaError = mediaErrorMessage(gifError.message);
      else {
        media = [
          {
            type: "gif",
            storage_path: null,
            external_id: draft.gif.id,
            width: draft.gif.width,
            height: draft.gif.height,
          },
        ];
      }
    } else if (draft.images.length > 0) {
      let paths: string[] = [];
      try {
        paths = await compressAndUploadImages(
          supabase,
          draft.images,
          `${profile.id}/${postId}/comentarios/${data.id}`,
        );
        const { error: registerError } = await supabase.from("comment_media").insert(
          paths.map((storage_path, index) => ({
            comment_id: data.id,
            position_index: index,
            media_type: "image" as const,
            storage_path,
          })),
        );
        if (registerError) {
          // Subiram mas não foram registradas: remove para não deixar órfãs.
          await supabase.storage.from("post-images").remove(paths);
          mediaError = mediaErrorMessage(registerError.message);
        } else {
          media = paths.map((storage_path) => ({
            type: "image" as const,
            storage_path,
            external_id: null,
            width: null,
            height: null,
          }));
        }
      } catch {
        mediaError = "Falha ao enviar as fotos.";
      }
    }

    if (mediaError) {
      const { error: rollbackError } = await supabase.from("comments").delete().eq("id", data.id);
      setError(
        rollbackError
          ? `${mediaError} Não foi possível desfazer o comentário: ${rollbackError.message}`
          : `${mediaError} O comentário foi removido automaticamente.`,
      );
      setSubmitting(false);
      return;
    }

    onCreated({
      id: data.id,
      parent_id: parentId ?? null,
      user_id: profile.id,
      created_at: data.created_at,
      deleted: false,
      content: trimmed || MEDIA_PLACEHOLDER,
      likes_count: 0,
      replies_count: 0,
      liked_by_me: false,
      author_name: profile.name,
      author_username: profile.username,
      author_avatar_url: profile.avatarUrl,
      author_is_test: profile.isTestAccount,
      author_tags: profile.tags,
      media,
    });
    setContent("");
    draft.clear();
    setSubmitting(false);
  }

  function handleKeyDown(e: React.KeyboardEvent<HTMLTextAreaElement>) {
    if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) void handleSubmit();
    if (e.key === "Escape" && onCancel) {
      e.preventDefault();
      onCancel();
    }
  }

  return (
    <div className="flex flex-col gap-3">
      {error && (
        <div
          role="alert"
          className="rounded-sm border border-red-500/30 bg-red-500/10 p-3 text-sm text-red-600 dark:text-red-400"
        >
          {error}
        </div>
      )}
      <div className="flex items-start gap-3">
        <Avatar src={profile?.avatarUrl} name={profile?.name ?? "Seu perfil"} sizes="sm" />
        <textarea
          ref={ownRef}
          value={content}
          onChange={(e) => setContent(e.target.value)}
          onKeyDown={handleKeyDown}
          placeholder={isReply ? "Publicar sua resposta" : "Publicar sua resposta ao post"}
          aria-label={isReply ? "Sua resposta ao comentário" : "Sua resposta"}
          maxLength={MAX_CONTENT_LENGTH}
          disabled={submitting}
          className="min-h-24 w-full min-w-0 resize-none rounded-2xl border border-border-base bg-background px-4 py-3 text-foreground outline-none placeholder:text-subtitle focus-visible:border-orange-400 focus-visible:ring-2 focus-visible:ring-orange-400/30 disabled:opacity-50"
        />
      </div>
      <ComposerTools
        draft={draft}
        textareaRef={ownRef}
        value={content}
        onChange={setContent}
        disabled={submitting}
        onError={setError}
        label="comentário"
      >
        <div className="flex items-center gap-2">
          {onCancel && (
            <button
              type="button"
              onClick={onCancel}
              disabled={submitting}
              className="min-h-11 rounded-sm px-3 text-sm font-bold text-foreground hover:bg-background-raised disabled:opacity-50"
            >
              Cancelar
            </button>
          )}
          <button
            type="button"
            onClick={() => void handleSubmit()}
            disabled={(!content.trim() && !draft.hasMedia) || submitting || !profile}
            aria-label={submitting ? "Publicando" : isReply ? "Publicar resposta" : "Responder"}
            className="flex min-h-11 min-w-12 items-center justify-center gap-2 rounded-sm px-3 font-bold btn-gradient transition-opacity duration-150 hover:brightness-110 disabled:cursor-not-allowed disabled:opacity-40"
          >
            <Send size={18} aria-hidden="true" />
            <span className="hidden sm:inline">{isReply ? "Publicar" : "Responder"}</span>
          </button>
        </div>
      </ComposerTools>
    </div>
  );
}
