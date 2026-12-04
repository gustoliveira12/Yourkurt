"use client";

import { COMMUNITY_THEMES, type CommunityTheme } from "@/lib/communities";
import {
  BookOpenIcon,
  BriefcaseIcon,
  CpuIcon,
  GameControllerIcon,
  MegaphoneIcon,
  MusicNotesIcon,
  SoccerBallIcon,
  type Icon,
} from "@phosphor-icons/react";
import { useRef } from "react";

const ICONS: Record<CommunityTheme, Icon> = {
  estudos: BookOpenIcon,
  tecnologia: CpuIcon,
  games: GameControllerIcon,
  esportes: SoccerBallIcon,
  musica: MusicNotesIcon,
  carreira: BriefcaseIcon,
  avisos_espro: MegaphoneIcon,
};

type Props = {
  value: CommunityTheme | "";
  onChange(theme: CommunityTheme): void;
  error?: string;
  // "Avisos do Espro" é reservado aos administradores do site (o banco também recusa).
  allowReserved?: boolean;
  // Tema já salvo da comunidade (na edição): o reservado continua à mostra
  // enquanto for o salvo, e dá para voltar a ele sem salvar (o banco aceita).
  savedTheme?: CommunityTheme;
  // Tema travado (comunidade oficial): nada muda.
  locked?: boolean;
};

const RESERVED_THEME: CommunityTheme = "avisos_espro";

export function ThemePicker({ value, onChange, error, allowReserved = false, savedTheme, locked = false }: Props) {
  const refs = useRef<(HTMLDivElement | null)[]>([]);
  // Sem permissão, o tema reservado some, a não ser que a comunidade já o tenha:
  // aí ele aparece marcado e desabilitado, sem dar para escolhê-lo de novo.
  const themes = COMMUNITY_THEMES.filter(
    (item) => allowReserved || item.value !== RESERVED_THEME || savedTheme === RESERVED_THEME,
  );
  // Quem não é admin só reaproveita o reservado se a comunidade já o tem salvo.
  const isDisabled = (theme: CommunityTheme) =>
    locked || (!allowReserved && theme === RESERVED_THEME && savedTheme !== RESERVED_THEME);
  const showReservedHint = !allowReserved && !locked && savedTheme === RESERVED_THEME;
  const describedBy = [error ? "theme-error" : null, showReservedHint ? "theme-reserved-hint" : null, locked ? "theme-locked-hint" : null]
    .filter(Boolean)
    .join(" ") || undefined;
  const count = themes.length;
  const selectedIndex = themes.findIndex((item) => item.value === value);
  // Nada escolhido, ou só o tema desabilitado: o Tab cai no primeiro cartão habilitado.
  const noEnabledSelection = selectedIndex === -1 || isDisabled(themes[selectedIndex].value);
  const firstEnabled = themes.findIndex((item) => !isDisabled(item.value));
  // Tudo travado: o cartão marcado ainda recebe o foco, para leitores de tela.
  const tabIndexFallback = firstEnabled === -1 ? selectedIndex : firstEnabled;

  function move(index: number, step: number) {
    let next = (index + step + count) % count;
    // Pula o que está desabilitado.
    for (let tries = 0; tries < count && isDisabled(themes[next].value); tries++) {
      next = (next + step + count) % count;
    }
    if (isDisabled(themes[next].value)) return;
    onChange(themes[next].value);
    refs.current[next]?.focus();
  }

  function onKeyDown(event: React.KeyboardEvent, index: number) {
    if (event.key === "ArrowRight" || event.key === "ArrowDown") {
      event.preventDefault();
      move(index, 1);
    } else if (event.key === "ArrowLeft" || event.key === "ArrowUp") {
      event.preventDefault();
      move(index, -1);
    } else if (event.key === " " || event.key === "Enter") {
      event.preventDefault();
      if (!isDisabled(themes[index].value)) onChange(themes[index].value);
    }
  }

  return (
    <div>
      <div
        role="radiogroup"
        aria-label="Tema da comunidade"
        aria-invalid={Boolean(error)}
        aria-describedby={describedBy}
        className="grid grid-cols-2 gap-3 sm:grid-cols-3"
      >
        {themes.map((item, index) => {
          const ThemeIcon = ICONS[item.value];
          const checked = item.value === value;
          // Só um cartão entra na ordem do Tab: o escolhido, ou o primeiro.
          const disabled = isDisabled(item.value);
          const tabbable = noEnabledSelection ? index === tabIndexFallback : checked;
          return (
            <div
              key={item.value}
              ref={(element) => {
                refs.current[index] = element;
              }}
              role="radio"
              aria-checked={checked}
              aria-disabled={disabled || undefined}
              tabIndex={tabbable ? 0 : -1}
              onClick={() => {
                if (!disabled) onChange(item.value);
              }}
              onKeyDown={(event) => onKeyDown(event, index)}
              className={`flex ${disabled ? "cursor-not-allowed opacity-60" : "cursor-pointer"} flex-col items-center gap-2 rounded-card border-2 px-3 py-4 text-center transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand ${
                checked
                  ? "border-foreground-brand bg-background-raised"
                  : "border-border-base bg-surface hover:bg-background-raised"
              }`}
            >
              <span
                aria-hidden="true"
                className={`inline-flex size-11 items-center justify-center rounded-full ${
                  checked ? "btn-gradient" : "bg-background-raised text-foreground"
                }`}
              >
                <ThemeIcon size={22} weight={checked ? "fill" : "regular"} />
              </span>
              <span className="text-sm font-bold text-foreground">{item.label}</span>
            </div>
          );
        })}
      </div>
      {showReservedHint && (
        <p id="theme-reserved-hint" className="mt-2 text-xs text-subtitle">
          Avisos do Espro é reservado aos administradores. Se trocar, não dá para voltar.
        </p>
      )}
      {locked && (
        <p id="theme-locked-hint" className="mt-2 text-xs text-subtitle">
          O tema da comunidade oficial não muda.
        </p>
      )}
      {error && (
        <p id="theme-error" role="alert" className="mt-2 text-sm text-red-700 dark:text-red-400">
          {error}
        </p>
      )}
    </div>
  );
}
