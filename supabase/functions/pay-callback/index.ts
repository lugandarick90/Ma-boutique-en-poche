// FlexPay prévient ici quand un paiement est terminé.
// On ne croit pas le message sur parole : on revérifie la transaction auprès de FlexPay avant de valider.
import { admin, cors, env, json, reconcile } from "../_shared/common.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const k = new URL(req.url).searchParams.get("k") ?? "";
    if (k !== env("CALLBACK_SECRET")) return json({ ok: false }, 401);
    const body = await req.json().catch(() => ({}));
    const reference = String(body.reference ?? "");
    const orderNumber = String(body.orderNumber ?? "");
    if (!reference && !orderNumber) return json({ ok: false }, 400);
    const db = admin();
    let q = db.from("payments").select("*").eq("provider", "flexpay");
    q = reference ? q.eq("reference", reference) : q.eq("order_number", orderNumber);
    const { data: p } = await q.maybeSingle();
    if (!p) return json({ ok: false }, 404);
    if (!p.order_number && orderNumber) {
      await db.from("payments").update({ order_number: orderNumber }).eq("id", p.id);
      p.order_number = orderNumber;
    }
    const status = await reconcile(db, p);
    return json({ ok: true, status });
  } catch (e) {
    console.error(e);
    return json({ ok: false }, 500);
  }
});
