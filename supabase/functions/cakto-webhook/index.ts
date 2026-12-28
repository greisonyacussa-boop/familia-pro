// Família Pro — webhook Cakto (Supabase Edge Function, Verify JWT DESLIGADO).
// Segredos (Supabase > Edge Functions > Secrets, nunca no chat/repo):
//   CAKTO_WEBHOOK_SECRET  -> mesmo valor cadastrado no webhook da Cakto
// SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY já existem no ambiente da função.
//
// Regras:
// - Valida o segredo (header x-cakto-secret / x-webhook-secret, query ?secret=
//   ou campo secret/token do corpo). Sem segredo configurado ou divergente: 401.
// - Idempotente: mesmo evento (id) processado 1x (tabela cakto_events).
// - Casa o e-mail do comprador com a família do dono (owner_email).
//   Pagou antes de criar conta/família: fica em pending_purchases e a
//   RPC create_family já nasce ativa.
// - Aprovado/renovado: plan_status=active, plan_ends_at = +32 dias (mês + folga;
//   a renovação seguinte estende de novo). Cancelado/reembolso/chargeback:
//   plan_status=canceled/expired (app vira somente leitura, dados ficam).
// - subscription_created sozinho NÃO libera (só pagamento aprovado/renovado).

import { createClient } from "jsr:@supabase/supabase-js@2";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

function pick(obj: any, paths: string[]): string {
  for (const p of paths) {
    let cur = obj;
    for (const part of p.split(".")) cur = cur?.[part];
    if (cur !== undefined && cur !== null && String(cur).trim() !== "") return String(cur).trim();
  }
  return "";
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false, error: "method" }, 405);

  const secret = Deno.env.get("CAKTO_WEBHOOK_SECRET") || "";
  const url = new URL(req.url);
  let payload: any = {};
  try { payload = await req.json(); } catch { /* corpo vazio/inválido */ }

  const enviado =
    req.headers.get("x-cakto-secret") ||
    req.headers.get("x-webhook-secret") ||
    req.headers.get("authorization")?.replace(/^Bearer\s+/i, "") ||
    url.searchParams.get("secret") ||
    payload?.secret || payload?.token || "";
  if (!secret || enviado !== secret) return json({ ok: false, error: "unauthorized" }, 401);

  const sb = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  const data = payload?.data ?? payload;
  const tipo = pick(payload, ["event", "type", "event_type"]) ||
    pick(data, ["event", "type", "status"]);
  const email = pick(data, [
    "customer.email", "buyer.email", "client.email", "email",
    "subscription.customer.email", "order.customer.email",
  ]).toLowerCase();
  const subscriptionId = pick(data, [
    "subscription.id", "subscription_id", "id", "order.id", "transaction.id",
  ]);
  const eventId = pick(payload, ["id", "event_id"]) ||
    `${tipo}:${subscriptionId || email}:${pick(data, ["updated_at", "created_at", "paid_at"])}`;

  // Idempotência: registra primeiro; repetido sai sem reaplicar.
  const { error: dupErr } = await sb.from("cakto_events").insert({
    event_id: eventId, event_type: tipo, customer_email: email || null,
    status: "received", payload,
  });
  if (dupErr) {
    if (String(dupErr.message).includes("duplicate")) return json({ ok: true, duplicate: true });
    return json({ ok: false, error: dupErr.message }, 500);
  }
  const finish = async (status: string, familyId: string | null = null) => {
    await sb.from("cakto_events")
      .update({ status, family_id: familyId, processed_at: new Date().toISOString() })
      .eq("event_id", eventId);
    return json({ ok: true, status });
  };

  if (!email) return finish("ignored_no_email");

  const t = tipo.toLowerCase();
  const aprovado = /approved|paid|renew|active|compra_aprovada|pagamento/.test(t) &&
    !/cancel|refund|chargeback|estorn/.test(t);
  const cancelado = /cancel/.test(t);
  const reembolso = /refund|chargeback|estorn/.test(t);
  if (!aprovado && !cancelado && !reembolso) return finish("ignored_event");

  const endsAt = new Date(Date.now() + 32 * 24 * 3600 * 1000).toISOString();
  const novoStatus = aprovado ? "active" : reembolso ? "expired" : "canceled";

  // Família do dono com esse e-mail (a mais antiga, se houver mais de uma)
  const { data: fams } = await sb.from("families")
    .select("id, plan_status, plan_ends_at")
    .eq("owner_email", email)
    .order("created_at", { ascending: true })
    .limit(1);
  const fam = fams?.[0];

  if (!fam) {
    if (aprovado) {
      await sb.from("pending_purchases").upsert({
        customer_email: email, plan_status: "active", plan_ends_at: endsAt,
        cakto_subscription_id: subscriptionId || null, updated_at: new Date().toISOString(),
      });
      return finish("pending_purchase");
    }
    await sb.from("pending_purchases").delete().eq("customer_email", email);
    return finish("ignored_no_family");
  }

  const patch: Record<string, unknown> = {
    plan_status: novoStatus,
    cakto_customer_email: email,
    cakto_subscription_id: subscriptionId || null,
    updated_at: new Date().toISOString(),
  };
  if (aprovado) {
    patch.plan = "pro";
    // Renovação antecipada soma a partir do vencimento atual, sem encurtar.
    const atual = fam.plan_ends_at ? new Date(fam.plan_ends_at).getTime() : 0;
    patch.plan_ends_at = new Date(Math.max(atual, Date.now()) + 32 * 24 * 3600 * 1000).toISOString();
  }
  const { error } = await sb.from("families").update(patch).eq("id", fam.id);
  if (error) return json({ ok: false, error: error.message }, 500);
  return finish(aprovado ? "activated" : novoStatus, fam.id);
});
