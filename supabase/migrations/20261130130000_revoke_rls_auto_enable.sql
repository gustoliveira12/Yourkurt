-- public.rls_auto_enable() é a função do event trigger "ensure_rls", criada pelo
-- próprio Supabase (liga a RLS em tabelas novas) e que não está nas migrations
-- do repositório. Como toda função nova, ela nasceu executável por todos, e o
-- advisor de segurança aponta que anon e authenticated podem chamá-la por RPC.
-- O Postgres não confere o privilégio EXECUTE ao disparar um event trigger,
-- então revogar não muda nada no funcionamento; só tira a função da API.
-- O bloco checa se ela existe porque o banco local não a tem.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end
$$;
