# Yourkurt

Yourkurt é uma rede social interna inspirada no Orkut, focada em perfis, posts e interações entre usuários de um mesmo ambiente organizacional. É um projeto da turma 17256 dos aprendizes do Espro e está em desenvolvimento ativo.

## Funcionalidades

**Conta e autenticação**
- Cadastro com verificação de e-mail e login.
- Recuperação de senha por e-mail e troca de senha nas configurações.
- Senhas com pelo menos 8 caracteres, letra maiúscula, minúscula, número e símbolo. Ao criar ou trocar a senha, o site confere se ela já apareceu em vazamentos (Pwned Passwords, enviando só o começo do hash da senha).
- Exclusão da própria conta.

**Perfis e seguidores**
- Perfil com avatar, imagem de capa e dados editáveis.
- Perfis públicos em `/u/<username>`, com botão de seguir e contagem de seguidores e seguindo.
- Perfil privado: seguir vira um pedido que o dono aceita ou recusa, e só seguidores aprovados veem posts, bio, localização, site e aniversário.
- Do aniversário, as outras pessoas veem só o dia e o mês.
- Amigos são as pessoas que você segue e que seguem você de volta; a página `/friends` lista amigos, seguidores e quem você segue.

**Posts e interações**
- Feed de posts com até 2.500 caracteres e várias imagens por post (comprimidas no navegador antes do envio).
- GIFs da GIPHY (um por post, sem misturar com fotos) e seletor de emojis na caixa de post. O Yourkurt guarda só o id do GIF; a imagem vem da GIPHY. Com "reduzir movimento" ligado, o GIF aparece parado, com o botão "Reproduzir GIF". Precisa da variável `GIPHY_API_KEY`.
- Página de detalhe do post com comentários de até 2.500 caracteres.
- Curtidas e contagem de comentários e reposts.
- Comentários encadeados (respostas a respostas, com recuo de até 3 níveis e "Ver mais" nos ramos longos), com até 4 fotos ou 1 GIF por comentário, curtidas em comentários e filtro de ordem (mais relevantes, mais recentes, mais antigos). Um comentário apagado que tem respostas fica como "[comentário apagado]". Autores recebem avisos de resposta e de curtida no comentário.
- Aba de respostas no perfil.

**Comunidades**
- Pedido de criação em `/communities/create`, num passo a passo com prévia ao vivo; a comunidade só aparece depois que um admin aprova em `/admin/communities`.
- Cada comunidade tem um tema e uma página em `/c/<slug>`.
- Botão "Membro/Dono" para entrar e sair da comunidade.
- Posts de comunidade são públicos para todas as pessoas com conta e aparecem com "em c/<slug>".
- Admins podem apagar posts de comunidade.
- Etiquetas ao lado do nome, como "Admin".

**Hashtags e busca**
- Hashtags nos posts e comentários viram links para a busca (`#tag`).
- "Assuntos do momento": as hashtags mais usadas (contando posts e comentários) nas últimas 24 horas (7 dias quando há poucas), só com conteúdo visível para todos.
- Busca em `/busca` no estilo do Twitter, com abas Principais, Recentes, Pessoas, Comunidades e Mídia, e filtros por quem você segue e pelas suas comunidades. Os comentários também aparecem como resultados, como as respostas na busca do Twitter, com atalhos para o comentário e para responder.
- Sugestões de perfis e comunidades enquanto você digita, ignorando acentos e maiúsculas.

**Páginas de equipe e administração**
- Páginas de equipe: membros autorizados podem publicar em nome da equipe.
- Painel de gerenciamento de usuários e permissões (`/gerenciamento-usuarios`), restrito ao super admin, que também marca contas de teste com a etiqueta "Dev".

**Privacidade (LGPD)**
- Política de Privacidade em `/privacidade`.
- Em Configurações: perfil privado, consentimento para receber novidades e "Baixar meus dados" (exporta tudo em JSON).
- Excluir a conta apaga também foto, capa e imagens dos posts.

**Outros**
- Notificações de curtidas, comentários, novos seguidores e pedidos para seguir, com a quantidade de não lidas no sino e a escolha de quais avisos receber em Configurações.
- Tema claro e escuro, com a preferência salva no navegador.
- Acessibilidade segundo a WCAG 2.1 nível AA: contraste, navegação por teclado e nomes para leitores de tela.
- Navegação mobile e página 404 personalizada.

## Stack

| Camada                 | Tecnologia                                 |
|------------------------|--------------------------------------------|
| Framework              | Next.js 16 (App Router)                    |
| Interface              | React 19                                   |
| Linguagem              | TypeScript                                 |
| Estilização            | Tailwind CSS 4                             |
| Ícones                 | Lucide React e Phosphor Icons              |
| Backend as a Service   | Supabase (Auth, PostgreSQL, Storage)       |
| Gerenciador de pacotes | pnpm                                       |
| Hospedagem             | Vercel                                     |

O frontend fala direto com o Supabase. As regras de acesso ficam no banco, em policies de RLS, triggers e funções definidas nas migrations de `supabase/migrations`.

## Estrutura do repositório

```text
Yourkurt/
├── frontend/          Aplicação Next.js
│   ├── app/           Rotas (App Router)
│   ├── components/    Componentes de interface
│   └── lib/           Hooks, cliente Supabase e utilitários
├── supabase/
│   ├── migrations/    Schema, policies, triggers e buckets
│   ├── seed.sql       Dados falsos para o ambiente local
│   └── config.toml    Configuração do Supabase CLI
└── backend/           Reservado para um backend próprio (vazio)
```

## Rodando localmente

As dependências e o `.env.local` ficam em `frontend/`, não na raiz:

```bash
cd frontend
pnpm install
pnpm dev        # http://localhost:3000
```

O `frontend/.env.local` precisa de:

```bash
NEXT_PUBLIC_SUPABASE_URL=<url-do-projeto-no-supabase>
NEXT_PUBLIC_SUPABASE_ANON_KEY=<chave-anon-do-supabase>
```

Opcional: `GIPHY_API_KEY=<chave-da-giphy>` habilita a busca de GIFs (`/api/gifs`). A chave fica só no servidor; sem ela a rota responde 503 e os GIFs ficam indisponíveis.

Para usar um banco local, rode `supabase start` e `supabase db reset` na raiz e coloque a URL e a chave anon mostradas por `supabase status` em `frontend/.env.development.local` (no `pnpm dev`, ele tem prioridade sobre o `.env.local`). O seed cria os usuários `dev1@yourkurt.test` (super admin, perfil público), `dev2@yourkurt.test` (perfil privado) e `dev3@yourkurt.test` (perfil público, amigo do dev1), todos com a senha `dev123`.

## Migrations

Alterações no banco entram como novos arquivos em `supabase/migrations/` e são aplicadas no banco da nuvem com `npx supabase db push --remote` (a partir da CLI 3, sem `--remote` o comando age no banco local). Use `--dry-run` antes para ver o que será aplicado. Commite a migration logo depois do push: se o banco remoto tiver uma migration que não está no repositório, o próximo `db push` de outra pessoa falha.

## Testes do banco

Os testes das regras do banco (RLS, funções e triggers) ficam em `supabase/tests/database/`, escritos com pgTAP. Com o Supabase local rodando, na raiz:

```bash
npx supabase test db
```

Cada arquivo roda numa transação desfeita no fim, então os dados locais não mudam.

## Status do projeto

| Área                                         | Status          |
|----------------------------------------------|-----------------|
| Autenticação, recuperação de senha e conta   | Concluído       |
| Perfil e perfis públicos                     | Concluído       |
| Feed, posts com imagens e comentários        | Concluído       |
| Curtidas e interações                        | Concluído       |
| Notificações                                 | Concluído       |
| Páginas de equipe e gestão de usuários       | Concluído       |
| Navegação mobile e tema claro/escuro         | Concluído       |
| Seguir usuários e perfil privado             | Concluído       |
| Amigos (seguidores mútuos)                   | Concluído       |
| Privacidade (LGPD) e acessibilidade          | Concluído       |
| Comunidades                                  | Em andamento    |
| Backend próprio                              | Não iniciado    |

## Próximos passos

- Comunidades: os três feeds, a comunidade oficial e a moderação.
- Repost e salvar gravados no banco (hoje ficam só no navegador).
- Imagens em buckets privados, com URLs assinadas.
- Definir as responsabilidades do backend próprio.

## Licença

Código aberto sob a licença MIT. Veja o arquivo [LICENSE](LICENSE).
