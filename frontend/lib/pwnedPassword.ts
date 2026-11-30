// Confere se a senha já apareceu em vazamentos, pela API gratuita Pwned
// Passwords (Have I Been Pwned). A senha não sai do aparelho: o navegador
// calcula o SHA-1 dela e envia só os 5 primeiros caracteres do hash. A API
// devolve todos os hashes vazados que começam assim, e a comparação final é
// feita aqui. O cabeçalho Add-Padding faz a resposta ter tamanho parecido para
// qualquer prefixo.
//
// A checagem é um reforço: o plano gratuito do Supabase não tem a proteção
// contra senhas vazadas no servidor. Se a API não responder, a pessoa segue
// (as regras de força do Supabase continuam valendo).

const RANGE_URL = "https://api.pwnedpasswords.com/range/";
const TIMEOUT_MS = 5000;

export type PwnedCheck = "pwned" | "ok" | "unavailable";

async function sha1Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-1", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0"))
    .join("")
    .toUpperCase();
}

export async function checkPwnedPassword(password: string): Promise<PwnedCheck> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
  try {
    const hash = await sha1Hex(password);
    const prefix = hash.slice(0, 5);
    const suffix = hash.slice(5);

    const response = await fetch(RANGE_URL + prefix, {
      headers: { "Add-Padding": "true" },
      signal: controller.signal,
      cache: "no-store",
      referrerPolicy: "no-referrer",
    });
    if (!response.ok) return "unavailable";

    const body = await response.text();
    for (const line of body.split("\n")) {
      const [candidate, count] = line.trim().split(":");
      // As linhas de enchimento (Add-Padding) vêm com contagem 0.
      if (candidate === suffix && Number(count) > 0) return "pwned";
    }
    return "ok";
  } catch {
    return "unavailable";
  } finally {
    clearTimeout(timer);
  }
}
