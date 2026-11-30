"use client";

import type { CommentSort } from "@/lib/comments";

const OPTIONS: { value: CommentSort; label: string }[] = [
  { value: "relevant", label: "Mais relevantes" },
  { value: "recent", label: "Mais recentes" },
  { value: "oldest", label: "Mais antigos" },
];

export default function CommentSortSelect({
  value,
  onChange,
}: {
  value: CommentSort;
  onChange: (next: CommentSort) => void;
}) {
  return (
    <label className="flex items-center gap-2 text-sm text-subtitle">
      <span>Ordenar</span>
      <select
        value={value}
        onChange={(e) => onChange(e.target.value as CommentSort)}
        className="min-h-11 rounded-control border border-border-base bg-background px-3 text-sm font-medium text-foreground"
      >
        {OPTIONS.map((option) => (
          <option key={option.value} value={option.value}>
            {option.label}
          </option>
        ))}
      </select>
    </label>
  );
}
