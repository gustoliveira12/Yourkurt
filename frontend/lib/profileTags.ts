// Tags fixas do perfil (enum profile_tag no banco), dadas só pelo super admin.
export type ProfileTag = "dev" | "yourkurt";

export function hasYourkurtTag(tags: readonly ProfileTag[] | null | undefined): boolean {
  return Boolean(tags?.includes("yourkurt"));
}

export function hasDevTag(tags: readonly ProfileTag[] | null | undefined): boolean {
  return Boolean(tags?.includes("dev"));
}
