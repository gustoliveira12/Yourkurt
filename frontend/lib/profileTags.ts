// Tags fixas do perfil (enum profile_tag no banco), dadas só pelo super admin.
// O Dev ainda é lido de is_test_account; a lista aqui já tem o valor para
// quando ele passar para profiles.tags.
export type ProfileTag = "dev" | "yourkurt";

export function hasYourkurtTag(tags: readonly ProfileTag[] | null | undefined): boolean {
  return Boolean(tags?.includes("yourkurt"));
}
