import { themeLabel, type CommunityTheme } from "@/lib/communities";

// Selo do tema da comunidade, no mesmo estilo do CommunityBadge.
export function ThemeBadge({ theme }: { theme: CommunityTheme }) {
  return (
    <span className="inline-flex shrink-0 items-center rounded-full border border-border-base bg-background-raised px-2 py-0.5 text-xs font-bold text-foreground-brand">
      <span aria-hidden="true">{themeLabel(theme)}</span>
      <span className="sr-only">Tema: {themeLabel(theme)}</span>
    </span>
  );
}
