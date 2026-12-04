// Etiqueta dos posts marcados como Alerta. Mesmo tamanho do CommunityBadge.
export function AlertBadge() {
  return (
    <span className="inline-flex shrink-0 items-center rounded-full border border-alert-badge-border bg-alert-badge-bg px-2 py-0.5 text-xs font-bold text-alert-badge-fg">
      <span aria-hidden="true">Alerta</span>
      <span className="sr-only">Alerta, aviso importante do Yourkurt</span>
    </span>
  );
}
