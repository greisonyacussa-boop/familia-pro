# Família Pro
Calendário da família + lista de compras em tempo real. Trial 15 dias, R$ 14,90/mês (checkout Cakto a criar).

## Lista de compras
- Cada item tem status **🛒 Falta / ✅ Comprado / ❌ Não achei**, com resumo de contadores no topo.
- Mostra **quem marcou** e a hora (nome salvo no cadastro/perfil, gravado em `marked_by_name`).
- Marcar "Não achei" ou "Comprado" dispara **alerta em tempo real** para a família; há também mensagens livres e alertas rápidos ("Cheguei no mercado", "Acabou aqui", "Terminei"), com banner na tela e notificação do navegador se ativada.
- Várias pessoas no mercado ao mesmo tempo veem tudo atualizar na hora (Supabase Realtime em `shopping_items` e `family_messages`).

## Passos manuais (Gleysson)
1. GitHub: criar repo público `familia-pro` (integração Muse não pode criar repo: 403) e liberar no Muse GitHub App, ou subir estes arquivos.
2. Supabase (gleisonqueirozvlogs@gmail.com, espaço livre): New project `familia-pro` > SQL Editor > colar `supabase/schema.sql` > Run. Authentication > Email ligado.
3. Supabase > Settings > API: copiar Project URL e anon public key (não service_role).
4. Vercel (conta dele): Add New Project > importar repo `familia-pro` > Deploy. Depois colar URL/anon no topo do `index.html` (são públicas) ou me mandar só a URL do projeto que eu configuro.
5. Testar: criar conta, criar família, copiar código, entrar com outra conta, adicionar item e ver tempo real.

O `schema.sql` é reexecutável: rodar de novo aplica status/quem marcou/mensagens sem apagar dados.

Validação: sintaxe JS conferida (`node --check` ok); não rodou visual/Supabase real (sem repo/projeto ainda).
