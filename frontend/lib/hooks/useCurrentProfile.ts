"use client";

import type { ProfileTag } from "@/lib/profileTags";
import { createClient } from "@/lib/supabase/client";
import { useEffect, useState } from "react";

export type CurrentProfile = {
  id: string;
  name: string;
  username: string;
  avatarUrl: string | null;
  headerUrl: string | null;
  isAdmin: boolean;
  isSuperAdmin: boolean;
  isTestAccount: boolean;
  tags: ProfileTag[];
};

const supabase = createClient();

export function useCurrentProfile() {
  const [profile, setProfile] = useState<CurrentProfile | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    async function loadProfile() {
      setLoading(true);
      setError(null);

      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();

      if (userError) {
        setError(userError.message);
      }

      if (!user) {
        setProfile(null);
        setLoading(false);
        return;
      }

      const { data, error: profileError } = await supabase
        .from("profiles")
        .select("id, name, username, avatar_url, header_url, is_test_account, tags")
        .eq("id", user.id)
        .maybeSingle();

      if (profileError) {
        setError(profileError.message);
      }

      const fallbackName =
        user.user_metadata?.name ?? user.email?.split("@")[0] ?? "Usuário";
      const fallbackUsername =
        user.user_metadata?.username ??
        user.email?.split("@")[0]?.toLowerCase() ??
        "usuario";

      const { data: permissionsData, error: permissionsError } = await supabase.rpc(
        "get_current_user_permissions",
      );

      if (permissionsError) {
        setError(permissionsError.message);
      }

      const isAdmin = Array.isArray(permissionsData)
        ? Boolean(permissionsData[0]?.is_admin)
        : false;
      const isSuperAdmin = Array.isArray(permissionsData)
        ? Boolean(permissionsData[0]?.is_super_admin)
        : false;

      setProfile({
        id: user.id,
        name: data?.name ?? fallbackName,
        username: data?.username ?? fallbackUsername,
        avatarUrl: data?.avatar_url ?? null,
        headerUrl: data?.header_url ?? null,
        isAdmin,
        isSuperAdmin,
        isTestAccount: Boolean(data?.is_test_account),
        tags: (data?.tags as ProfileTag[] | null) ?? [],
      });

      setLoading(false);
    }

    void loadProfile();
  }, []);

  return { profile, loading, error };
}
