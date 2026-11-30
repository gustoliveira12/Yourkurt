import type { NextConfig } from "next";

// Libera o next/image só para os arquivos públicos do Storage do projeto
// Supabase configurado no .env.
const supabaseHostname = (() => {
  try {
    return process.env.NEXT_PUBLIC_SUPABASE_URL
      ? new URL(process.env.NEXT_PUBLIC_SUPABASE_URL).hostname
      : undefined;
  } catch {
    return undefined;
  }
})();

// Cabeçalhos de segurança em todas as respostas.
// - CSP só com diretivas que não mexem em scripts, estilos ou imagens: proíbe
//   o site dentro de iframe de outro (clickjacking), <object>/<embed>, troca
//   do <base> e envio de formulário para outro site. Uma CSP completa (scripts,
//   imagens do Supabase e da GIPHY) fica para depois, começando em Report-Only.
// - X-Frame-Options repete o frame-ancestors para navegadores antigos.
// - HSTS sem includeSubDomains/preload, que são compromissos do domínio inteiro.
const securityHeaders = [
  {
    key: "Content-Security-Policy",
    value: "frame-ancestors 'none'; object-src 'none'; base-uri 'self'; form-action 'self'",
  },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  {
    key: "Permissions-Policy",
    value: "camera=(), microphone=(), geolocation=(), browsing-topics=()",
  },
  { key: "Strict-Transport-Security", value: "max-age=63072000" },
];

const nextConfig: NextConfig = {
  // Não anuncia "X-Powered-By: Next.js".
  poweredByHeader: false,
  async headers() {
    return [{ source: "/:path*", headers: securityHeaders }];
  },
  turbopack: {
    root: "../",
  },
  images: {
    qualities: [75, 90, 100],
    // O otimizador recusa hosts em IP privado (127.0.0.1 do Storage local);
    // liberado só fora de produção, para o dev com Supabase local.
    dangerouslyAllowLocalIP: process.env.NODE_ENV !== "production",
    remotePatterns: [
      ...(supabaseHostname
        ? [
            {
              protocol: "https" as const,
              hostname: supabaseHostname,
              pathname: "/storage/v1/object/public/**",
            },
          ]
        : []),
      // Storage do Supabase local (npx supabase start), só em http.
      {
        protocol: "http" as const,
        hostname: "127.0.0.1",
        port: "54321",
        pathname: "/storage/v1/object/public/**",
      },
    ],
  },
};

export default nextConfig;
