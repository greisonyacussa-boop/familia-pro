# Família Pro
> **Decisão 28/12/2026 (Gleysson): alertas só dentro do app aberto.** Sem Telegram (nem todo mundo tem) e sem promessa de push com app fechado. Marcar comprou/não achei/falta ou mandar mensagem mostra banner+vibração na hora p/ outros membros com app aberto (realtime) e fica em Últimos alertas. Página /vendas diz isso direto. Script de vídeo: `script-video-flow.md`. Código antigo de push/Telegram no servidor fica dormente, não é vendido nem aparece na interface.
Calendário da família + lista de compras em tempo real + documentos, localização voluntária, gastos, tarefas e refeições (aba Mais). Trial 15 dias, R$ 14,90/mês (checkout Cakto a criar).

## Cadastro, convite e senha
- Cadastro tem campo opcional **Código convite da família**: ao criar a conta, o código fica guardado (navegador + metadados do usuário) e, ao confirmar o e-mail/entrar, a pessoa cai direto na família via RPC `join_family`, sem precisar colar o código de novo. Também aceita link com `?convite=CODIGO`.
- Senha do login/cadastro e da nova senha têm **olho 👁️ mostrar/ocultar**.
- **Esqueci minha senha** envia e-mail de recuperação do Supabase com redirect para `https://familia-pro-eight.vercel.app/`; ao abrir o link, aparece o card "Criar nova senha" e, ao salvar, entra direto no app. (A URL precisa estar em Authentication > URL Configuration > Redirect URLs — já configurada.)

## Lista de compras
- Cada item tem status **🛒 Falta / ✅ Comprado / ❌ Não achei**, com resumo de contadores no topo.
- Mostra **quem marcou** e a hora (nome salvo no cadastro/perfil, gravado em `marked_by_name`).
- Marcar "Não achei" ou "Comprado" dispara **alerta em tempo real** para a família; há também mensagens livres e alertas rápidos ("Cheguei no mercado", "Acabou aqui", "Terminei"), com banner+vibração na tela de quem estiver com o app aberto.
- Várias pessoas no mercado ao mesmo tempo veem tudo atualizar na hora (Supabase Realtime em `shopping_items` e `family_messages`).

## Passos manuais (Gleysson)
1. GitHub: criar repo público `familia-pro` (integração Muse não pode criar repo: 403) e liberar no Muse GitHub App, ou subir estes arquivos.
2. Supabase (gleisonqueirozvlogs@gmail.com, espaço livre): New project `familia-pro` > SQL Editor > colar `supabase/schema.sql` > Run. Authentication > Email ligado.
3. Supabase > Settings > API: copiar Project URL e anon public key (não service_role).
4. Vercel (conta dele): Add New Project > importar repo `familia-pro` > Deploy. Depois colar URL/anon no topo do `index.html` (são públicas) ou me mandar só a URL do projeto que eu configuro.
5. Testar: criar conta, criar família, copiar código, entrar com outra conta, adicionar item e ver tempo real.

O `schema.sql` é reexecutável: rodar de novo aplica status/quem marcou/mensagens sem apagar dados.

Validação: sintaxe JS conferida (`node --check` ok); não rodou visual/Supabase real (sem repo/projeto ainda).

## Aba Mais (28/12)
- **Documentos**: pastas Família/Privado/Casa/Esportes/Férias/Finanças/Trabalho, guarda título+link+observação.
- **Localização**: compartilhamento voluntário (botão compartilhar/parar), lista de quem compartilhou com link para o mapa; sem rastreio contínuo.
- **Gastos**: saldo do mês, receitas/despesas, orçamento mensal com barra de uso, lançamentos por categoria.
- **Tarefas**: por categoria, responsável e prazo, pendentes/feitas. Lista de compras também ganhou categorias agrupadas.
- **Refeições**: semana (seg–dom), café/almoço/lanche/jantar, ingredientes enviados para a lista de compras.
- Antes do SQL novo o app continua abrindo; os módulos novos pedem rodar `supabase/melhoria-28dez.sql` no SQL Editor.

## Pacote venda (28/12)
- **Trial travado no banco**: vencido = somente leitura (dados ficam) + tela Assinar. Escrita nas tabelas da família exige `is_active_family` (trial vigente, assinatura ativa ou owner).
- **Plano só via webhook**: trigger `protect_family` bloqueia cliente mudar plan/plan_status/trial/plan_ends_at/dono/e-mails Cakto; membro comum também não muda nome/orçamento/código. Membro só muda o próprio nome; dono remove membro, membro sai, dono troca código (`regenerate_invite`, 8 caracteres, limite 12 membros).
- **1 trial por conta**: criar família é pela RPC `create_family` (insert direto bloqueado); quem já pagou antes de criar cai em `pending_purchases` e a família nasce ativa.
- **SQL**: rodar `supabase/venda-28dez.sql` no SQL Editor (reexecutável). Já está anexado ao fim do `schema.sql` para instalação nova.
- **Webhook Cakto**: Edge Function `supabase/functions/cakto-webhook` (Verify JWT desligado em `supabase/config.toml`), segredo `CAKTO_WEBHOOK_SECRET` nos Secrets da função = mesmo valor no webhook da Cakto. Idempotente (`cakto_events`), casa e-mail do comprador com `owner_email`, aprovado/renovado ativa +32 dias, cancelado/reembolso/chargeback bloqueia edição. `subscription_created` sozinho não libera.
- **Checkout**: colar link Cakto em `config.js` (`checkoutUrl`) — botão Assinar do app e da página de venda usam o mesmo arquivo. Sem link, botão avisa "abrindo em breve" e manda para o trial.
- **Páginas**: `/vendas` (honesta: documento por link, localização pontual, alerta com navegador aberto; preço R$ 14,90/mês + taxa exibida no checkout), `/termos`, `/privacidade` (LGPD).
- **PWA**: `manifest.webmanifest` + `sw.js` + ícones 192/512; botão "Instalar app" aparece quando o navegador oferece. SW cacheia só a casca, nunca dados da família.
- **Conta owner ilimitada (opcional, manual)**: no SQL Editor, `update public.families set plan='owner', plan_status='owner' where owner_email='SEU_EMAIL_DO_APP';`

### Passos Cakto (Gleysson, um por vez)
1. Rodar `supabase/venda-28dez.sql` no Supabase do Família Pro.
2. Cakto: criar produto assinatura "Família Pro" R$ 14,90/mês, entrega por e-mail/acesso https://familia-pro-eight.vercel.app, suporte WhatsApp, página de venda https://familia-pro-eight.vercel.app/vendas. Conferir total com taxa no checkout e mandar o link do checkout.
3. Supabase > Edge Functions: deploy `cakto-webhook` (Verify JWT OFF) + secret `CAKTO_WEBHOOK_SECRET` (valor criado por ele, nunca no chat).
4. Cakto > Webhooks: URL da função, mesmo segredo, eventos compra aprovada/renovação/cancelamento/reembolso/chargeback.
5. Compra real de teste com e-mail do dono da família: conferir ativação no app, depois cancelar e conferir somente leitura.

## Push com app fechado (28/12)
- **Web Push/VAPID igual à MárcIA**: mensagem, alerta rápido e "comprei/não achei" disparam push para os **outros membros** mesmo com o app fechado. Quem enviou não recebe o próprio push. Cada mensagem dispara uma vez (`push_sent_at`); aparelho expirado (404/410) é removido sozinho.
- **Orientação na tela**: card "📲 Adicione à tela inicial" na aba Família (Android Chrome ⋮ > Instalar app; iPhone/iPad Safari Compartilhar > Adicionar à Tela de Início; depois ativar alertas e testar) + card equivalente na `/vendas` e FAQ. Botão de instalação (beforeinstallprompt) fica nesse card.
- **Cliente**: aba Família → **Ativar alertas neste aparelho** (pede permissão, inscreve no PushManager e salva em `push_subscriptions`, RLS só do dono) + **Testar alerta com app fechado**. Aparelho já autorizado é recadastrado sozinho ao entrar. No iPhone precisa instalar o PWA na tela inicial antes.
- **Servidor**: Edge Function `supabase/functions/send-push` (Verify JWT **desligado** — a função autentica sozinha): modos `config` (público, entrega a chave pública VAPID ao app), `test` (push para si, exige login) e `{message_id}` (só o autor dispara, para os outros membros). Toda resposta traz `version: familia-pro-push-v3`.
- **SQL**: rodar `supabase/push-28dez.sql` (também anexado ao `schema.sql`).

### Ativação push (um passo por vez, sem chave no chat)
1. Rodar `supabase/push-28dez.sql` no SQL Editor do Supabase Família Pro.
2. Supabase > Edge Functions: deploy `send-push` colando o código **exato** de `supabase/functions/send-push/index.ts` (apagar todo o código anterior antes), Verify JWT **desligado**. Conferir o deploy abrindo `https://zcrzliodqslloqfvfitw.supabase.co/functions/v1/send-push?action=config` no navegador: tem que responder JSON com `"version":"familia-pro-push-v3"` e `"configured":true`. Se responder outra coisa, o código no ar não é o do repo.
3. Abrir https://familia-pro-eight.vercel.app/gerar-vapid → **Gerar chaves** (roda no navegador, nada é enviado; gerar uma vez só).
4. Supabase > Edge Functions > **Secrets**: colar `VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY` e `VAPID_SUBJECT` da página geradora. Chave privada nunca no chat/GitHub/print.
5. No app (cada aparelho/membro): aba Família → **Ativar alertas** → **Testar alerta** → fechar o app e conferir a notificação. Depois mandar mensagem de outra conta e conferir.

## Alertas no Telegram (28/12) — canal principal
- **Como funciona**: marcou ✅ comprou / ❌ não achei / 🛒 falta ou mandou mensagem/alerta no app → o bot avisa os **outros membros na hora** pela notificação normal do Telegram, mesmo com o Família Pro fechado. Quem fez não recebe o próprio aviso. Se ninguém receber no Telegram, o app tenta o push do aparelho (reserva) e avisa na tela se nenhum canal entregou.
- **Pareamento por código**: aba Família → **Conectar Telegram** gera código de 8 caracteres (15 min, uso único, só o hash no banco) e abre `t.me/<bot>?start=CODIGO`; tocar **Iniciar** vincula o chat privado à conta. App confere sozinho a cada 3s. Bot: `/status`, `/desconectar`. Grupo não pareia.
- **SQL**: rodar `supabase/telegram-28dez.sql` (tabelas `telegram_links`/`telegram_pair_codes` sem acesso direto do cliente, RPCs `create_telegram_pair_code`/`telegram_link_status`/`disconnect_telegram`, `family_messages.telegram_sent_at`, kind `falta`).
- **Servidor**: Edge Function `supabase/functions/telegram-bot` (Verify JWT **desligado**): `config` público (`configured`/`botUsername`/`version: familia-pro-telegram-v1`), webhook do Telegram (secret obrigatório, fail closed), `notify` (só autor, idempotente, bloqueou o bot = desativa vínculo) e `test` (p/ si).

### Ativação Telegram (um passo por vez, token nunca no chat/print)
1. Rodar `supabase/telegram-28dez.sql` no SQL Editor do Supabase Família Pro.
2. Telegram > **@BotFather** > `/newbot` > nome `Família Pro Alertas` > username terminando em `bot` (ex.: `familia_pro_alertas_bot`, se livre). Guardar o token só p/ colar no Supabase.
3. Supabase > Edge Functions: deploy `telegram-bot` colando o código **exato** de `supabase/functions/telegram-bot/index.ts`, Verify JWT **desligado**.
4. Supabase > Edge Functions > **Secrets**: `TELEGRAM_BOT_TOKEN` (do BotFather), `TELEGRAM_BOT_USERNAME` (@ sem @), `TELEGRAM_WEBHOOK_SECRET` (segredo inventado, letras/números).
5. Registrar webhook: `POST https://api.telegram.org/bot<TOKEN>/setWebhook` com `{"url":"https://zcrzliodqslloqfvfitw.supabase.co/functions/v1/telegram-bot","secret_token":"<TELEGRAM_WEBHOOK_SECRET>","allowed_updates":["message"]}` — conferir `getWebhookInfo` sem erro. Conferir deploy abrindo `https://zcrzliodqslloqfvfitw.supabase.co/functions/v1/telegram-bot?action=config`: `version: familia-pro-telegram-v1`, `configured: true`.
6. No app (cada membro): aba Família → **Conectar Telegram** → **Iniciar** no bot → **Testar alerta no Telegram**. Depois outro membro marca ❌ não achei com o app fechado e conferir a notificação.
