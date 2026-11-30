"use client";

import { MEDIA_PLACEHOLDER } from "@/lib/mediaPlaceholder";
import { Camera, Send } from "lucide-react";
import EmojiButton from "@/components/composer/EmojiButton";
import GifPicker, { type PickedGif } from "@/components/composer/GifPicker";
import { GIPHY_ID_PATTERN, gifUrls } from "@/lib/giphy";
import { Avatar } from "./Avatar";
import { useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import { MAX_CONTENT_LENGTH } from "@/lib/constants";
import imageCompression from "browser-image-compression";
import { fetchCommunityBadges, type CommunityBadgeKind } from "@/lib/communities";
import type { Post, PostMedia } from "@/lib/hooks/usePosts";

type CreatePostboxProps = {
  avatarUrl: string | null;
  userId: string;
  profile: {
    name: string;
    username: string;
    avatar_url: string | null;
    is_test_account?: boolean;
  } | null;
  onPostCreated: (post: Post) => void;
  /** Quando presente, o post é publicado nessa comunidade (sempre como a própria pessoa). */
  community?: { id: string; name: string; slug: string };
  /** Ocupa a largura toda do contêiner em vez de max-w-lg. */
  fullWidth?: boolean;
};

const EXTENSION_BY_MIME: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
};

type PostingIdentity = {
  id: string;
  type: "profile" | "team";
  name: string;
  username: string;
  avatar_url: string | null;
};

type RawMembership = {
  team_page_id: string;
  can_post: boolean;
  team_pages:
    | {
        id: string;
        name: string;
        slug: string;
        avatar_url: string | null;
      }
    | {
        id: string;
        name: string;
        slug: string;
        avatar_url: string | null;
      }[]
    | null;
};

export default function CreatePostbox({
  avatarUrl,
  userId,
  profile,
  onPostCreated,
  community,
  fullWidth,
}: CreatePostboxProps) {
  const MAX_IMAGES = 4;
  const profileIdentity = useMemo<PostingIdentity | null>(() => {
    if (!profile) return null;

    return {
      id: userId,
      type: "profile",
      name: profile.name,
      username: profile.username || "usuario",
      avatar_url: profile.avatar_url,
    };
  }, [profile, userId]);

  const [content, setContent] = useState("");
  const [selectedImages, setSelectedImages] = useState<File[]>([]);
  const [teamIdentities, setTeamIdentities] = useState<PostingIdentity[]>([]);
  const [selectedIdentityId, setSelectedIdentityId] = useState<string>("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [selectedGif, setSelectedGif] = useState<PickedGif | null>(null);
  const [gifPickerOpen, setGifPickerOpen] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const textareaRef = useRef<HTMLTextAreaElement | null>(null);
  const gifButtonRef = useRef<HTMLButtonElement | null>(null);
  const removeGifRef = useRef<HTMLButtonElement | null>(null);
  const gifPickedRef = useRef(false);
  // Posição do cursor guardada ao sair da caixa (o seletor de emoji tira o foco).
  const selectionRef = useRef({ start: 0, end: 0 });
  const pendingCursorRef = useRef<number | null>(null);

  const imagePreviews = useMemo(
    () => selectedImages.map((file) => ({ file, url: URL.createObjectURL(file) })),
    [selectedImages],
  );

  useEffect(() => {
    return () => {
      imagePreviews.forEach(({ url }) => {
        URL.revokeObjectURL(url);
      });
    };
  }, [imagePreviews]);

  // Depois de inserir um emoji, o cursor vai para logo depois dele.
  useLayoutEffect(() => {
    const cursor = pendingCursorRef.current;
    if (cursor === null) return;
    pendingCursorRef.current = null;
    textareaRef.current?.setSelectionRange(cursor, cursor);
  }, [content]);

  useEffect(() => {
    async function loadPostingIdentities() {
      if (!userId) return;

      const supabase = createClient();
      const { data, error } = await supabase
        .from("team_memberships")
        .select("team_page_id, can_post, team_pages(id, name, slug, avatar_url)")
        .eq("user_id", userId)
        .eq("can_post", true);

      if (error || !data) {
        setTeamIdentities([]);
        return;
      }

      const mapped: PostingIdentity[] = [];

      (data as unknown as RawMembership[]).forEach((membership) => {
        const rawTeam = Array.isArray(membership.team_pages)
          ? membership.team_pages[0]
          : membership.team_pages;

        if (!rawTeam) return;

        mapped.push({
          id: rawTeam.id,
          type: "team",
          name: rawTeam.name,
          username: rawTeam.slug,
          avatar_url: rawTeam.avatar_url,
        });
      });

      setTeamIdentities(mapped);
    }

    void loadPostingIdentities();
  }, [userId]);

  const postingIdentities = useMemo(() => {
    const identities: PostingIdentity[] = [];
    if (profileIdentity) identities.push(profileIdentity);
    // Em comunidade o post é sempre da pessoa: sem escolha de equipe.
    if (!community) identities.push(...teamIdentities);
    return identities;
  }, [profileIdentity, teamIdentities, community]);

  const selectedIdentity = useMemo(
    () =>
      postingIdentities.find((identity) => identity.id === selectedIdentityId) ??
      postingIdentities[0] ??
      null,
    [postingIdentities, selectedIdentityId],
  );

  function handleImageSelect(e: React.ChangeEvent<HTMLInputElement>) {
    const files = Array.from(e.target.files ?? []);
    e.target.value = "";

    if (files.length === 0) return;

    const remaining = Math.max(0, MAX_IMAGES - selectedImages.length);
    if (remaining === 0) {
      setError(`Você pode enviar no máximo ${MAX_IMAGES} imagens por post.`);
      return;
    }

    const acceptedFiles = files.slice(0, remaining);
    setSelectedImages((prev) => [...prev, ...acceptedFiles]);
    setError(null);
  }

  function rememberSelection() {
    const textarea = textareaRef.current;
    if (!textarea) return;
    selectionRef.current = { start: textarea.selectionStart, end: textarea.selectionEnd };
  }

  function insertEmoji(emoji: string) {
    // Com o foco na caixa vale a seleção ao vivo; senão, a guardada ao sair dela.
    const textarea = textareaRef.current;
    const live = textarea && document.activeElement === textarea;
    const selection = live
      ? { start: textarea.selectionStart, end: textarea.selectionEnd }
      : selectionRef.current;
    const start = Math.min(selection.start, content.length);
    const end = Math.min(Math.max(selection.end, start), content.length);
    const next = content.slice(0, start) + emoji + content.slice(end);

    if (next.length > MAX_CONTENT_LENGTH) {
      setError(`O post pode ter no máximo ${MAX_CONTENT_LENGTH} caracteres.`);
      return;
    }

    const cursor = start + emoji.length;
    selectionRef.current = { start: cursor, end: cursor };
    if (next === content) {
      // Nada muda no texto (emoji igual à seleção): o efeito não rodaria.
      textarea?.setSelectionRange(cursor, cursor);
    } else {
      pendingCursorRef.current = cursor;
      setContent(next);
    }
    setError(null);
  }

  function removeImage(index: number) {
    setSelectedImages((prev) => prev.filter((_, i) => i !== index));
  }

  async function uploadPostMedia(
    supabase: ReturnType<typeof createClient>,
    postId: string,
  ) {
    const results = await Promise.allSettled(
      selectedImages.map(async (original, index) => {
        const compressed = await imageCompression(original, {
          maxSizeMB: 1,
          maxWidthOrHeight: 1920,
          useWebWorker: true,
        });

        const extension = EXTENSION_BY_MIME[compressed.type] ?? "jpg";
        const storagePath = `${userId}/${postId}/${Date.now()}-${index}.${extension}`;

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
    let failed = results.length - paths.length;
    let media: PostMedia[] = [];

    if (paths.length > 0) {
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
        failed = results.length;
      } else {
        media = data as PostMedia[];
      }
    }

    return { media, failed };
  }

  async function handleSubmit() {
    const trimmed = content.trim();
    if (
      (!trimmed && selectedImages.length === 0 && !selectedGif) ||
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
        author_team_page_id: selectedIdentity.type === "team" ? selectedIdentity.id : null,
        community_id: community?.id ?? null,
        content: trimmed || MEDIA_PLACEHOLDER,
        is_public: true,
      })
      .select("id, user_id, author_team_page_id, community_id, content, created_at, likes_count")
      .single();

    if (submitError || !data) {
      setError(submitError?.message || "Erro ao publicar post");
      setSubmitting(false);
      return;
    }

    // 2) + 3) Upload compressed images, then register them in post_media.
    let media: PostMedia[] = [];
    let uploadFailed = false;
    let gifErrorMessage: string | null = null;
    if (selectedGif) {
      // O GIF não vai para o Storage: só o id da GIPHY e o tamanho ficam no banco.
      const { data: gifRow, error: gifError } = await supabase
        .from("post_media")
        .insert({
          post_id: data.id,
          media_type: "gif" as const,
          external_id: selectedGif.id,
          width: selectedGif.width,
          height: selectedGif.height,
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
    } else if (selectedImages.length > 0) {
      try {
        const result = await uploadPostMedia(supabase, data.id);
        media = result.media;
        uploadFailed = result.failed > 0;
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
    if (community) {
      try {
        const badges = await fetchCommunityBadges(supabase, [community.id], [userId]);
        authorBadge = badges.get(`${community.id}:${userId}`) ?? null;
      } catch {
        authorBadge = null;
      }
    }

    onPostCreated({
      ...(data as Omit<Post, "media" | "profiles" | "community" | "author_badge">),
      community: community ? { name: community.name, slug: community.slug } : null,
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
        // Só a conta de teste do próprio usuário; página de time não tem etiqueta.
        is_test_account:
          selectedIdentity.type === "profile" ? Boolean(profile?.is_test_account) : false,
      },
    });

    setContent("");
    setSelectedImages([]);
    setSelectedGif(null);
    selectionRef.current = { start: 0, end: 0 };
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
        <div className="w-full flex flex-col gap-2">
          {postingIdentities.length > 1 && (
            <label className="flex items-center gap-2 text-xs text-subtitle">
              <span>Publicar como</span>
              <select
                className="rounded-md border border-border-base bg-background px-2 py-1 text-sm text-foreground"
                value={selectedIdentity?.id ?? ""}
                onChange={(e) => setSelectedIdentityId(e.target.value)}
                disabled={submitting}
              >
                {postingIdentities.map((identity) => (
                  <option key={identity.id} value={identity.id}>
                    {identity.type === "team" ? `Equipe: ${identity.name}` : `Perfil: ${identity.name}`}
                  </option>
                ))}
              </select>
            </label>
          )}
          <textarea
            aria-label="Escreva seu post"
            placeholder={community ? `Publicar em c/${community.slug}` : "O que está passando pela sua órbita?"}
            ref={textareaRef}
            onSelect={rememberSelection}
            onBlur={rememberSelection}
            className="bg-background-raised w-full rounded-control transition-all duration-100 border border-border-base px-4 py-2 placeholder:text-subtitle text-foreground resize-none min-h-[80px] disabled:opacity-50"
            value={content}
            onChange={(e) => setContent(e.target.value)}
            onKeyDown={handleKeyDown}
            maxLength={MAX_CONTENT_LENGTH}
            disabled={submitting}
          />
        </div>
      </div>

      {imagePreviews.length > 0 && (
        <div className="grid grid-cols-2 gap-2">
          {imagePreviews.map(({ file, url }, index) => (
            <div key={`${file.name}-${index}`} className="relative overflow-hidden rounded-lg border border-border-base bg-background">
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={url} alt={`Preview ${index + 1}`} className="h-32 w-full object-cover" />
              <button
                type="button"
                onClick={() => removeImage(index)}
                className="absolute right-2 top-2 flex min-h-11 min-w-11 items-center justify-center rounded-md bg-black/70 px-2 py-1 text-xs font-bold text-white"
              >
                Remover
              </button>
            </div>
          ))}
        </div>
      )}

      {selectedGif && GIPHY_ID_PATTERN.test(selectedGif.id) && (
        <div className="relative w-fit max-w-full overflow-hidden rounded-lg border border-border-base bg-background">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={gifUrls(selectedGif.id).preview}
            alt={selectedGif.title || "GIF escolhido"}
            width={selectedGif.width}
            height={selectedGif.height}
            referrerPolicy="no-referrer"
            className="block h-auto max-h-48 w-auto max-w-full object-contain"
          />
          <button
            ref={removeGifRef}
            type="button"
            onClick={() => setSelectedGif(null)}
            disabled={submitting}
            className="absolute right-2 top-2 flex min-h-11 min-w-11 items-center justify-center rounded-md bg-black/70 px-2 py-1 text-xs font-bold text-white disabled:opacity-50"
          >
            Remover
          </button>
        </div>
      )}

      <input
        ref={fileInputRef}
        type="file"
        accept="image/jpeg,image/png,image/webp"
        multiple
        className="hidden"
        onChange={handleImageSelect}
      />

      <div className="flex items-center justify-between gap-4">
        <div className="flex gap-2">
          <button
            type="button"
            onClick={() => fileInputRef.current?.click()}
            disabled={submitting || selectedGif !== null}
            aria-label="Adicionar fotos"
            className="justify-center min-h-11 min-w-11 text-sm font-medium flex border border-border-base text-foreground rounded-sm px-2 gap-2 items-center hover:bg-purple-200 hover:border-purple-600  dark:hover:border-purple-400 dark:hover:bg-purple-500/10 transition-all duration-150 ease-out disabled:opacity-50 disabled:cursor-not-allowed"
          >
            <Camera
              size={18}
              className="dark:text-purple-400 text-purple-600"
            />
            <span className="hidden md:flex">Foto</span>
          </button>
          <button
            ref={gifButtonRef}
            type="button"
            onClick={() => setGifPickerOpen(true)}
            disabled={submitting || selectedImages.length > 0 || selectedGif !== null}
            aria-label="Adicionar GIF"
            aria-haspopup="dialog"
            className="justify-center min-h-11 min-w-11 text-sm font-medium flex border border-border-base text-foreground rounded-sm px-2 gap-2 items-center hover:bg-purple-200 hover:border-purple-600  dark:hover:border-purple-400 dark:hover:bg-purple-500/10 transition-all duration-150 ease-out disabled:opacity-50 disabled:cursor-not-allowed"
          >
            <span aria-hidden="true" className="text-xs font-bold text-purple-600 dark:text-purple-400">
              GIF
            </span>
          </button>
          <EmojiButton onPick={insertEmoji} disabled={submitting} />
        </div>
        <button
          type="button"
          onClick={() => void handleSubmit()}
          disabled={
            (!content.trim() && selectedImages.length === 0 && !selectedGif) || submitting
          }
          aria-label={submitting ? "Publicando" : "Publicar"}
          className="flex justify-center items-center min-h-11 w-12 btn-gradient rounded-sm font-bold hover:brightness-110 disabled:opacity-40 disabled:cursor-not-allowed transition-opacity duration-150"
        >
          <Send size={20} aria-hidden="true" />
        </button>
      </div>

      {gifPickerOpen && (
        <GifPicker
          onPick={(gif) => {
            gifPickedRef.current = true;
            setSelectedGif(gif);
          }}
          onClose={() => {
            setGifPickerOpen(false);
            // O botão GIF fica desabilitado depois da escolha: o foco vai para
            // "Remover". Sem escolha, volta para o botão que abriu o seletor.
            const picked = gifPickedRef.current;
            gifPickedRef.current = false;
            window.requestAnimationFrame(() =>
              (picked ? removeGifRef.current : gifButtonRef.current)?.focus(),
            );
          }}
        />
      )}
    </div>
  );
}
