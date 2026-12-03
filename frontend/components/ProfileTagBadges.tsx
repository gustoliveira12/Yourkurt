import { DevBadge } from "@/components/DevBadge";
import { YourkurtBadge } from "@/components/YourkurtBadge";

// Selos das tags do perfil, na ordem fixa Yourkurt e depois Dev.
export function ProfileTagBadges({ tags }: { tags: readonly string[] | null | undefined }) {
  return (
    <>
      {tags?.includes("yourkurt") && <YourkurtBadge />}
      {tags?.includes("dev") && <DevBadge />}
    </>
  );
}
