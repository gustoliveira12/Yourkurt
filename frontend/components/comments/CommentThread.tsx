"use client";

import { createContext, useContext, useState } from "react";
import CommentItem from "@/components/comments/CommentItem";
import {
  REPLIES_PREVIEW,
  type CommentNode,
  type CommentRow,
} from "@/lib/comments";
import type { CommunityBadgeKind } from "@/lib/communities";

/** O que a árvore inteira compartilha: quem vê, destaque, ramos abertos à força e ações. */
export type CommentsContextValue = {
  postId: string;
  viewerId: string | null;
  highlightedId: string | null;
  /** Ids de ramos que precisam ficar abertos (âncora ou resposta recém-publicada). */
  forced: ReadonlySet<string>;
  badgeFor: (userId: string) => CommunityBadgeKind | null;
  timeAgo: (date: string) => string;
  onCreated: (row: CommentRow) => void;
  toggleLike: (id: string) => Promise<string | null>;
  removeComment: (id: string) => Promise<string | null>;
};

export const CommentsContext = createContext<CommentsContextValue | null>(null);

export function useCommentsContext(): CommentsContextValue {
  const value = useContext(CommentsContext);
  if (!value) throw new Error("CommentsContext ausente");
  return value;
}

export type ThreadEntry = {
  node: CommentNode;
  /** Quando a resposta foi movida para o 3º nível: o autor do comentário respondido. */
  replyTo?: CommentNode;
  /** Mostra as respostas do próprio nó (falso na lista achatada do 3º nível). */
  withChildren: boolean;
};

type CommentThreadProps = {
  entries: ThreadEntry[];
  level: number;
  /** Primeiro nível mostra tudo; nos ramos vale o "Ver mais N respostas". */
  limited: boolean;
};

export default function CommentThread({ entries, level, limited }: CommentThreadProps) {
  const { forced } = useCommentsContext();
  const [expanded, setExpanded] = useState(false);

  // Se a âncora ou uma resposta nova está escondida, a lista abre sozinha.
  const hiddenHasForced = entries.slice(REPLIES_PREVIEW).some((e) => forced.has(e.node.id));
  const showAll = !limited || expanded || hiddenHasForced;
  const visible = showAll ? entries : entries.slice(0, REPLIES_PREVIEW);
  const hidden = entries.length - visible.length;

  return (
    <div className="flex flex-col gap-3">
      {visible.map((entry) => (
        <CommentItem
          key={entry.node.id}
          node={entry.node}
          level={level}
          replyTo={entry.replyTo}
          withChildren={entry.withChildren}
        />
      ))}
      {hidden > 0 && (
        <button
          type="button"
          onClick={() => setExpanded(true)}
          className="min-h-11 w-fit rounded-sm px-2 text-left text-sm font-bold text-foreground-brand hover:underline"
        >
          Ver mais {hidden} {hidden === 1 ? "resposta" : "respostas"}
        </button>
      )}
    </div>
  );
}
