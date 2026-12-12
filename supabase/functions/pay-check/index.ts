// L'application demande où en est un paiement : { payment_id }
import { admin, caller, cors, json, reconcile } from "../_shared/common.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Méthode non permise" }, 405);
  try {
    const user = await caller(req);
    if (!user) return json({ error: "Connexion requise" }, 401);
    const { payment_id } = await req.json().catch(() => ({}));
    const db = admin();
    const { data: p } = await db.from("payments").select("*, shops!inner(owner)").eq("id", payment_id).single();
    if (!p || p.shops.owner !== user.id) return json({ error: "Paiement introuvable" }, 404);
    const status = await reconcile(db, p);
    const { data: shop } = await db.from("shops").select("id, paid_until, trial_ends, plan_id, blocked").eq("id", p.shop_id).single();
    const { data: fresh } = await db.from("payments").select("message").eq("id", p.id).single();
    return json({ status, message: fresh?.message ?? "", shop });
  } catch (e) {
    console.error(e);
    return json({ error: "Vérification impossible pour le moment." }, 500);
  }
});
