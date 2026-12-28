// Família Pro — push com app fechado (Web Push/VAPID), igual ao padrão da MárcIA.
// Deploy: Supabase > Edge Functions > send-push, Verify JWT DESLIGADO
// (a função autentica sozinha: `config` é público — só entrega a chave
// pública VAPID; `test` e `{message_id}` exigem usuário logado).
// Secrets (Supabase > Edge Functions > Secrets, nunca no chat/repo):
//   VAPID_PUBLIC_KEY   -> chave pública (o app busca por aqui, não vai no código)
//   VAPID_PRIVATE_KEY  -> chave privada, só aqui
//   VAPID_SUBJECT      -> mailto:seu-email ou https://familia-pro-eight.vercel.app
// Gerar o par: página /gerar-vapid do próprio app (roda no navegador, nada é enviado).
//
// Modos (POST):
//   {action:"config"}     -> {configured + aliases, publicKey + aliases, version} (sem login)
//   GET ?action=config    -> idem (teste rápido no navegador p/ conferir deploy)
//   {action:"send", test:true, user_id} (sem family_id) -> teste p/ o próprio usuário
//   {action:"send", message_id, family_id, user_id} -> push p/ os OUTROS membros
//   Aliases aceitos: {action:"test"} e {action:"message", message_id} (app antigo).
//
// v16 (28/12): ativar dizia ok e o teste voltava "nenhum aparelho
//   inscrito" — register não salvava o endpoint (ou salvava sem
//   household_id e o teste filtrava por ele). Register/teste agora
//   RELÊEM a linha pelo endpoint+user_id e só respondem ok se ela
//   existir; o app também grava direto com family_id/household_id e
//   confere antes de dizer "ativados".
// v15 (28/12): servidor no ar consultava push_subscriptions.household_id
//   (coluna inexistente = HTTP 500 no teste). Repo nunca usa household_id;
//   register/teste gravam household_id/family_id quando a coluna existe e
//   caem p/ o upsert sem ela se o SQL v15 ainda não rodou. SQL v15 cria as
//   colunas + a RPC regenerate_invite que faltava no banco.
// v14 (28/12): config devolve TODOS os aliases de configured/publicKey
//   (configured/vapidConfigured/vapidPublicConfigured/configurado e
//   publicKey/vapidPublicKey/public_key/applicationServerKey) e o app
//   aceita todos — servidor no ar mandava só vapidConfigured e o app
//   recusava com "HTTP 200 sem configuração".
// v13 (28/12): app manda todos os aliases (householdId/familyId/group_id,
//   targetUserIds/user_ids, testSelf/test, messageId/message_id) em toda
//   chamada — servidor divergente exigia householdId/targetUserIds/testSelf
//   até no ativar. Mensagem: targetUserIds = outros membros; teste: testSelf.
// v12 (28/12): app manda user_id/user_ids em config/register/send (servidor
//   divergente exigia alvo: 400 "Informe user_id, user_ids, group_id ou
//   broadcast" até no config). Register valida user_id contra o autenticado.
// v11 (28/12): teste vai SÓ p/ o endpoint do aparelho atual (antes ia p/
//   todas as inscrições do usuário: "enviado" podia ser outro aparelho,
//   ex. Chrome ok e Brave sem receber). Resposta traz subscriptions=1.
// v10 (28/12): push entre membros diagnosticável e sem falha silenciosa.
//   - NÃO marca push_sent_at antes de enviar: só marca se >=1 aparelho
//     aceitou; sem inscrição/falha total fica pendente p/ nova tentativa.
//   - Inscrição com VAPID antigo (401/403) ou expirada (404/410) é removida
//     e contada; resposta traz recipients/subscriptions/sent/failed/removed.
//   - Erros de banco aparecem (antes eram ignorados e viravam sent:0).
//   - config traz fingerprint da chave pública p/ provar estabilidade.
//     A chave vem SÓ dos secrets; nunca gerar par novo na função (trocar a
//     chave invalida todas as inscrições já feitas nos aparelhos).
// v9 (28/12): config aceita GET e POST; resposta traz version E versao.
// v8 (28/12): autenticação robusta — valida o token via Auth API com o
// cliente service_role (auth.getUser(token)), sem depender da anon key nem
// de verificação manual de JWT (projeto usa chaves novas publishable/secret
// e assinatura assimétrica: validar HS256 na mão = invalid_auth). Teste pode
// trazer a subscription no corpo e já grava antes de enviar (self-heal).
// v6 (28/12): teste NUNCA valida família/membros — vai só p/ o próprio
// usuário autenticado (dono sozinho na família testa normal). family_id
// do teste é ignorado. Mensagem usa family_id da própria mensagem.
// v5 (28/12): app+servidor alinhados em send; servidor aceita test/send/message.
// v4 (28/12): app chama direto com action na URL+corpo (invoke antigo perdia action).
// v3 (28/12): config antes da autenticação, secrets com trim/validação sem
// derrubar a função, chaves novas do Supabase (publishable/secret) aceitas,
// marcador `version` em toda resposta para provar qual código está no ar.

import { createClient } from "jsr:@supabase/supabase-js@2";
// @ts-ignore: pacote npm sem tipos no Deno
import webpush from "npm:web-push@3.6.7";

const VERSION = "familia-pro-push-v16";

const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers":
    "authorization, x-client-info, apikey, content-type, x-supabase-api-version",
  "access-control-allow-methods": "GET, POST, OPTIONS",
};
const json = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify({ version: VERSION, versao: VERSION, ...body }), {
    status,
    headers: { ...cors, "content-type": "application/json" },
  });

// Secret colado à mão pode vir com espaço/quebra/aspas: limpa antes de usar.
const env = (name: string) =>
  (Deno.env.get(name) || "").trim().replace(/^["']|["']$/g, "").trim();

// Chaves do projeto: aceita legado (anon/service_role) e novo (publishable/secret).
function chaveProjeto(...nomes: string[]): string {
  for (const n of nomes) {
    const v = env(n);
    if (!v) continue;
    if (v.startsWith("{")) {
      try {
        const obj = JSON.parse(v);
        const primeira = obj.default || Object.values(obj)[0];
        if (typeof primeira === "string" && primeira) return primeira;
      } catch { /* ignora e tenta o próximo nome */ }
      continue;
    }
    return v;
  }
  return "";
}

const VAPID_PUBLIC = env("VAPID_PUBLIC_KEY");
const VAPID_PRIVATE = env("VAPID_PRIVATE_KEY");
const VAPID_SUBJECT = env("VAPID_SUBJECT") || "https://familia-pro-eight.vercel.app";

// Pública VAPID válida: base64url de 65 bytes (87 chars, começa com "B").
// Privada válida: base64url de 32 bytes (43 chars). Só formato, sem expor valor.
const formatoOk = /^[A-Za-z0-9_-]+$/.test(VAPID_PUBLIC) &&
  VAPID_PUBLIC.length >= 80 && VAPID_PUBLIC.length <= 90 &&
  /^[A-Za-z0-9_-]+$/.test(VAPID_PRIVATE) &&
  VAPID_PRIVATE.length >= 40 && VAPID_PRIVATE.length <= 48;

let configured = false;
let configErro = "";
if (!VAPID_PUBLIC || !VAPID_PRIVATE) {
  configErro = "vapid_missing";
} else if (!formatoOk) {
  configErro = "vapid_invalid_format";
} else {
  try {
    webpush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC, VAPID_PRIVATE);
    configured = true;
  } catch {
    configErro = "vapid_invalid";
  }
}

// Fingerprint curto (hash) da chave pública: permite conferir se a chave
// mudou entre deploys sem expor a chave privada. Se mudar, aparelhos já
// inscritos precisam abrir o app e reativar (inscrição antiga não recebe).
async function fingerprintPublica(): Promise<string> {
  if (!VAPID_PUBLIC) return "";
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(VAPID_PUBLIC));
  return [...new Uint8Array(buf)].slice(0, 6).map((b) => b.toString(16).padStart(2, "0")).join("");
}

type Sub = { id: string; endpoint: string; p256dh: string; auth: string };

async function enviarPara(
  sb: ReturnType<typeof createClient>,
  subs: Sub[],
  payload: Record<string, unknown>,
) {
  let sent = 0, removed = 0, failed = 0;
  const falhas: string[] = [];
  await Promise.all(subs.map(async (s) => {
    try {
      await webpush.sendNotification(
        { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
        JSON.stringify(payload),
        { TTL: 60 * 60 * 12, urgency: "high" },
      );
      sent++;
    } catch (e) {
      const code = (e as { statusCode?: number })?.statusCode;
      // 404/410 = desinscrito/expirado. 401/403 = inscrição feita com outra
      // chave VAPID (chave trocou depois do cadastro): também é morta, limpa
      // p/ o aparelho se recadastrar ao abrir o app (subscribePush confere a
      // chave e refaz a inscrição sozinho).
      if (code === 404 || code === 410 || code === 401 || code === 403) {
        await sb.from("push_subscriptions").delete().eq("id", s.id);
        removed++;
        falhas.push(String(code));
      } else {
        failed++;
        falhas.push(String(code || (e as Error)?.message || "erro").slice(0, 60));
      }
    }
  }));
  return { sent, removed, failed, total: subs.length, falhas };
}

// v15: grava inscrição com household_id/family_id se as colunas existirem;
// se o SQL v15 ainda não rodou, repete sem elas (nunca 500 por coluna).
async function gravarInscricao(sb: ReturnType<typeof createClient>, row: Record<string, unknown>, fid: string) {
  const comFamilia = fid ? { ...row, household_id: fid, family_id: fid } : row;
  let r = await sb.from("push_subscriptions").upsert(comFamilia, { onConflict: "endpoint" }).select("id,user_id,endpoint");
  if (r.error && /household_id|family_id|column/i.test(r.error.message || "")) {
    r = await sb.from("push_subscriptions").upsert(row, { onConflict: "endpoint" }).select("id,user_id,endpoint");
  }
  if (r.error) return { data: r.data, error: r.error, verified: false };
  // v16: relê pelo endpoint+user_id — upsert sem erro mas sem linha
  // (RLS/conflito escondido) NÃO é sucesso.
  const { data: relida, error: relidaErr } = await sb.from("push_subscriptions")
    .select("id,user_id,endpoint")
    .eq("endpoint", String(row.endpoint)).eq("user_id", String(row.user_id));
  if (relidaErr) return { data: r.data, error: relidaErr, verified: false };
  return { data: relida, error: null, verified: !!relida?.length };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  const url = new URL(req.url);
  let body: Record<string, unknown> = {};
  if (req.method === "POST") {
    try { body = await req.json(); } catch { /* corpo vazio */ }
  } else if (req.method !== "GET") {
    return json({ ok: false, error: "method" }, 405);
  }
  const action = String(body.action || url.searchParams.get("action") || "");

  // Config é público (chave pública VAPID não é segredo) e NÃO exige login:
  // se falhar aqui, o problema é deploy/secret, não sessão do usuário.
  if (action === "config") {
    const chave = configured ? VAPID_PUBLIC : "";
    return json({
      ok: true,
      configured,
      vapidConfigured: configured,
      vapidPublicConfigured: configured,
      vapidPrivateConfigured: configured,
      vapid_configured: configured,
      isConfigured: configured,
      configurado: configured,
      publicKey: chave,
      vapidPublicKey: chave,
      vapid_public_key: chave,
      public_key: chave,
      vapidKey: chave,
      applicationServerKey: chave,
      publicKeyFingerprint: await fingerprintPublica(),
      keySource: "env",
      ...(configured ? {} : { error: configErro || "vapid_not_configured" }),
    });
  }
  if (req.method === "GET") return json({ ok: false, error: "action_required" }, 400);
  if (!configured) {
    return json({ ok: false, error: configErro || "vapid_not_configured" }, 503);
  }

  // Daqui em diante exige usuário logado (autenticação feita na função).
  // v8: token validado pela Auth API via cliente service_role, passando o
  // token explicitamente. NÃO validar JWT na mão (assinatura assimétrica
  // das chaves novas quebra HS256 = invalid_auth) e NÃO depender da anon
  // key do ambiente (projeto novo pode só ter publishable/secret).
  const authHeader = req.headers.get("authorization") || "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  const serviceKey = chaveProjeto(
    "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY", "SUPABASE_SECRET_KEYS",
  );
  const sb = createClient(env("SUPABASE_URL"), serviceKey);
  let user: { id: string } | null = null;
  let authDetalhe = token ? "" : "sem_token";
  if (token) {
    const r1 = await sb.auth.getUser(token);
    user = r1.data?.user ?? null;
    if (!user) authDetalhe = r1.error?.message || "token_rejeitado";
  }
  if (!user && token) {
    // Fallback: cliente com a chave pública + header de autorização.
    const anonKey = chaveProjeto(
      "SUPABASE_ANON_KEY", "SUPABASE_PUBLISHABLE_KEY", "SUPABASE_PUBLISHABLE_KEYS",
    );
    if (anonKey) {
      const sbUser = createClient(env("SUPABASE_URL"), anonKey, {
        global: { headers: { authorization: `Bearer ${token}` } },
      });
      const r2 = await sbUser.auth.getUser();
      user = r2.data?.user ?? null;
      if (!user && r2.error?.message) authDetalhe = r2.error.message;
    }
  }
  if (!user) {
    return json({ ok: false, error: "unauthorized", detalhe: authDetalhe }, 401);
  }

  // v7: registro da inscrição pelo servidor (service_role). O upsert direto
  // do app falhava em silêncio quando o endpoint já existia p/ outro usuário
  // (RLS esconde a linha em conflito): "ativados" mas nada salvo p/ ele.
  if (action === "register") {
    if ((body.user_id || body.userId) && String(body.user_id || body.userId) !== user.id) {
      return json({ ok: false, error: "user_id_mismatch" }, 403);
    }
    const sub = (body.subscription || {}) as Record<string, any>;
    const endpoint = String(sub.endpoint || body.endpoint || "");
    const p256dh = String(sub.keys?.p256dh || body.p256dh || "");
    const auth = String(sub.keys?.auth || body.auth || "");
    if (!endpoint || !p256dh || !auth) return json({ ok:false, error:"subscription_incompleta" }, 400);
    const fidReg = String(body.householdId || body.household_id || body.family_id || body.familyId || "");
    const { data, error, verified } = await gravarInscricao(sb, {
      user_id: user.id, endpoint, p256dh, auth,
      user_agent: String(body.user_agent || "").slice(0,300),
      updated_at: new Date().toISOString(),
    }, fidReg);
    if (error) return json({ ok:false, registered:false, error:"register_falhou: " + error.message }, 500);
    if (!verified) return json({ ok:false, registered:false, endpoint_saved:false,
      error:"register_nao_salvou_endpoint" }, 500);
    const { count } = await sb.from("push_subscriptions")
      .select("id", { count:"exact", head:true }).eq("user_id", user.id);
    return json({ ok:true, registered:true, endpoint_saved:true, subscriptions: count ?? data?.length ?? 0 });
  }

  const messageIdEarly = String(body.message_id || body.messageId || url.searchParams.get("message_id") || url.searchParams.get("messageId") || "");
  const ehTeste = action === "test" || body.test === true || body.testSelf === true || body.test_self === true || (action === "send" && !messageIdEarly);
  const ehMensagem = action === "message" || (action === "send" && !!messageIdEarly) || (!action && !!messageIdEarly);
  if (!ehTeste && !ehMensagem) {
    return json({ ok: false, error: "Ação inválida. Use action=config, action=register, action=send, action=test ou action=message." }, 400);
  }
  if (ehTeste) {
    // Teste é só para si mesmo e NÃO exige família nem outros membros:
    // dono sozinho na família tem que conseguir testar. family_id aqui
    // é ignorado de propósito (não validar pertencimento no teste).
    // user_id divergente não vira spam p/ outro.
    if ((body.user_id || body.userId) && String(body.user_id || body.userId) !== user.id) {
      return json({ ok: false, error: "user_id_mismatch" }, 403);
    }
    // v8 self-heal: se o app mandou a subscription junto, grava antes de
    // enviar — teste não depende de o register anterior ter salvado.
    const subBody = (body.subscription || {}) as Record<string, any>;
    if (subBody.endpoint && subBody.keys?.p256dh && subBody.keys?.auth) {
      const fidTeste = String(body.householdId || body.household_id || body.family_id || body.familyId || "");
      const grav = await gravarInscricao(sb, {
        user_id: user.id, endpoint: String(subBody.endpoint),
        p256dh: String(subBody.keys.p256dh), auth: String(subBody.keys.auth),
        user_agent: String(body.user_agent || "").slice(0, 300),
        updated_at: new Date().toISOString(),
      }, fidTeste);
      // v16: erro ao gravar no self-heal não pode virar "nenhum aparelho".
      if (grav.error) return json({ ok:false, error:"teste_register_falhou: " + grav.error.message }, 500);
      if (!grav.verified) return json({ ok:false, endpoint_saved:false,
        error:"teste_register_nao_salvou_endpoint" }, 500);
    }
    // v11: se o app mandou o endpoint atual, testa SÓ ele.
    const endpointAtual = String(subBody.endpoint || body.endpoint || "");
    let q = sb.from("push_subscriptions")
      .select("id,endpoint,p256dh,auth").eq("user_id", user.id);
    if (endpointAtual) q = q.eq("endpoint", endpointAtual);
    const { data: subs, error: subsErr } = await q;
    if (subsErr) return json({ ok: false, error: "subs_query_falhou: " + subsErr.message }, 500);
    if (!subs?.length) {
      const { count: totalUser } = await sb.from("push_subscriptions")
        .select("id", { count: "exact", head: true }).eq("user_id", user.id);
      return json({ ok: false, error: "no_subscription", subscriptions: 0,
        subscriptions_total_user: totalUser ?? 0,
        endpoint_recebido: !!endpointAtual }, 404);
    }
    const r = await enviarPara(sb, subs as Sub[], {
      title: "Família Pro 🔔",
      body: "Alerta de teste: chegou com o app fechado ✅",
      url: "/",
      tag: "familia-teste",
    });
    return json({ ok: r.sent > 0, ...r, subscriptions: subs.length, alvo: endpointAtual ? "aparelho_atual" : "todos" });
  }

  const messageId = messageIdEarly;
  if (!messageId) return json({ ok: false, error: "message_id_required" }, 400);

  const { data: msg, error: msgErr } = await sb.from("family_messages")
    .select("id,family_id,user_id,author_name,kind,body,push_sent_at")
    .eq("id", messageId).maybeSingle();
  if (msgErr) return json({ ok: false, error: "message_query_falhou: " + msgErr.message }, 500);
  if (!msg) return json({ ok: false, error: "message_not_found" }, 404);
  // Só quem enviou a mensagem dispara o push dela (anti-spam).
  if (msg.user_id !== user.id) return json({ ok: false, error: "not_author" }, 403);
  if (msg.push_sent_at) return json({ ok: true, duplicate: true, sent: 0 });

  // Reivindica atomicamente (chamada repetida não duplica), mas DESFAZ a
  // marca se ninguém receber — assim dá p/ tentar de novo depois que o
  // outro membro ativar/recadastrar o aparelho.
  const { data: claimed, error: claimErr } = await sb.from("family_messages")
    .update({ push_sent_at: new Date().toISOString() })
    .eq("id", messageId).is("push_sent_at", null).select("id");
  if (claimErr) return json({ ok: false, error: "claim_falhou: " + claimErr.message }, 500);
  if (!claimed?.length) return json({ ok: true, duplicate: true, sent: 0 });
  const desfazerMarca = () => sb.from("family_messages")
    .update({ push_sent_at: null }).eq("id", messageId);

  const { data: members, error: memErr } = await sb.from("family_members")
    .select("user_id").eq("family_id", msg.family_id).neq("user_id", user.id);
  if (memErr) { await desfazerMarca(); return json({ ok: false, error: "members_query_falhou: " + memErr.message }, 500); }
  const ids = [...new Set((members || []).map((m: { user_id: string }) => m.user_id))];
  if (!ids.length) {
    await desfazerMarca();
    return json({ ok: false, sent: 0, recipients: 0, subscriptions: 0,
      note: "sem_outros_membros" });
  }

  const { data: subs, error: subsErr } = await sb.from("push_subscriptions")
    .select("id,endpoint,p256dh,auth,user_id").in("user_id", ids);
  if (subsErr) { await desfazerMarca(); return json({ ok: false, error: "subs_query_falhou: " + subsErr.message }, 500); }
  if (!subs?.length) {
    await desfazerMarca();
    return json({ ok: false, sent: 0, recipients: ids.length, subscriptions: 0,
      note: "outros_membros_sem_aparelho_cadastrado" });
  }
  const titulo = msg.kind === "nao_achei" ? "❌ Não achei — Família Pro"
    : msg.kind === "comprado" ? "✅ Comprado — Família Pro"
    : msg.kind === "falta" ? "🛒 Falta comprar — Família Pro"
    : "🔔 Família Pro";
  const r = await enviarPara(sb, subs as Sub[], {
    title: titulo,
    body: `${msg.author_name || "Família"}: ${msg.body}`.slice(0, 180),
    url: "/",
    tag: `familia-msg-${msg.id}`,
  });
  // Falha total (ex.: inscrições com VAPID antigo, removidas acima) desfaz
  // a marca e deixa pendente p/ retry depois do recadastro do aparelho.
  if (r.sent === 0) await desfazerMarca();
  return json({
    ok: r.sent > 0, ...r, recipients: ids.length, subscriptions: subs.length,
    ...(r.sent === 0 ? { note: "nenhum_aparelho_recebeu_reativar_alertas" } : {}),
  });
});
