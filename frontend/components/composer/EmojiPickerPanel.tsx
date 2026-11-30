"use client";

// Único arquivo (fora tipos) que importa o valor de "emoji-picker-react": é
// carregado sob demanda pelo EmojiButton para a biblioteca não entrar no bundle
// inicial das páginas.
import EmojiPicker, { Categories, Theme, type EmojiClickData } from "emoji-picker-react";

const CATEGORIES = [
  { category: Categories.SUGGESTED, name: "Usados recentemente" },
  { category: Categories.SMILEYS_PEOPLE, name: "Carinhas e pessoas" },
  { category: Categories.ANIMALS_NATURE, name: "Animais e natureza" },
  { category: Categories.FOOD_DRINK, name: "Comidas e bebidas" },
  { category: Categories.TRAVEL_PLACES, name: "Viagens e lugares" },
  { category: Categories.ACTIVITIES, name: "Atividades" },
  { category: Categories.OBJECTS, name: "Objetos" },
  { category: Categories.SYMBOLS, name: "Símbolos" },
  { category: Categories.FLAGS, name: "Bandeiras" },
];

type EmojiPickerPanelProps = {
  /** Tema do site; sem data-theme vale a preferência do sistema. */
  theme: "light" | "dark" | "auto";
  onPick: (emoji: string) => void;
};

export default function EmojiPickerPanel({ theme, onPick }: EmojiPickerPanelProps) {
  return (
    <div className="yk-emoji-picker w-full">
      <EmojiPicker
        theme={theme === "dark" ? Theme.DARK : theme === "light" ? Theme.LIGHT : Theme.AUTO}
        categories={CATEGORIES}
        searchPlaceholder="Buscar emoji (em inglês)"
        lazyLoadEmojis
        // O seletor de tom de pele (28px) fica abaixo dos 44px de alvo.
        skinTonesDisabled
        previewConfig={{ showPreview: false }}
        onEmojiClick={(data: EmojiClickData) => onPick(data.emoji)}
        width="100%"
        // Cabe na folha do celular mesmo com a tela deitada (a folha tem 70dvh).
        height="min(380px, calc(70dvh - 1rem))"
        style={{ maxWidth: 350 }}
      />
    </div>
  );
}
