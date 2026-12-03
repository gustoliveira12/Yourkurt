"use client";

import { Avatar } from "@/components/Avatar";
import MobileHeader from "@/components/navigation/MobileHeader";
import MobileNav from "@/components/navigation/MobileNav";
import PageAside from "@/components/navigation/NavBar";
import ProfileSidebar from "@/components/navigation/ProfileSidebar";
import RightRail from "@/components/rightrail/RightRail";
import PostCard from "@/components/UserPost";
import { RichText } from "@/components/RichText";
import GifMedia from "@/components/GifMedia";
import { isMediaPlaceholder } from "@/lib/mediaPlaceholder";
import { useFeed } from "@/lib/hooks/useFeed";
import { POST_CREATED_EVENT, type Post, type PostMedia } from "@/lib/posts";
import LoadMoreButton from "@/components/feed/LoadMoreButton";
import { useUserReplies } from "@/lib/hooks/useUserReplies";
import { createClient } from "@/lib/supabase/client";
import { removeUserFiles } from "@/lib/storage";
import { type ProfileTag } from "@/lib/profileTags";
import {
  CameraIcon,
  CalendarDotsIcon,
  GlobeHemisphereWestIcon,
  MapPinIcon,
  PencilSimpleLineIcon,
} from "@phosphor-icons/react";
import Image from "next/image";
import { ProfileTagBadges } from "@/components/ProfileTagBadges";
import Link from "next/link";
import { type ChangeEvent, useEffect, useState } from "react";

type TabKey = "posts" | "replies" | "media";

type ProfileState = {
  id: string;
  name: string;
  username: string;
  bio: string;
  location: string;
  website: string;
  birthday: string;
  avatarUrl: string;
  headerUrl: string;
  tags: ProfileTag[];
};

type FollowStats = {
  followingCount: number;
  followersCount: number;
};

const supabase = createClient();



const INITIAL_PROFILE: ProfileState = {
  id: "",
  name: "",
  username: "",
  bio: "",
  location: "",
  website: "",
  birthday: "",
  avatarUrl: "",
  headerUrl: "",
  tags: [],
};

const INITIAL_FOLLOW_STATS: FollowStats = {
  followingCount: 0,
  followersCount: 0,
};

const TABS: { key: TabKey; label: string }[] = [
  { key: "posts", label: "Posts" },
  { key: "replies", label: "Respostas" },
  { key: "media", label: "Mídia" },
];

export default function ProfilePage() {
  const [activeTab, setActiveTab] = useState<TabKey>("posts");
  const [isEditing, setIsEditing] = useState(false);
  const [profile, setProfile] = useState<ProfileState>(INITIAL_PROFILE);
  const [followStats, setFollowStats] = useState<FollowStats>(INITIAL_FOLLOW_STATS);
  const [isLoading, setIsLoading] = useState(true);
  const [saveMessage, setSaveMessage] = useState("");
  const [isUploadingAvatar, setIsUploadingAvatar] = useState(false);
  const [isUploadingHeader, setIsUploadingHeader] = useState(false);
  const {
    posts,
    loading: postsLoading,
    loadingMore,
    hasMore,
    loadMore,
    error: postsError,
    loadMoreFailed,
    prependPost,
    deletePost,
    deletingPostId,
  } = useFeed({ kind: "profile", userId: profile.id || null }); // null enquanto o perfil carrega: não busca nada

  // Post criado pelo botão flutuante do celular: entra no topo se for do próprio perfil.
  useEffect(() => {
    if (!profile.id) return;
    function onCreated(event: Event) {
      const post = (event as CustomEvent<Post>).detail;
      if (!post || post.user_id !== profile.id) return;
      prependPost(post);
    }
    window.addEventListener(POST_CREATED_EVENT, onCreated);
    return () => window.removeEventListener(POST_CREATED_EVENT, onCreated);
  }, [profile.id, prependPost]);
  const {
    replies,
    loading: repliesLoading,
    error: repliesError,
  } = useUserReplies(profile.id);

  useEffect(() => {
    async function loadProfile() {
      setIsLoading(true);
      setSaveMessage("");

      // getSession lê a sessão já salva no navegador, sem ida ao servidor. Aqui
      // o id serve só para montar as consultas: quem garante o acesso é o RLS.
      const {
        data: { session },
        error: authError,
      } = await supabase.auth.getSession();
      const authUser = session?.user;

      if (authError || !authUser) {
        setSaveMessage("Não foi possível carregar o usuário autenticado.");
        setIsLoading(false);
        return;
      }

      // Bio, aniversário, localização e site não são legíveis direto na tabela
      // (dependem da privacidade do perfil); o próprio usuário lê tudo por RPC.
      // Perfil e contagens em paralelo: uma ida ao servidor em vez de três.
      const [profileResult, followingResult, followersResult, flagResult] = await Promise.all([
        supabase.rpc("get_my_profile"),
        supabase
          .from("follows")
          .select("follower_id", { count: "exact", head: true })
          .eq("follower_id", authUser.id)
          .eq("status", "accepted"),
        supabase
          .from("follows")
          .select("follower_id", { count: "exact", head: true })
          .eq("following_id", authUser.id)
          .eq("status", "accepted"),
        // As tags não vêm de get_my_profile; a coluna é legível direto.
        supabase.from("profiles").select("tags").eq("id", authUser.id).maybeSingle(),
      ]);
      const { error } = profileResult;
      const data = profileResult.data?.[0];

      if (error) {
        console.error("Erro ao carregar o perfil (get_my_profile):", error);
        setSaveMessage("Não foi possível carregar seu perfil.");
        setIsLoading(false);
        return;
      }

      const fallbackName =
        authUser.user_metadata?.name ??
        authUser.email?.split("@")[0] ??
        "Usuário";

      const fallbackUsername =
        authUser.user_metadata?.username ??
        authUser.email?.split("@")[0]?.toLowerCase() ??
        "usuario";

      setProfile({
        id: authUser.id,
        name: data?.name ?? fallbackName,
        username: data?.username ?? fallbackUsername,
        bio: data?.bio ?? "",
        location: data?.location ?? "",
        website: data?.website ?? "",
        birthday: data?.birthday ?? "",
        avatarUrl: data?.avatar_url ?? "",
        headerUrl: data?.header_url ?? "",
        tags: (flagResult.data?.tags as ProfileTag[] | null) ?? [],
      });

      if (followingResult.error || followersResult.error) {
        console.error(
          "Erro ao carregar seguidores:",
          followingResult.error ?? followersResult.error,
        );
        setSaveMessage("Não foi possível carregar seguidores/seguindo agora.");
      } else {
        setFollowStats({
          followingCount: followingResult.count ?? 0,
          followersCount: followersResult.count ?? 0,
        });
      }

      setIsLoading(false);
    }

    void loadProfile();
  }, []);

  function handleChange<K extends keyof ProfileState>(key: K, value: ProfileState[K]) {
    setProfile((prev) => ({ ...prev, [key]: value }));
  }

  async function handleSaveProfile() {
    setSaveMessage("");

    if (!profile.id) {
      setSaveMessage("Usuário não identificado para salvar perfil.");
      return;
    }

    const cleanUsername = profile.username.trim().toLowerCase();
    if (!/^([a-z0-9_.]{3,20})$/.test(cleanUsername)) {
      setSaveMessage("O usuário deve ter 3 a 20 caracteres (letras, números, _ ou .).");
      return;
    }

    const cleanWebsite = profile.website.trim();
    const normalizedWebsite =
      cleanWebsite && !/^https?:\/\//i.test(cleanWebsite)
        ? `https://${cleanWebsite}`
        : cleanWebsite;

    const { error } = await supabase
      .from("profiles")
      .update({
        name: profile.name.trim(),
        username: cleanUsername,
        bio: profile.bio.trim() || null,
        location: profile.location.trim() || null,
        website: normalizedWebsite || null,
        birthday: profile.birthday || null,
        header_url: profile.headerUrl || null,
      })
      .eq("id", profile.id);

    if (error) {
      console.error("Erro ao salvar perfil:", error);
      setSaveMessage("Não foi possível salvar as alterações. Tente novamente em instantes.");
      return;
    }

    setProfile((prev) => ({
      ...prev,
      username: cleanUsername,
      website: normalizedWebsite,
    }));

    setIsEditing(false);
    setSaveMessage("Perfil atualizado com sucesso.");
  }

  async function handleAvatarUpload(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    e.target.value = "";

    if (!file) return;
    if (!profile.id) {
      setSaveMessage("Usuário não identificado para atualizar a foto.");
      return;
    }

    setIsUploadingAvatar(true);
    setSaveMessage("");

    const extension = file.name.split(".").pop()?.toLowerCase() || "jpg";
    const filePath = `${profile.id}/${Date.now()}.${extension}`;

    const { error: uploadError } = await supabase.storage
      .from("avatars")
      .upload(filePath, file, {
        upsert: true,
        contentType: file.type,
      });

    if (uploadError) {
      setSaveMessage(
        `Erro ao enviar foto (${uploadError.statusCode ?? "sem status"}): ${uploadError.message}. Verifique bucket avatars e policies.`,
      );
      setIsUploadingAvatar(false);
      return;
    }

    const {
      data: { publicUrl },
    } = supabase.storage.from("avatars").getPublicUrl(filePath);

    const { error: persistError } = await supabase
      .from("profiles")
      .update({
        name: profile.name.trim() || "Usuário",
        avatar_url: publicUrl,
      })
      .eq("id", profile.id);

    if (persistError) {
      console.error("Erro ao salvar avatar no perfil:", persistError);
      setSaveMessage("Não foi possível salvar as alterações. Tente novamente em instantes.");
      setIsUploadingAvatar(false);
      return;
    }

    // A imagem anterior não pode continuar pública pela URL antiga.
    try {
      await removeUserFiles(supabase, "avatars", profile.id, filePath);
    } catch (cleanupError) {
      console.error("Erro ao apagar imagens antigas (avatars):", cleanupError);
    }

    const {
      data: { user: currentUser },
    } = await supabase.auth.getUser();

    if (currentUser) {
      await supabase.auth.updateUser({
        data: {
          ...currentUser.user_metadata,
          avatar_url: publicUrl,
        },
      });
    }

    setProfile((prev) => ({ ...prev, avatarUrl: publicUrl }));
    setSaveMessage("Foto de perfil atualizada com sucesso.");
    setIsUploadingAvatar(false);
  }

  async function handleHeaderUpload(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    e.target.value = "";

    if (!file) return;
    if (!profile.id) {
      setSaveMessage("Usuário não identificado para atualizar a capa.");
      return;
    }

    setIsUploadingHeader(true);
    setSaveMessage("");

    const extension = file.name.split(".").pop()?.toLowerCase() || "jpg";
    const filePath = `${profile.id}/${Date.now()}.${extension}`;

    const { error: uploadError } = await supabase.storage
      .from("headers")
      .upload(filePath, file, {
        upsert: true,
        contentType: file.type,
      });

    if (uploadError) {
      setSaveMessage(
        `Erro ao enviar capa (${uploadError.statusCode ?? "sem status"}): ${uploadError.message}. Verifique bucket headers e policies.`,
      );
      setIsUploadingHeader(false);
      return;
    }

    const {
      data: { publicUrl },
    } = supabase.storage.from("headers").getPublicUrl(filePath);

    const { error: persistError } = await supabase
      .from("profiles")
      .update({
        name: profile.name.trim() || "Usuário",
        header_url: publicUrl,
      })
      .eq("id", profile.id);

    if (persistError) {
      console.error("Erro ao salvar capa no perfil:", persistError);
      setSaveMessage("Não foi possível salvar as alterações. Tente novamente em instantes.");
      setIsUploadingHeader(false);
      return;
    }

    // A imagem anterior não pode continuar pública pela URL antiga.
    try {
      await removeUserFiles(supabase, "headers", profile.id, filePath);
    } catch (cleanupError) {
      console.error("Erro ao apagar imagens antigas (headers):", cleanupError);
    }

    const {
      data: { user: currentUser },
    } = await supabase.auth.getUser();

    if (currentUser) {
      await supabase.auth.updateUser({
        data: {
          ...currentUser.user_metadata,
          header_url: publicUrl,
        },
      });
    }

    setProfile((prev) => ({ ...prev, headerUrl: publicUrl }));
    setSaveMessage("Header do perfil atualizado com sucesso.");
    setIsUploadingHeader(false);
  }

  const selectedTabEmptyState =
    activeTab === "posts"
      ? "Sem novos posts por aqui."
      : activeTab === "replies"
        ? "Nenhuma resposta ainda."
        : "Nenhuma mídia publicada ainda.";

  function getReplyPostImages(media?: PostMedia[] | null) {
    if (!Array.isArray(media) || media.length === 0) return [];

    return media.flatMap((item) => {
      if (item.media_type !== "image") return [];
      if (item.public_url) return [item.public_url];
      if (!item.storage_path) return [];
      return [supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl];
    });
  }

  return (
    <div className="w-dvw min-h-dvh overflow-hidden relative flex h-screen items-center justify-center bg-background font-sans gap-4">
      <PageAside />
      <MobileHeader />

      <main className="overflow-auto h-dvh flex-1 w-full flex items-start justify-center pt-24 gap-4 sm:pt-12 xl:pr-4">
        <ProfileSidebar
          alt="Foto de perfil"
          size={1}
          name={profile.name || "Carregando..."}
          at={profile.username || "usuario"}
          src={profile.avatarUrl || null}
          headerUrl={profile.headerUrl || null}
        />

        <section className="flex w-full min-w-0 max-w-4xl flex-col gap-4 px-3 md:px-4 pb-24 sm:pb-10">
          <div className="rounded-card overflow-hidden border border-border-base bg-surface shadow-card">
            <div className="relative h-38 md:h-56 gradient-to-l overflow-hidden">
              {profile.headerUrl && (
                <Image
                  src={profile.headerUrl}
                  alt="Capa do perfil"
                  fill
                  sizes="(max-width: 768px) 100vw, 896px"
                  className="absolute inset-0 h-full w-full object-cover"
                />
              )}
              {isEditing && (
                <label
                  htmlFor="header-upload"
                  className="absolute right-3 top-3 inline-flex cursor-pointer items-center gap-1.5 rounded-full border border-border-base bg-background/90 px-3 py-1.5 text-xs font-semibold text-foreground hover:bg-background"
                >
                  <CameraIcon size={14} weight="bold" />
                  {isUploadingHeader ? "Enviando capa..." : "Alterar capa"}
                </label>
              )}
              <input
                id="header-upload"
                type="file"
                accept="image/*"
                className="hidden"
                onChange={handleHeaderUpload}
                disabled={isUploadingHeader}
              />
            </div>

            <div className="px-5 md:px-7 pb-6 relative">
              <div className="-mt-13 md:-mt-16 flex items-end justify-between gap-4">
                <div className="flex flex-col items-start gap-2">
                  <div className="rounded-full border-4 border-background-raised">
                    <Avatar
                      src={profile.avatarUrl || null}
                      name={profile.name || "Usuário"}
                      sizes="xl"
                    />
                  </div>
                  {isEditing && (
                    <label
                      htmlFor="avatar-upload"
                      className="inline-flex cursor-pointer items-center gap-1.5 rounded-full border border-border-base bg-background px-3 py-1.5 text-xs font-semibold text-foreground hover:bg-background-raised"
                    >
                      <CameraIcon size={14} weight="bold" />
                      {isUploadingAvatar ? "Enviando..." : "Trocar foto"}
                    </label>
                  )}
                  <input
                    id="avatar-upload"
                    type="file"
                    accept="image/*"
                    className="hidden"
                    onChange={handleAvatarUpload}
                    disabled={isUploadingAvatar}
                  />
                </div>

                <button
                  type="button"
                  onClick={() => (isEditing ? handleSaveProfile() : setIsEditing(true))}
                  className="inline-flex items-center gap-2 rounded-full border border-border-base bg-background px-4 py-2 text-sm font-semibold text-foreground hover:bg-background-raised"
                >
                  <PencilSimpleLineIcon size={16} weight="bold" />
                  {isEditing ? "Salvar alterações" : "Editar perfil"}
                </button>
              </div>

              {isEditing ? (
                <div className="mt-6 grid gap-3 md:grid-cols-2">
                  <label className="flex flex-col gap-1 text-sm font-medium text-foreground">
                    Nome
                    <input
                      value={profile.name}
                      onChange={(e) => handleChange("name", e.target.value)}
                      className="rounded-lg border border-border-base bg-background px-3 py-2"
                    />
                  </label>
                  <label className="flex flex-col gap-1 text-sm font-medium text-foreground">
                    Usuário
                    <input
                      value={profile.username}
                      onChange={(e) =>
                        handleChange("username", e.target.value.replace(/\s+/g, "").toLowerCase())
                      }
                      className="rounded-lg border border-border-base bg-background px-3 py-2"
                    />
                  </label>
                  <label className="flex flex-col gap-1 text-sm font-medium text-foreground md:col-span-2">
                    Bio
                    <textarea
                      value={profile.bio}
                      onChange={(e) => handleChange("bio", e.target.value)}
                      className="min-h-24 rounded-lg border border-border-base bg-background px-3 py-2"
                    />
                  </label>
                  <label className="flex flex-col gap-1 text-sm font-medium text-foreground">
                    Localização
                    <input
                      value={profile.location}
                      onChange={(e) => handleChange("location", e.target.value)}
                      className="rounded-lg border border-border-base bg-background px-3 py-2"
                    />
                  </label>
                  <label className="flex flex-col gap-1 text-sm font-medium text-foreground">
                    Website
                    <input
                      value={profile.website}
                      onChange={(e) => handleChange("website", e.target.value)}
                      className="rounded-lg border border-border-base bg-background px-3 py-2"
                    />
                  </label>
                  <label className="flex flex-col gap-1 text-sm font-medium text-foreground md:col-span-2">
                    Data de aniversário
                    <input
                      type="date"
                      value={profile.birthday}
                      onChange={(e) => handleChange("birthday", e.target.value)}
                      className="rounded-lg border border-border-base bg-background px-3 py-2"
                    />
                  </label>
                </div>
              ) : (
                <>
                  <div className="mt-4">
                    <div className="flex flex-wrap items-center gap-2">
                      <h1 className="text-2xl font-black text-foreground tracking-tight">
                        {profile.name || "Usuário"}
                      </h1>
                      <ProfileTagBadges tags={profile.tags} />
                    </div>
                    <p className="text-subtitle">u/{profile.username || "usuario"}</p>
                    <p className="mt-3 text-foreground leading-relaxed max-w-2xl whitespace-pre-wrap break-words">
                      {profile.bio || "Adicione uma bio para aparecer aqui."}
                    </p>
                  </div>

                  <div className="mt-4 flex flex-wrap gap-x-4 gap-y-2 text-sm text-subtitle">
                    <span className="inline-flex items-center gap-1.5">
                      <MapPinIcon size={16} weight="fill" />
                      {profile.location || "Sem localização"}
                    </span>
                    <span className="inline-flex items-center gap-1.5">
                      <CalendarDotsIcon size={16} weight="fill" />
                      {profile.birthday || "Sem aniversário"}
                    </span>
                    {profile.website ? (
                      <Link
                        href={profile.website}
                        target="_blank"
                        className="inline-flex min-w-0 items-center gap-1.5 break-all text-foreground-brand hover:underline"
                      >
                        <GlobeHemisphereWestIcon size={16} weight="fill" />
                        {profile.website.replace(/^https?:\/\//, "")}
                      </Link>
                    ) : (
                      <span className="inline-flex items-center gap-1.5">
                        <GlobeHemisphereWestIcon size={16} weight="fill" />
                        Sem website
                      </span>
                    )}
                  </div>

                  <div className="mt-4 flex gap-6 text-sm">
                    <span className="text-foreground">
                      <strong className="font-extrabold">
                        {followStats.followingCount}
                      </strong>{" "}
                      <span className="text-subtitle">seguindo</span>
                    </span>
                    <span className="text-foreground">
                      <strong className="font-extrabold">
                        {followStats.followersCount}
                      </strong>{" "}
                      <span className="text-subtitle">seguidores</span>
                    </span>
                  </div>
                </>
              )}

              {isLoading && (
                <p className="mt-4 text-sm text-subtitle">Carregando dados do perfil...</p>
              )}

              {saveMessage && (
                <p className="mt-4 rounded-lg border border-border-base bg-background px-3 py-2 text-sm text-foreground">
                  {saveMessage}
                </p>
              )}
            </div>

            <div className="border-t border-border-base">
              <div className="grid grid-cols-3">
                {TABS.map((tab) => {
                  const active = tab.key === activeTab;
                  return (
                    <button
                      key={tab.key}
                      type="button"
                      onClick={() => setActiveTab(tab.key)}
                      aria-pressed={active}
                      className={`px-3 py-3 text-sm font-bold transition-colors ${
                        active
                          ? "text-foreground border-b-2 border-background-brand"
                          : "text-subtitle hover:text-foreground"
                      }`}
                    >
                      {tab.label}
                    </button>
                  );
                })}
              </div>

              <div className="px-1 sm:px-5 md:px-7 py-2">
                {postsError && (
                  <p className="py-2 text-sm text-red-600">{postsError}</p>
                )}
                {activeTab === "posts" ? (
                  <ul className="divide-y divide-border-base">
                    {postsLoading ? (
                      <li className="py-8 text-center text-foreground-muted">
                        Carregando posts...
                      </li>
                    ) : posts.length === 0 ? (
                      // Com erro, o aviso acima basta: não diz que não há posts.
                      !postsError && (
                        <li className="py-8 text-center text-foreground-muted">
                          Sem novos posts por aqui.
                        </li>
                      )
                    ) : (
                      posts.map((post) => (
                          <li key={post.id} className="py-4">
                            <PostCard
                              post={post}
                              canDelete={post.user_id === profile.id}
                              deleting={deletingPostId === post.id}
                              onDelete={deletePost}
                              detailHref={`/post/${post.id}`}
                            />
                          </li>
                        ))
                    )}
                    <LoadMoreButton as="li" onClick={() => void loadMore()} loading={loadingMore} failed={loadMoreFailed} hasMore={hasMore && !postsLoading} />
                  </ul>
                ) : activeTab === "replies" ? (
                  <div className="flex flex-col gap-4 py-3">
                    {repliesLoading ? (
                      <div className="py-8 text-center text-foreground-muted">
                        Carregando respostas...
                      </div>
                    ) : repliesError ? (
                      <div className="py-8 text-center text-red-600">{repliesError}</div>
                    ) : replies.length === 0 ? (
                      <div className="py-8 text-center text-foreground-muted">
                        Nenhuma resposta ainda.
                      </div>
                    ) : (
                      replies.map((reply) => {
                        const replyImages = getReplyPostImages(reply.posts?.media);
                        const commentImages = reply.media.flatMap((item) =>
                          item.media_type === "image" && item.storage_path
                            ? [supabase.storage.from("post-images").getPublicUrl(item.storage_path).data.publicUrl]
                            : [],
                        );
                        const commentGif = reply.media.find((item) => item.media_type === "gif");

                        return (
                          <article
                            key={reply.id}
                            className="rounded-2xl border border-border-base bg-background p-4"
                          >
                            <div className="flex items-start justify-between gap-4">
                              <div className="min-w-0 flex-1">
                                <p className="text-xs font-bold uppercase tracking-wider text-subtitle">
                                  Resposta em
                                </p>
                                <Link
                                  href={`/post/${reply.post_id}`}
                                  className="mt-1 block text-sm font-semibold text-foreground-brand hover:underline"
                                >
                                  Ver publicação original
                                </Link>
                              </div>
                              <span className="text-xs text-subtitle">
                                {new Date(reply.created_at).toLocaleDateString("pt-BR")}
                              </span>
                            </div>

                            {reply.posts && (
                              <div className="mt-4 rounded-xl border border-border-base bg-background-raised p-3">
                                <div className="flex items-center gap-3">
                                  <div className="size-10 overflow-hidden rounded-full">
                                    <Avatar
                                      src={reply.posts.profiles && !Array.isArray(reply.posts.profiles)
                                        ? reply.posts.profiles.avatar_url
                                        : null}
                                      name={
                                        reply.posts.profiles && !Array.isArray(reply.posts.profiles)
                                          ? reply.posts.profiles.name
                                          : "Usuário"
                                      }
                                      sizes="sm"
                                    />
                                  </div>
                                  <div className="min-w-0 flex-1">
                                    <p className="truncate text-sm font-bold text-foreground">
                                      {reply.posts.profiles && !Array.isArray(reply.posts.profiles)
                                        ? reply.posts.profiles.name
                                        : "Usuário"}
                                    </p>
                                    <p className="truncate text-xs text-subtitle">
                                      {reply.posts.profiles && !Array.isArray(reply.posts.profiles)
                                        ? `u/${reply.posts.profiles.username}`
                                        : "u/usuario"}
                                    </p>
                                  </div>
                                </div>

                                {!isMediaPlaceholder(reply.posts.content) && (
                                  <RichText
                                    text={reply.posts.content}
                                    className="mt-3 block line-clamp-3 text-sm text-foreground"
                                  />
                                )}

                                {replyImages.length > 0 && (
                                  <div className="mt-3 grid grid-cols-2 gap-2">
                                    {replyImages.slice(0, 4).map((imageUrl, index) => (
                                      <div
                                        key={`${reply.id}-image-${index}`}
                                        className="relative h-24 overflow-hidden rounded-lg"
                                      >
                                        <Image
                                          src={imageUrl}
                                          alt={`Imagem da publicação respondida ${index + 1}`}
                                          fill
                                          sizes="160px"
                                          className="object-cover"
                                        />
                                      </div>
                                    ))}
                                  </div>
                                )}
                              </div>
                            )}

                            <div className="mt-4 rounded-xl border border-border-base bg-background-raised p-3">
                              <p className="text-xs font-bold uppercase tracking-wider text-subtitle">
                                Seu comentário
                              </p>
                              {!isMediaPlaceholder(reply.content) && (
                                <RichText
                                  text={reply.content}
                                  className="mt-2 block text-sm leading-relaxed text-foreground"
                                />
                              )}
                              {commentGif && commentGif.external_id && commentGif.width && commentGif.height && (
                                <div className="mt-3">
                                  <GifMedia
                                    id={commentGif.external_id}
                                    width={commentGif.width}
                                    height={commentGif.height}
                                  />
                                </div>
                              )}
                              {commentImages.length > 0 && (
                                <div className="mt-3 grid grid-cols-2 gap-2">
                                  {commentImages.map((imageUrl, index) => (
                                    <div
                                      key={`${reply.id}-comment-image-${index}`}
                                      className="relative h-32 overflow-hidden rounded-lg"
                                    >
                                      <Image
                                        src={imageUrl}
                                        alt={`Foto ${index + 1} do seu comentário`}
                                        fill
                                        sizes="240px"
                                        className="object-cover"
                                      />
                                    </div>
                                  ))}
                                </div>
                              )}
                            </div>
                          </article>
                        );
                      })
                    )}
                  </div>
                ) : (
                  <div className="py-8 text-center text-subtitle text-sm">
                    {selectedTabEmptyState}
                  </div>
                )}
              </div>
            </div>
          </div>
        </section>

        <RightRail />
      </main>

      <MobileNav />
    </div>
  );
}
