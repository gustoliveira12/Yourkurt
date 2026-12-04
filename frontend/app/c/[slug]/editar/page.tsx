"use client";

import MobileHeader from "@/components/navigation/MobileHeader";
import MobileNav from "@/components/navigation/MobileNav";
import PageAside from "@/components/navigation/NavBar";
import ProfileSidebar from "@/components/navigation/ProfileSidebar";
import { CommunityPreview } from "@/components/communities/create/CommunityPreview";
import { ImageDropzone, useImagePreview } from "@/components/communities/create/ImageDropzone";
import { ThemePicker } from "@/components/communities/create/ThemePicker";
import {
  DESCRIPTION_MAX,
  NAME_MAX,
  NAME_MIN,
  SLUG_MAX,
  SLUG_MIN,
  SLUG_PATTERN,
  type Community,
  type CommunityTheme,
  canEditCommunity,
  communityHref,
  RESERVED_THEME_ERROR,
} from "@/lib/communities";
import { removeCommunityImages, uploadCommunityImage } from "@/lib/communityImages";
import { useCommunity } from "@/lib/hooks/useCommunity";
import { useCurrentProfile } from "@/lib/hooks/useCurrentProfile";
import { createClient } from "@/lib/supabase/client";
import Link from "next/link";
import { useParams, useRouter } from "next/navigation";
import { useEffect, useState } from "react";

const supabase = createClient();

const SLUG_ERROR = `Use de ${SLUG_MIN} a ${SLUG_MAX} letras minúsculas, números ou hífens.`;

type FieldErrors = { name?: string; slug?: string; description?: string };

// O banco conta caracteres (não unidades UTF-16), então emoji vale 1.
const charCount = (text: string) => Array.from(text).length;

const inputClass =
  "w-full rounded-control border border-border-base bg-background px-3 py-2 text-sm text-foreground focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand disabled:cursor-not-allowed disabled:opacity-70";
const labelClass = "mb-1 block text-sm font-bold text-foreground";

export default function EditCommunityPage() {
  const { slug } = useParams<{ slug: string }>();
  const router = useRouter();
  const { profile, loading: profileLoading } = useCurrentProfile();
  const { community, role, loading, notFound, error } = useCommunity(slug);

  const allowed = community ? canEditCommunity(profile, community, role) : false;
  const ready = !loading && !profileLoading;

  // Quem não pode editar volta para a página da comunidade.
  useEffect(() => {
    if (ready && community && !allowed) router.replace(communityHref(slug));
  }, [ready, community, allowed, router, slug]);

  return (
    <div className="w-dvw min-h-dvh overflow-hidden relative flex h-screen items-center justify-center bg-background font-sans gap-4">
      <PageAside />
      <MobileHeader />
      <main className="overflow-auto h-dvh flex-1 w-full flex items-start justify-center pt-24 gap-4 sm:pt-12">
        <ProfileSidebar
          alt="Foto de perfil"
          size={1}
          name={profile?.name ?? "Carregando..."}
          at={profile?.username ?? "usuario"}
          src={profile?.avatarUrl ?? null}
          headerUrl={profile?.headerUrl}
        />
        <section className="w-full min-w-0 max-w-4xl px-3 md:px-4 pb-24 sm:pb-10">
          {!ready && <p className="py-8 text-center text-subtitle">Carregando comunidade...</p>}

          {ready && notFound && (
            <div className="rounded-card border border-border-base bg-surface p-6 text-center shadow-card">
              <h1 className="text-xl font-black text-foreground">Comunidade não encontrada.</h1>
              <Link
                href="/communities"
                className="mt-3 inline-block font-semibold text-foreground-brand underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
              >
                Ver comunidades
              </Link>
            </div>
          )}

          {ready && !community && !notFound && error && (
            <p role="alert" className="py-8 text-center text-sm text-red-700 dark:text-red-400">{error}</p>
          )}

          {ready && community && allowed && (
            <EditForm community={community} isAdmin={Boolean(profile?.isAdmin || profile?.isSuperAdmin)} />
          )}
        </section>
      </main>
      <MobileNav />
    </div>
  );
}

function EditForm({ community, isAdmin }: { community: Community; isAdmin: boolean }) {
  const router = useRouter();
  const [name, setName] = useState(community.name);
  const [slug, setSlug] = useState(community.slug);
  const [description, setDescription] = useState(community.description ?? "");
  const [theme, setTheme] = useState<CommunityTheme>(community.theme);
  // Imagem que já existe (null depois de removida) e arquivo novo, se houver.
  const [avatarUrl, setAvatarUrl] = useState(community.avatar_url);
  const [headerUrl, setHeaderUrl] = useState(community.header_url);
  const [avatarFile, setAvatarFile] = useState<File | null>(null);
  const [headerFile, setHeaderFile] = useState<File | null>(null);
  const [errors, setErrors] = useState<FieldErrors>({});
  const [formError, setFormError] = useState("");
  const [saving, setSaving] = useState(false);

  // Depois da aprovação o nome e o endereço só mudam por um administrador (o banco
  // também recusa). O endereço da oficial nunca muda: o site o usa como chave.
  const nameLocked = !isAdmin && community.status === "approved";
  const slugLocked = nameLocked || community.is_official;

  const avatarPreview = useImagePreview(avatarFile);
  const headerPreview = useImagePreview(headerFile);

  const dirty =
    name.trim() !== community.name ||
    slug !== community.slug ||
    description.trim() !== (community.description ?? "") ||
    theme !== community.theme ||
    avatarFile !== null ||
    headerFile !== null ||
    avatarUrl !== community.avatar_url ||
    headerUrl !== community.header_url;

  function validate(): FieldErrors {
    const found: FieldErrors = {};
    const nameLength = charCount(name.trim());
    if (nameLength < NAME_MIN || nameLength > NAME_MAX) {
      found.name = `Use de ${NAME_MIN} a ${NAME_MAX} caracteres.`;
    }
    if (slug.length < SLUG_MIN || slug.length > SLUG_MAX || !SLUG_PATTERN.test(slug)) {
      found.slug = SLUG_ERROR;
    }
    if (charCount(description.trim()) > DESCRIPTION_MAX) {
      found.description = `A descrição pode ter até ${DESCRIPTION_MAX} caracteres.`;
    }
    return found;
  }

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (saving || !dirty) return;
    setFormError("");
    const found = validate();
    setErrors(found);
    if (Object.keys(found).length > 0) return;

    setSaving(true);
    const uploaded: string[] = [];
    try {
      let nextAvatar = avatarUrl;
      let nextHeader = headerUrl;
      // allSettled: se uma falha, a outra pode ainda estar subindo; o desfazer
      // precisa conhecer as duas URLs.
      const [avatarResult, headerResult] = await Promise.allSettled([
        avatarFile ? uploadCommunityImage(supabase, community.id, "avatar", avatarFile) : Promise.resolve(null),
        headerFile ? uploadCommunityImage(supabase, community.id, "header", headerFile) : Promise.resolve(null),
      ]);
      if (avatarResult.status === "fulfilled" && avatarResult.value) {
        nextAvatar = avatarResult.value;
        uploaded.push(avatarResult.value);
      }
      if (headerResult.status === "fulfilled" && headerResult.value) {
        nextHeader = headerResult.value;
        uploaded.push(headerResult.value);
      }
      if (avatarResult.status === "rejected") throw avatarResult.reason;
      if (headerResult.status === "rejected") throw headerResult.reason;

      // Só envia o que mudou: o banco trava nome e endereço para o dono, e uma
      // aba antiga não pode regravar uma imagem que outro salvamento já apagou.
      const changes: Record<string, string | null> = {};
      if (name.trim() !== community.name) changes.name = name.trim();
      if (slug !== community.slug) changes.slug = slug;
      if (description.trim() !== (community.description ?? "")) changes.description = description.trim() || null;
      if (theme !== community.theme) changes.theme = theme;
      if (nextAvatar !== community.avatar_url) changes.avatar_url = nextAvatar;
      if (nextHeader !== community.header_url) changes.header_url = nextHeader;

      const { data: updated, error: updateError } = await supabase
        .from("communities")
        .update(changes)
        .eq("id", community.id)
        .select("id, slug");
      if (updateError) throw updateError;
      // A RLS não gera erro quando filtra: 0 linhas significa que não salvou.
      if (!updated || updated.length !== 1) throw new Error("Nenhuma linha atualizada.");

      // Os arquivos substituídos ou removidos saem do Storage (só os desta comunidade).
      const replaced = [
        nextAvatar !== community.avatar_url ? community.avatar_url : null,
        nextHeader !== community.header_url ? community.header_url : null,
      ];
      try {
        await removeCommunityImages(supabase, community.id, replaced);
      } catch (cleanupError) {
        console.error("Erro ao apagar as imagens antigas:", cleanupError);
      }

      router.push(`${communityHref(updated[0].slug)}?atualizada=1`);
    } catch (saveError) {
      // Nada foi salvo: os arquivos recém-enviados não ficam órfãos.
      try {
        await removeCommunityImages(supabase, community.id, uploaded);
      } catch (cleanupError) {
        console.error("Erro ao desfazer o envio das imagens:", cleanupError);
      }
      const code = (saveError as { code?: string } | null)?.code;
      const message = saveError instanceof Error ? saveError.message : (saveError as { message?: string })?.message ?? "";
      if (code === "23505") {
        setErrors({ slug: "Esse endereço já está em uso. Escolha outro." });
      } else if (message.includes("reserved_theme")) {
        setFormError(RESERVED_THEME_ERROR);
      } else if (message.includes("reserved_slug")) {
        setErrors({ slug: "Esse endereço é reservado." });
      } else if (message.includes("community_name_locked")) {
        setFormError("O nome e o endereço não mudam depois da aprovação.");
      } else {
        console.error("Erro ao atualizar a comunidade:", saveError);
        setFormError("Não foi possível salvar as alterações. Tente de novo.");
      }
      setSaving(false);
    }
  }

  const describedBy = (field: keyof FieldErrors, hint?: string) =>
    [errors[field] ? `${field}-error` : null, hint].filter(Boolean).join(" ") || undefined;
  const fieldError = (field: keyof FieldErrors) =>
    errors[field] && (
      <p id={`${field}-error`} role="alert" className="mt-1 text-sm text-red-700 dark:text-red-400">
        {errors[field]}
      </p>
    );

  return (
    <div className="rounded-card overflow-hidden border border-border-base bg-surface shadow-card">
      <div className="border-b border-border-base px-5 py-5">
        <h1 className="text-xl font-black text-foreground">Editar comunidade</h1>
        <p className="mt-1 text-sm text-subtitle">c/{community.slug}</p>
      </div>

      <form onSubmit={submit} noValidate className="grid gap-6 px-5 py-5 md:grid-cols-[minmax(0,1fr)_18rem]">
        <div className="min-w-0 space-y-5">
          <div>
            <label htmlFor="edit-name" className={labelClass}>Nome</label>
            <input
              id="edit-name"
              type="text"
              value={name}
              onChange={(event) => setName(event.target.value)}
              disabled={nameLocked}
              aria-invalid={Boolean(errors.name)}
              aria-describedby={describedBy("name", nameLocked ? "lock-hint" : undefined)}
              className={inputClass}
            />
            {fieldError("name")}
          </div>

          <div>
            <label htmlFor="edit-slug" className={labelClass}>Endereço</label>
            <div className="flex items-center gap-2">
              <span aria-hidden="true" className="text-sm font-semibold text-subtitle">c/</span>
              <input
                id="edit-slug"
                type="text"
                value={slug}
                onChange={(event) => setSlug(event.target.value)}
                disabled={slugLocked}
                aria-invalid={Boolean(errors.slug)}
                aria-describedby={describedBy("slug", slugLocked ? "lock-hint" : undefined)}
                className={inputClass}
              />
            </div>
            {fieldError("slug")}
            {slugLocked && (
              <p id="lock-hint" className="mt-1 text-xs text-subtitle">
                {community.is_official && isAdmin && !nameLocked
                  ? "O endereço da comunidade oficial não muda."
                  : "O nome e o endereço não mudam depois da aprovação."}
              </p>
            )}
          </div>

          <div>
            <label htmlFor="edit-description" className={labelClass}>Descrição</label>
            <textarea
              id="edit-description"
              rows={4}
              value={description}
              onChange={(event) => setDescription(event.target.value)}
              aria-invalid={Boolean(errors.description)}
              aria-describedby={describedBy("description", "description-count")}
              className={inputClass}
            />
            <p id="description-count" className="mt-1 text-right text-xs text-subtitle">
              {charCount(description)}/{DESCRIPTION_MAX}
            </p>
            {fieldError("description")}
          </div>

          <div>
            <p className={labelClass}>Tema</p>
            <ThemePicker
              value={theme}
              onChange={setTheme}
              allowReserved={isAdmin}
              savedTheme={community.theme}
              locked={community.is_official}
            />
          </div>

          <div className="space-y-5">
            <ImageDropzone
              label="Foto"
              file={avatarFile}
              currentUrl={avatarUrl}
              onChange={(file) => {
                setAvatarFile(file);
                // Remover (null) também tira a foto que já existia.
                if (!file) setAvatarUrl(null);
              }}
              aspect="square"
            />
            <ImageDropzone
              label="Capa"
              file={headerFile}
              currentUrl={headerUrl}
              onChange={(file) => {
                setHeaderFile(file);
                if (!file) setHeaderUrl(null);
              }}
              aspect="wide"
            />
          </div>

          {formError && <p role="alert" className="text-sm text-red-700 dark:text-red-400">{formError}</p>}

          <div className="flex flex-wrap items-center gap-3 pt-2">
            <Link
              href={communityHref(community.slug)}
              className="inline-flex min-h-11 items-center rounded-full border border-border-base px-5 py-2 text-sm font-bold text-foreground hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
            >
              Cancelar
            </Link>
            <button
              type="submit"
              disabled={!dirty || saving}
              aria-busy={saving}
              className="min-h-11 rounded-full px-5 py-2 text-sm font-bold btn-gradient hover:brightness-110 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand disabled:cursor-not-allowed disabled:opacity-60"
            >
              {saving ? "Salvando..." : "Salvar"}
            </button>
          </div>
        </div>

        <div className="min-w-0 md:sticky md:top-4 md:self-start">
          <CommunityPreview
            name={name}
            slug={slug}
            description={description}
            theme={theme}
            avatarUrl={avatarPreview ?? avatarUrl}
            headerUrl={headerPreview ?? headerUrl}
          />
        </div>
      </form>
    </div>
  );
}
