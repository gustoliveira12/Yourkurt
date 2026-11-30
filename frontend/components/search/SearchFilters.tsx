"use client";

import { useId } from "react";

export type SearchFiltersValue = {
  people: "anyone" | "following";
  where: "anywhere" | "my_communities";
};

type Props = {
  value: SearchFiltersValue;
  onChange: (value: SearchFiltersValue) => void;
};

function Group<T extends string>({
  legend,
  name,
  options,
  value,
  onSelect,
}: {
  legend: string;
  name: string;
  options: { value: T; label: string }[];
  value: T;
  onSelect: (value: T) => void;
}) {
  return (
    <fieldset className="flex flex-col gap-1">
      <legend className="mb-1 text-sm font-bold text-subtitle">{legend}</legend>
      {options.map((opt) => (
        <label
          key={opt.value}
          className="flex cursor-pointer items-center justify-between gap-3 rounded-lg px-2 py-2 text-foreground hover:bg-background-raised has-focus-visible:outline-2 has-focus-visible:outline-offset-2 has-focus-visible:outline-foreground-brand"
        >
          <span>{opt.label}</span>
          <input
            type="radio"
            name={name}
            value={opt.value}
            checked={value === opt.value}
            onChange={() => onSelect(opt.value)}
            className="size-5 shrink-0 cursor-pointer accent-foreground-brand"
          />
        </label>
      ))}
    </fieldset>
  );
}

// Card "Filtros de busca": quem publicou e onde. Cada aba usa só o que faz sentido para ela.
export default function SearchFilters({ value, onChange }: Props) {
  const uid = useId();
  return (
    <section aria-labelledby={`${uid}-title`} className="rounded-card bg-surface p-4 shadow-card">
      <h2 id={`${uid}-title`} className="mb-3 text-lg font-black text-foreground">
        Filtros de busca
      </h2>
      <div className="flex flex-col gap-4">
        <Group
          legend="Pessoas"
          name={`${uid}-people`}
          options={[
            { value: "anyone", label: "Qualquer pessoa" },
            { value: "following", label: "Pessoas que você segue" },
          ]}
          value={value.people}
          onSelect={(people) => onChange({ ...value, people })}
        />
        <div className="h-px bg-border-base" />
        <Group
          legend="Onde"
          name={`${uid}-where`}
          options={[
            { value: "anywhere", label: "Em qualquer lugar" },
            { value: "my_communities", label: "Nas minhas comunidades" },
          ]}
          value={value.where}
          onSelect={(where) => onChange({ ...value, where })}
        />
      </div>
    </section>
  );
}
