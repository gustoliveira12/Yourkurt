import { BadgeCheck } from "lucide-react";

// Tag das pessoas oficiais do Yourkurt, marcada só pelo super admin. Mesmo
// tamanho do DevBadge, no degradê da marca para se destacar das outras.
export function YourkurtBadge() {
  return (
    <span
      title="Conta oficial do Yourkurt"
      className="inline-flex shrink-0 items-center gap-1 rounded-full border border-yourkurt-badge-border bg-linear-to-r from-yourkurt-badge-from via-yourkurt-badge-via to-yourkurt-badge-to px-2 py-0.5 text-xs font-bold text-yourkurt-badge-fg"
    >
      <BadgeCheck size={12} strokeWidth={2.5} aria-hidden="true" />
      <span aria-hidden="true">Yourkurt</span>
      <span className="sr-only">Yourkurt, conta oficial</span>
    </span>
  );
}
