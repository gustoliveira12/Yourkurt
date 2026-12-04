// Selo da comunidade oficial. Mesmo tamanho do CommunityBadge.
export function OfficialBadge() {
  return (
    <span className="inline-flex shrink-0 items-center rounded-full border border-official-badge-border bg-official-badge-bg px-2 py-0.5 text-xs font-bold text-official-badge-fg">
      <span aria-hidden="true">Oficial</span>
      <span className="sr-only">Oficial, comunidade oficial do Yourkurt</span>
    </span>
  );
}
