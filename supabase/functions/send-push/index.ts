// Família Pro — push com app fechado (Web Push/VAPID), igual ao padrão da MárcIA.
// Deploy: Supabase > Edge Functions > send-push, Verify JWT LIGADO (padrão).
// Secrets (Supabase > Edge Functions > Secrets, nunca no chat/repo):
//   VAPID_PUBLIC_KEY   -> chave pública (o app busca por aqui, não vai no código)
//   VAPID_PRIVATE_KEY  -> chave privada, só aqui
//   VAPID_SUBJECT      -> mailto:seu-email ou https://familia-pro-eight.vercel.app
// Gerar o par: página /gerar-vapid do próprio app (roda no navegador, nada é enviado).
//
// Modos (POST, usuário logado):
//   {action:"config"}     -> {configured, publicKey} para o app se inscrever
//   {action:"test"}       -> push de teste para os aparelhos do próprio usuário
//   {message_id:"..."}    -> push da mensagem/alerta para os OUTROS membros da família

import { createClient } from "jsr:@supabase/supabase-js@2";
// @ts-ignore: pacote npm sem tipos no Deno
import webpush from "npm:web-push@3.6.7";

const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "content-type": "application/json" },
  });

const VAPID_PUBLIC = Deno.env.get("VAPID_PUBLIC_KEY") || "";
const VAPID_PRIVATE = Deno.env.get("VAPID_PRIVATE_KEY") || "";
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") || "https://familia-pro-eight.vercel.app";
const configured = Boolean(VAPID_PUBLIC && VAPID_PRIVATE);
if (configured) webpush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC, VAPID_PRIVATE);

type Sub = { id: string; endpoint: string; p256dh: string; auth: string };

async function enviarPara(
  sb: ReturnType<typeof createClient>,
  subs: Sub[],
  payload: Record<string, unknown>,
) {
  let sent = 0, removed = 0, failed = 0;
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
      if (code === 404 || code === 410) {
        // Aparelho desinscrito/expirado: limpa para não tentar de novo.
        await sb.from("push_subscriptions").delete().eq("id", s.id);
        removed++;
      } else {
        failed++;
      }
    }
  }));
  return { sent, removed, failed, total: subs.length };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, error: "method" }, 405);

  const authHeader = req.headers.get("authorization") || "";
  const sbUser = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { authorization: authHeader } },
  });
  const { data: { user } } = await sbUser.auth.getUser();
  if (!user) return json({ ok: false, error: "unauthorized" }, 401);

  let body: Record<string, unknown> = {};
  try { body = await req.json(); } catch { /* corpo vazio */ }

  if (body.action === "config") {
    return json({ ok: true, configured, publicKey: configured ? VAPID_PUBLIC : "" });
  }
  if (!configured) return json({ ok: false, error: "vapid_not_configured" }, 503);

  const sb = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  if (body.action === "test") {
    const { data: subs } = await sb.from("push_subscriptions")
      .select("id,endpoint,p256dh,auth").eq("user_id", user.id);
    if (!subs?.length) return json({ ok: false, error: "no_subscription" }, 404);
    const r = await enviarPara(sb, subs as Sub[], {
      title: "Família Pro 🔔",
      body: "Alerta de teste: chegou com o app fechado ✅",
      url: "/",
      tag: "familia-teste",
    });
    return json({ ok: r.sent > 0, ...r });
  }

  const messageId = String(body.message_id || "");
  if (!messageId) return json({ ok: false, error: "message_id_required" }, 400);

  const { data: msg } = await sb.from("family_messages")
    .select("id,family_id,user_id,author_name,kind,body,push_sent_at")
    .eq("id", messageId).maybeSingle();
  if (!msg) return json({ ok: false, error: "message_not_found" }, 404);
  // Só quem enviou a mensagem dispara o push dela (anti-spam).
  if (msg.user_id !== user.id) return json({ ok: false, error: "not_author" }, 403);
  if (msg.push_sent_at) return json({ ok: true, duplicate: true });

  // Reivindica o envio de forma atômica: repetido não dispara duas vezes.
  const { data: claimed } = await sb.from("family_messages")
    .update({ push_sent_at: new Date().toISOString() })
    .eq("id", messageId).is("push_sent_at", null).select("id");
  if (!claimed?.length) return json({ ok: true, duplicate: true });

  const { data: members } = await sb.from("family_members")
    .select("user_id").eq("family_id", msg.family_id).neq("user_id", user.id);
  const ids = (members || []).map((m: { user_id: string }) => m.user_id);
  if (!ids.length) return json({ ok: true, sent: 0, total: 0, note: "sem_outros_membros" });

  const { data: subs } = await sb.from("push_subscriptions")
    .select("id,endpoint,p256dh,auth").in("user_id", ids);
  const titulo = msg.kind === "nao_achei" ? "❌ Não achei — Família Pro"
    : msg.kind === "comprado" ? "✅ Comprado — Família Pro"
    : "🔔 Família Pro";
  const r = await enviarPara(sb, (subs || []) as Sub[], {
    title: titulo,
    body: `${msg.author_name || "Família"}: ${msg.body}`.slice(0, 180),
    url: "/",
    tag: `familia-msg-${msg.id}`,
  });
  return json({ ok: true, ...r });
});
