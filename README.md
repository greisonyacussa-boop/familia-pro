# Família Pro
Calendário da família + lista de compras em tempo real + documentos, localização voluntária, gastos, tarefas e refeições (aba Mais). Trial 15 dias, R$ 14,90/mês (checkout Cakto a criar).

## Cadastro, convite e senha
- Cadastro tem campo opcional **Código convite da família**: ao criar a conta, o código fica guardado (navegador + metadados do usuário) e, ao confirmar o e-mail/entrar, a pessoa cai direto na família via RPC `join_family`, sem precisar colar o código de novo. Também aceita link com `?convite=CODIGO`.
- Senha do login/cadastro e da nova senha têm **olho 👁️ mostrar/ocultar**.
- **Esqueci minha senha** envia e-mail de recuperação do Supabase com redirect para `https://familia-pro-eight.vercel.app/`; ao abrir o link, aparece o card "Criar nova senha" e, ao salvar, entra direto no app. (A URL precisa estar em Authentication > URL Configuration > Redirect URLs — já configurada.)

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

## Aba Mais (28/12)
- **Documentos**: pastas Família/Privado/Casa/Esportes/Férias/Finanças/Trabalho, guarda título+link+observação.
- **Localização**: compartilhamento voluntário (botão compartilhar/parar), lista de quem compartilhou com link para o mapa; sem rastreio contínuo.
- **Gastos**: saldo do mês, receitas/despesas, orçamento mensal com barra de uso, lançamentos por categoria.
- **Tarefas**: por categoria, responsável e prazo, pendentes/feitas. Lista de compras também ganhou categorias agrupadas.
- **Refeições**: semana (seg–dom), café/almoço/lanche/jantar, ingredientes enviados para a lista de compras.
- Antes do SQL novo o app continua abrindo; os módulos novos pedem rodar `supabase/melhoria-28dez.sql` no SQL Editor.
