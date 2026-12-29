# Família Pro
> **Notificações v17 (29/12/2026):** Web Push com inscrição explícita por aparelho e fila automática do Supabase. A tela verifica se o servidor foi configurado antes de permitir ativação. Sem Telegram; alertas em tempo real e histórico continuam funcionando.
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
- **Páginas**: `/vendas` (honesta: documento por link, localização pontual, alerta em tempo real e push condicionado à ativação; preço R$ 14,90/mês + taxa exibida no checkout), `/termos`, `/privacidade` (LGPD).
- **PWA**: `manifest.webmanifest` + `sw.js` + ícones 192/512; botão "Instalar app" aparece quando o navegador oferece. SW cacheia só a casca, nunca dados da família.
- **Conta owner ilimitada (opcional, manual)**: no SQL Editor, `update public.families set plan='owner', plan_status='owner' where owner_email='SEU_EMAIL_DO_APP';`

### Passos Cakto (Gleysson, um por vez)
1. Rodar `supabase/venda-28dez.sql` no Supabase do Família Pro.
2. Cakto: criar produto assinatura "Família Pro" R$ 14,90/mês, entrega por e-mail/acesso https://familia-pro-eight.vercel.app, suporte WhatsApp, página de venda https://familia-pro-eight.vercel.app/vendas. Conferir total com taxa no checkout e mandar o link do checkout.
3. Supabase > Edge Functions: deploy `cakto-webhook` (Verify JWT OFF) + secret `CAKTO_WEBHOOK_SECRET` (valor criado por ele, nunca no chat).
4. Cakto > Webhooks: URL da função, mesmo segredo, eventos compra aprovada/renovação/cancelamento/reembolso/chargeback.
5. Compra real de teste com e-mail do dono da família: conferir ativação no app, depois cancelar e conferir somente leitura.

## Ativar Web Push v17 (29/12)

1. No projeto Supabase **familia-pro** (ref `zcrzliodqslloqfvfitw`), publique a Edge Function existente **send-push**, substituindo `index.ts` pelo arquivo em `supabase/functions/send-push/index.ts`. O arquivo é autossuficiente. Deixe **Verify JWT OFF**: a função valida o JWT nas ações de usuário e um token aleatório por mensagem na fila.
2. Em Edge Functions > Secrets, preserve as chaves VAPID existentes (`VAPID_PUBLIC_KEY`, `VAPID_PRIVATE_KEY`, `VAPID_SUBJECT`). Apenas se ausentes, gere um par em `/gerar-vapid` e salve nos Secrets. Nunca envie a chave privada em chat ou GitHub. Se o par mudar, os aparelhos precisam reativar.
3. Rode `supabase/push-automatico.sql` no SQL Editor do projeto correto. Instala extensões pg_net/pg_cron, a fila e o gatilho de novos alertas, sem apagar mensagens, listas ou usuários. Reexecutável. Não reenvia mensagens antigas. As inscrições legadas ficam inativas até opt-in v17. A fila tenta até três vezes falhas transitórias totais, durante 30 minutos.
   Depois, rode `supabase/push-permissoes-v17.sql` para conceder ao servidor somente as colunas necessárias em membros e mensagens. O v17.2 verifica essas permissões sem conceder acesso ao navegador.
4. Abra `https://zcrzliodqslloqfvfitw.supabase.co/functions/v1/send-push?action=config`; deve retornar `version: familia-pro-push-v17`, `configured: true` `queueReady: true` e `registrationReady: true`. A chave pública pode aparecer; a privada nunca.
5. No app: Família > Notificações do aparelho > Ativar notificações > Permitir > Enviar teste. Faça isso em cada aparelho. No iPhone/iPad com iOS 16.4+, instale pelo Safari na tela inicial e abra pelo ícone.
6. Teste de ponta a ponta: dois membros distintos da mesma família; feche o app de um, marque um item ou envie uma mensagem no outro. Confira a notificação no aparelho fechado. O teste isolado só confirma a aceitação pelo serviço de push; o teste com os dois aparelhos confirma a entrega real. Não há garantia se o sistema bloquear notificações, estiver offline ou o navegador tiver sido forçado a parar.
7. A opção de mostrar detalhes na notificação é desligada por padrão. Para mudar, altere a caixa e toque em Salvar preferências. O botão Desativar cancela a inscrição neste aparelho. A entrega é para membros atuais, não para quem enviou.

Na versão 17.2, use **Verificar conexão** ou **Atualizar app** na aba Família. O service worker verifica novas versões ao voltar ao app, sem apagar o login ou os dados.

Validação local: `node --test tests/*.test.mjs` e verificação de sintaxe. O ambiente Supabase real deve ser conferido após implantação.

## Integração Telegram antiga (28/12) — desativada, não necessária para Web Push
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

