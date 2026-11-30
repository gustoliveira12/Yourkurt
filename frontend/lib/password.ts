// Mesmas regras configuradas no Supabase Auth (painel e supabase/config.toml):
// pelo menos 8 caracteres, com letra minúscula, maiúscula, número e símbolo.
// O Supabase é quem garante as regras; aqui elas só dão a mensagem em
// português antes de enviar.
export const MIN_PASSWORD_LENGTH = 8;

// Os símbolos que o Supabase Auth aceita para a regra "symbols".
const PASSWORD_SYMBOLS = "!@#$%^&*()_+-=[]{};'\\:\"|<>?,./`~";

export const PASSWORD_RULES_HINT =
  "Mínimo de 8 caracteres, com letra maiúscula, letra minúscula, número e símbolo (como ! @ # $ %).";

// Devolve o que falta na senha, ou null se ela segue as regras.
export function passwordRuleError(password: string): string | null {
  const missing: string[] = [];
  if (!/[a-z]/.test(password)) missing.push("uma letra minúscula");
  if (!/[A-Z]/.test(password)) missing.push("uma letra maiúscula");
  if (!/[0-9]/.test(password)) missing.push("um número");
  if (![...password].some((char) => PASSWORD_SYMBOLS.includes(char))) {
    missing.push("um símbolo (como ! @ # $ %)");
  }

  if (password.length < MIN_PASSWORD_LENGTH) {
    return `A senha deve ter pelo menos ${MIN_PASSWORD_LENGTH} caracteres${
      missing.length ? `, com ${joinList(missing)}` : ""
    }.`;
  }
  if (missing.length) return `A senha precisa ter ${joinList(missing)}.`;
  return null;
}

function joinList(items: string[]) {
  if (items.length <= 1) return items.join("");
  return `${items.slice(0, -1).join(", ")} e ${items.at(-1)}`;
}

export function validateNewPassword(password: string, confirmPassword: string) {
  const ruleError = passwordRuleError(password);
  if (ruleError) return ruleError;

  if (password !== confirmPassword) {
    return "As senhas não coincidem.";
  }

  return null;
}

export function getAuthErrorMessage(rawMessage: string) {
  const lowered = rawMessage.toLowerCase();

  if (lowered.includes("rate limit") || lowered.includes("too many requests")) {
    return "Você atingiu o limite de envios por agora. Aguarde alguns minutos e tente novamente.";
  }

  if (lowered.includes("same password") || lowered.includes("different from the old")) {
    return "A nova senha deve ser diferente da senha atual.";
  }

  if (lowered.includes("pwned") || lowered.includes("known to be weak")) {
    return PWNED_PASSWORD_MESSAGE;
  }

  if (
    lowered.includes("weak") ||
    lowered.includes("at least") ||
    lowered.includes("should contain")
  ) {
    return `A senha não segue as regras. ${PASSWORD_RULES_HINT}`;
  }

  if (lowered.includes("already registered") || lowered.includes("already exists")) {
    return "Já existe uma conta com esse e-mail.";
  }

  if (lowered.includes("session") || lowered.includes("not authenticated")) {
    return "Sua sessão expirou. Entre novamente ou solicite um novo link.";
  }

  return rawMessage;
}

export const PWNED_PASSWORD_MESSAGE =
  "Essa senha já apareceu em vazamentos de dados de outros sites e pode ser adivinhada. Escolha outra senha.";
