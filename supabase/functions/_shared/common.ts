// Outils communs aux fonctions de paiement.
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2.119.2";

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

export const env = (k: string, fallback?: string) => {
  const v = Deno.env.get(k) ?? fallback;
  if (v === undefined || v === "") throw new Error(`Variable manquante : ${k}`);
  return v;
};

/** Client avec tous les droits (clé service_role) : utilisé seulement côté serveur. */
export const admin = (): SupabaseClient =>
  createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });

/** Utilisateur connecté qui appelle la fonction (via son jeton). */
export async function caller(req: Request) {
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const { data, error } = await admin().auth.getUser(token);
  return error ? null : data.user;
}

/** Numéro au format 243XXXXXXXXX exigé par FlexPay. */
export function normPhone(raw: string): string | null {
  let d = String(raw ?? "").replace(/\D/g, "");
  if (d.startsWith("00")) d = d.slice(2);
  if (d.startsWith("0")) d = "243" + d.slice(1);
  if (d.length === 9) d = "243" + d;
  return /^243\d{9}$/.test(d) ? d : null;
}

/** Vérifie un paiement en attente auprès de FlexPay et, s'il est réussi, prolonge l'abonnement. */
export async function reconcile(db: SupabaseClient, payment: Record<string, any>) {
  const { check } = await import("./flexpay.ts");
  if (payment.status !== "pending" || !payment.order_number) return payment.status as string;
  const r = await check(payment.order_number);
  if (r.state === "paid") {
    // Le montant et la devise doivent correspondre à ce qui a été demandé.
    const okAmount = r.amount === null || r.amount + 0.001 >= Number(payment.amount);
    const okCur = !r.currency || r.currency === payment.currency;
    if (!okAmount || !okCur) {
      await db.from("payments").update({ status: "failed", message: "Montant ou devise différent" }).eq("id", payment.id);
      return "failed";
    }
    const { error } = await db.rpc("settle_payment", { p_payment: payment.id });
    if (error) throw error;
    return "paid";
  }
  if (r.state === "failed") {
    await db.from("payments").update({ status: "failed", message: r.message || "Paiement refusé ou annulé" })
      .eq("id", payment.id).eq("status", "pending");
    return "failed";
  }
  // Abandon automatique après 30 minutes sans réponse.
  if (Date.now() - Date.parse(payment.created_at) > 30 * 60_000) {
    await db.from("payments").update({ status: "failed", message: "Délai dépassé" }).eq("id", payment.id).eq("status", "pending");
    return "failed";
  }
  return "pending";
}
