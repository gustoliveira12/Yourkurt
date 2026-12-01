"use client";

import { Avatar } from "@/components/Avatar";
import { DevBadge } from "@/components/DevBadge";
import { YourkurtBadge } from "@/components/YourkurtBadge";
import { communityHref } from "@/lib/communities";
import { profileHref } from "@/lib/profile";
import { hasYourkurtTag, type ProfileTag } from "@/lib/profileTags";
import { createClient } from "@/lib/supabase/client";
import { MagnifyingGlassIcon } from "@phosphor-icons/react";
import { useRouter } from "next/navigation";
import { useEffect, useId, useRef, useState } from "react";

type ProfileHit = {
  id: string;
  name: string;
  username: string;
  avatar_url: string | null;
  is_test_account: boolean;
  tags: ProfileTag[] | null;
};
type CommunityHit = { id: string; name: string; slug: string };

type Option = { id: string; href: string; kind: "profile" | "community"; profile?: ProfileHit; community?: CommunityHit };

const supabase = createClient();
const MIN_CHARS = 2;
const DEBOUNCE_MS = 250;
const PER_GROUP = 5;

type SearchBoxProps = {
  autoFocus?: boolean;
  defaultValue?: string;
  // Parâmetros da URL que a nova busca mantém (na página /busca: tab, de e onde).
  preserveParams?: Record<string, string>;
};

// Campo de busca com sugestões (padrão APG "combobox with listbox popup").
export default function SearchBox({ autoFocus = false, defaultValue = "", preserveParams }: SearchBoxProps) {
  const router = useRouter();
  const uid = useId();
  const listId = `${uid}-list`;
  const [value, setValue] = useState(defaultValue);
  const [profiles, setProfiles] = useState<ProfileHit[]>([]);
  const [communities, setCommunities] = useState<CommunityHit[]>([]);
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(-1);
  // Contador de requisição: só a resposta da busca mais recente pode aparecer.
  const requestId = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const options: Option[] = [
    ...profiles.map((p): Option => ({ id: `${uid}-p-${p.id}`, href: profileHref(p.username) ?? "/", kind: "profile", profile: p })),
    ...communities.map((c): Option => ({ id: `${uid}-c-${c.id}`, href: communityHref(c.slug), kind: "community", community: c })),
  ];
  const showList = open && options.length > 0;

  useEffect(() => () => {
    if (timer.current) clearTimeout(timer.current);
    requestId.current++; // nenhuma resposta em andamento mexe no estado depois de desmontar
  }, []);

  const activeId = active >= 0 ? options[active]?.id : undefined;
  // Mantém a opção ativa visível quando a lista rola.
  useEffect(() => {
    if (activeId) document.getElementById(activeId)?.scrollIntoView({ block: "nearest" });
  }, [activeId]);

  function clearSuggestions() {
    setProfiles([]);
    setCommunities([]);
    setActive(-1);
  }

  function schedule(text: string) {
    if (timer.current) clearTimeout(timer.current);
    const q = text.trim();
    // Cada digitação invalida as buscas em andamento.
    const mine = ++requestId.current;
    if (q.length < MIN_CHARS || q.startsWith("#")) {
      clearSuggestions();
      return;
    }
    timer.current = setTimeout(async () => {
      const [p, c] = await Promise.all([
        supabase.rpc("search_profiles", { p_query: q, p_limit: PER_GROUP }),
        supabase.rpc("search_communities", { p_query: q, p_limit: PER_GROUP }),
      ]);
      if (mine !== requestId.current) return; // resposta antiga
      if (p.error) console.error("Erro na busca de perfis:", p.error);
      if (c.error) console.error("Erro na busca de comunidades:", c.error);
      setProfiles(((p.data ?? []) as ProfileHit[]).slice(0, PER_GROUP));
      setCommunities(((c.data ?? []) as CommunityHit[]).slice(0, PER_GROUP));
      setActive(-1);
      setOpen(true);
    }, DEBOUNCE_MS);
  }

  function goToResults() {
    const q = value.trim();
    if (!q) return;
    setOpen(false);
    const params = new URLSearchParams({ q, ...preserveParams });
    params.set("q", q);
    router.push(`/busca?${params.toString()}`);
  }

  function onKeyDown(e: React.KeyboardEvent<HTMLInputElement>) {
    if (e.key === "ArrowDown") {
      if (options.length === 0) return;
      e.preventDefault();
      setOpen(true);
      setActive((i) => (i + 1) % options.length);
    } else if (e.key === "ArrowUp") {
      if (options.length === 0) return;
      e.preventDefault();
      setOpen(true);
      setActive((i) => (i <= 0 ? options.length - 1 : i - 1));
    } else if (e.key === "Enter") {
      if (e.nativeEvent.isComposing) return; // Enter da composição (IME) não envia
      e.preventDefault();
      if (showList && active >= 0 && options[active]) {
        setOpen(false);
        router.push(options[active].href);
      } else {
        goToResults();
      }
    } else if (e.key === "Escape") {
      // Com a lista aberta, Esc só fecha: o type="search" apagaria o texto.
      if (showList) e.preventDefault();
      setOpen(false);
      setActive(-1);
    }
  }

  function renderOption(opt: Option) {
    const index = options.indexOf(opt);
    const selected = index === active;
    return (
      <li
        key={opt.id}
        id={opt.id}
        role="option"
        aria-selected={selected}
        onClick={() => {
          setOpen(false);
          router.push(opt.href);
        }}
        onMouseMove={() => setActive(index)}
        className={`flex cursor-pointer items-center gap-3 rounded-lg px-2 py-2 ${selected ? "bg-background-raised" : ""}`}
      >
        {opt.profile ? (
          <>
            <Avatar sizes="sm" src={opt.profile.avatar_url} name={opt.profile.name} decorative />
            <span className="min-w-0 flex-1">
              <span className="flex items-center gap-2">
                <span className="truncate font-bold text-foreground">{opt.profile.name}</span>
                {hasYourkurtTag(opt.profile.tags) && <YourkurtBadge />}
                {opt.profile.is_test_account && <DevBadge />}
              </span>
              <span className="block truncate text-xs text-subtitle">u/{opt.profile.username}</span>
            </span>
          </>
        ) : (
          <span className="min-w-0 flex-1">
            <span className="block truncate font-bold text-foreground">{opt.community?.name}</span>
            <span className="block truncate text-xs text-subtitle">c/{opt.community?.slug}</span>
          </span>
        )}
      </li>
    );
  }

  const profileOptions = options.filter((o) => o.kind === "profile");
  const communityOptions = options.filter((o) => o.kind === "community");

  return (
    <div className="relative w-full">
      <label htmlFor={`${uid}-input`} className="sr-only">
        Buscar no Yourkurt
      </label>
      <div className="relative">
        <MagnifyingGlassIcon
          aria-hidden="true"
          size={18}
          weight="bold"
          className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-subtitle"
        />
        <input
          id={`${uid}-input`}
          type="search"
          role="combobox"
          aria-expanded={showList}
          aria-controls={listId}
          aria-autocomplete="list"
          aria-activedescendant={showList && active >= 0 ? options[active]?.id : undefined}
          autoComplete="off"
          autoFocus={autoFocus}
          placeholder="Buscar no Yourkurt"
          value={value}
          onChange={(e) => {
            setValue(e.target.value);
            setActive(-1); // durante o debounce, Enter não abre resultado do texto antigo
            setOpen(true);
            schedule(e.target.value);
          }}
          onFocus={() => setOpen(true)}
          onBlur={() => setOpen(false)}
          onKeyDown={onKeyDown}
          className="w-full rounded-full border border-border-base bg-background py-2.5 pl-10 pr-4 text-foreground placeholder:text-subtitle focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand"
        />
      </div>
      <div
        id={listId}
        role="listbox"
        aria-label="Sugestões de busca"
        hidden={!showList}
        // mouseDown evita que o campo perca o foco ao clicar numa opção ou na barra de rolagem.
        onMouseDown={(e) => e.preventDefault()}
        className="absolute left-0 right-0 top-full z-30 mt-2 max-h-96 overflow-y-auto rounded-card border border-border-base bg-surface p-2 shadow-card"
      >
        {profileOptions.length > 0 && (
          <ul role="group" aria-labelledby={`${uid}-gp`}>
            <li role="presentation" id={`${uid}-gp`} className="px-2 py-1 text-xs font-bold uppercase text-subtitle">
              Perfis
            </li>
            {profileOptions.map(renderOption)}
          </ul>
        )}
        {communityOptions.length > 0 && (
          <ul role="group" aria-labelledby={`${uid}-gc`}>
            <li role="presentation" id={`${uid}-gc`} className="px-2 py-1 text-xs font-bold uppercase text-subtitle">
              Comunidades
            </li>
            {communityOptions.map(renderOption)}
          </ul>
        )}
      </div>
    </div>
  );
}
