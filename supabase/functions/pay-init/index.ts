// Démarre le paiement d'un abonnement par Mobile Money.
// Appel depuis l'application : { shop_id, plan_id, phone, currency: "USD" | "CDF" }
import { admin, caller, cors, env, json, normPhone } from "../_shared/common.ts";
import { pay } from "../_shared/flexpay.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Méthode non permise" }, 405);
  try {
    const user = await caller(req);
    if (!user) return json({ error: "Connexion requise" }, 401);
    const body = await req.json().catch(() => ({}));
    const db = admin();

    const { data: settings } = await db.from("app_settings").select("*").eq("id", 1).single();
    if (!settings?.payments_enabled) return json({ error: "Le paiement automatique n'est pas encore activé." }, 400);

    const { data: shop } = await db.from("shops").select("id, owner, name").eq("id", body.shop_id).single();
    if (!shop || shop.owner !== user.id) return json({ error: "Boutique introuvable" }, 404);

    const { data: plan } = await db.from("plans").select("*").eq("id", body.plan_id).eq("active", true).single();
    if (!plan) return json({ error: "Formule introuvable" }, 404);

    const phone = normPhone(body.phone);
    if (!phone) return json({ error: "Numéro invalide : exemple 0812345678" }, 400);
    const currency = body.currency === "CDF" ? "CDF" : "USD";
    const amountUsd = Number(plan.price_usd);
    const amount = currency === "CDF" ? Math.round(amountUsd * Number(settings.usd_to_cdf)) : amountUsd;

    // Un seul paiement en attente à la fois par boutique.
    const since = new Date(Date.now() - 3 * 60_000).toISOString();
    const { count } = await db.from("payments").select("id", { count: "exact", head: true })
      .eq("shop_id", shop.id).eq("status", "pending").gte("created_at", since);
    if ((count ?? 0) > 0) return json({ error: "Un paiement est déjà en cours : confirme-le sur ton téléphone ou attends 3 minutes." }, 429);

    const reference = "MBP-" + crypto.randomUUID().replace(/-/g, "").slice(0, 20).toUpperCase();
    const { data: payment, error } = await db.from("payments").insert({
      shop_id: shop.id, plan_id: plan.id, period_days: plan.period_days, amount, currency, amount_usd: amountUsd,
      phone, provider: "flexpay", reference, status: "pending", created_by: user.id,
    }).select().single();
    if (error) throw error;

    const callbackUrl = `${env("SUPABASE_URL")}/functions/v1/pay-callback?k=${encodeURIComponent(env("CALLBACK_SECRET"))}`;
    let r;
    try {
      r = await pay({ phone, amount, currency, reference, callbackUrl });
    } catch (e) {
      await db.from("payments").update({ status: "failed", message: "FlexPay injoignable" }).eq("id", payment.id);
      throw e;
    }
    if (!r.accepted || !r.orderNumber) {
      await db.from("payments").update({ status: "failed", message: r.message || "Demande refusée" }).eq("id", payment.id);
      return json({ error: r.message || "Paiement refusé par l'opérateur." }, 400);
    }
    await db.from("payments").update({ order_number: r.orderNumber }).eq("id", payment.id);
    return json({ payment_id: payment.id, status: "pending", amount, currency,
      message: "Confirme le paiement sur ton téléphone en entrant ton code Mobile Money." });
  } catch (e) {
    console.error(e);
    return json({ error: "Erreur du serveur de paiement. Réessaie dans un instant." }, 500);
  }
});
