import Link from "next/link";

export type FeedTab = "main" | "communities" | "following";

const TABS: { id: FeedTab; label: string; href: string }[] = [
  { id: "main", label: "Principal", href: "/" },
  { id: "communities", label: "Minhas comunidades", href: "/?aba=comunidades" },
  { id: "following", label: "Seguindo", href: "/?aba=seguindo" },
];

// Abas do feed da tela inicial. A aba fica no endereço (`?aba=`), então
// recarregar e o botão voltar do navegador a mantêm.
export default function FeedTabs({ active }: { active: FeedTab }) {
  return (
    <nav aria-label="Feeds" className="px-2 md:px-0">
      <ul className="flex w-full gap-1 overflow-x-auto rounded-full bg-background-raised p-1">
        {TABS.map((tab) => {
          const isActive = tab.id === active;
          return (
            <li key={tab.id} className="flex-1">
              <Link
                href={tab.href}
                aria-current={isActive ? "page" : undefined}
                className={`flex min-h-11 items-center justify-center rounded-full px-3 py-2 text-center text-sm font-bold leading-tight focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-foreground-brand ${
                  isActive
                    ? "bg-foreground text-background"
                    : "text-foreground-muted hover:bg-surface hover:text-foreground"
                }`}
              >
                {tab.label}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
