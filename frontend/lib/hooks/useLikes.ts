"use client";

import { createClient } from "@/lib/supabase/client";
import { useState } from "react";

const supabase = createClient();

// Não consulta nada ao montar: o estado inicial vem da linha do post. O id da
// pessoa só é lido da sessão salva no navegador no primeiro clique.
export function useLikes(postId: string, initialLikesCount: number, initialLiked: boolean) {
  const [liked, setLiked] = useState(initialLiked);
  const [likesCount, setLikesCount] = useState(initialLikesCount);
  const [isToggling, setIsToggling] = useState(false);

  async function toggleLike() {
    if (isToggling) return;
    setIsToggling(true);

    const {
      data: { session },
    } = await supabase.auth.getSession();
    const userId = session?.user?.id;
    if (!userId) {
      setIsToggling(false);
      return;
    }

    if (liked) {
      setLiked(false);
      setLikesCount((prev) => Math.max(0, prev - 1));

      const { error } = await supabase
        .from("reactions")
        .delete()
        .eq("post_id", postId)
        .eq("user_id", userId)
        .eq("type", "like");

      if (error) {
        setLiked(true);
        setLikesCount((prev) => prev + 1);
      }
    } else {
      setLiked(true);
      setLikesCount((prev) => prev + 1);

      const { error } = await supabase.from("reactions").insert({
        post_id: postId,
        user_id: userId,
        type: "like",
      });
      if (error) {
        setLiked(false);
        setLikesCount((prev) => Math.max(0, prev - 1));
      }
    }

    setIsToggling(false);
  }

  return { liked, likesCount, toggleLike, isToggling };
}
