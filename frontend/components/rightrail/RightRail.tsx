import type { ReactNode } from "react";
import SearchBox from "./SearchBox";
import TrendingList from "./TrendingList";

// Coluna da direita das telas sociais: busca em cima e assuntos do momento
// embaixo. Só aparece a partir de xl (1280px); abaixo disso a busca vem pelo
// item "Buscar" da navegação. Com `filters` (página /busca), o card de busca
// dá lugar aos filtros.
export default function RightRail({ filters, showSearch = true }: { filters?: ReactNode; showSearch?: boolean }) {
  return (
    <aside aria-label="Busca e assuntos" className="hidden xl:flex w-80 shrink-0 flex-col gap-4">
      {filters ?? (showSearch && (
        <div className="rounded-card bg-surface p-4 shadow-card">
          <SearchBox />
        </div>
      ))}
      <div className="rounded-card bg-surface p-4 shadow-card">
        <TrendingList when="xl" />
      </div>
    </aside>
  );
}
