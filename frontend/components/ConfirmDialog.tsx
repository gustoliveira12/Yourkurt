"use client";

import { createContext, useCallback, useContext, useId, useRef, useState } from "react";

// Confirmação da própria página, no lugar do window.confirm. O navegador pode
// bloquear as janelas nativas (o Chrome oferece "impedir esta página de criar
// outras caixas de diálogo"), e aí o window.confirm devolve false na hora: o
// botão parece não fazer nada. Um <dialog> da página não pode ser bloqueado.
//
// Uso: const confirm = useConfirm();
//      if (!(await confirm({ message: "Apagar este post?", confirmLabel: "Apagar", danger: true }))) return;

export type ConfirmOptions = {
  /** Pergunta principal, em uma frase. */
  message: string;
  /** Detalhe opcional, abaixo da pergunta. */
  detail?: string;
  /** Texto do botão que confirma. Padrão: "Confirmar". */
  confirmLabel?: string;
  /** Pinta o botão de confirmar de vermelho, para ações que apagam ou removem. */
  danger?: boolean;
};

type ConfirmFn = (options: ConfirmOptions) => Promise<boolean>;

const ConfirmContext = createContext<ConfirmFn | null>(null);

export function useConfirm(): ConfirmFn {
  const confirm = useContext(ConfirmContext);
  if (!confirm) throw new Error("useConfirm precisa estar dentro de <ConfirmProvider>.");
  return confirm;
}

export function ConfirmProvider({ children }: { children: React.ReactNode }) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const resolveRef = useRef<((value: boolean) => void) | null>(null);
  const [options, setOptions] = useState<ConfirmOptions | null>(null);
  const titleId = useId();
  const detailId = useId();

  // Quem chama espera a resposta; fechar por Esc, pelo fundo ou por Cancelar
  // conta como "não".
  const settle = useCallback((value: boolean) => {
    const resolve = resolveRef.current;
    resolveRef.current = null;
    dialogRef.current?.close();
    resolve?.(value);
  }, []);

  const confirm = useCallback<ConfirmFn>(
    (next) =>
      new Promise<boolean>((resolve) => {
        // Uma pergunta por vez: se outra estava aberta, ela conta como "não".
        resolveRef.current?.(false);
        resolveRef.current = resolve;
        setOptions(next);
        const dialog = dialogRef.current;
        if (dialog && !dialog.open) dialog.showModal();
      }),
    [],
  );

  return (
    <ConfirmContext.Provider value={confirm}>
      {children}
      <dialog
        ref={dialogRef}
        aria-labelledby={titleId}
        aria-describedby={options?.detail ? detailId : undefined}
        // Esc dispara "cancel" e depois "close"; o close cobre os dois.
        onClose={() => {
          if (resolveRef.current) settle(false);
        }}
        onClick={(e) => {
          // Clique no fundo escuro (fora da caixa) cancela.
          if (e.target === e.currentTarget) settle(false);
        }}
        className="m-auto w-[min(28rem,calc(100dvw-2rem))] rounded-card bg-surface p-0 text-foreground shadow-card backdrop:bg-black/60"
      >
        <div className="flex flex-col gap-4 p-5">
          <div className="flex flex-col gap-1">
            <h2 id={titleId} className="text-base font-bold text-foreground">
              {options?.message}
            </h2>
            {options?.detail && (
              <p id={detailId} className="text-sm text-subtitle">
                {options.detail}
              </p>
            )}
          </div>
          {/* Cancelar vem primeiro: o showModal foca o primeiro botão, e o
              Enter sem querer não confirma uma ação que apaga. */}
          <div className="flex flex-wrap justify-end gap-2">
            <button
              type="button"
              onClick={() => settle(false)}
              className="rounded-lg border border-border-base px-4 py-2 text-sm font-semibold text-foreground hover:bg-background-raised focus-visible:outline-2 focus-visible:outline-offset-2"
            >
              Cancelar
            </button>
            <button
              type="button"
              onClick={() => settle(true)}
              className={
                options?.danger
                  ? "rounded-lg bg-red-600 px-4 py-2 text-sm font-semibold text-white hover:bg-red-700 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-red-600"
                  : "rounded-lg btn-gradient px-4 py-2 text-sm font-semibold hover:brightness-110 focus-visible:outline-2 focus-visible:outline-offset-2"
              }
            >
              {options?.confirmLabel ?? "Confirmar"}
            </button>
          </div>
        </div>
      </dialog>
    </ConfirmContext.Provider>
  );
}
