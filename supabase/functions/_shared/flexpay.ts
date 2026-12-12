// Connexion à FlexPay (Mobile Money RDC : M-Pesa, Airtel Money, Orange Money, Afrimoney).
// Les adresses et champs suivent la bibliothèque libre @ngandu-dev/flexpay (licence MIT) :
// confirme-les avec la documentation marchande fournie par FlexPay à l'ouverture de ton compte.
import { env } from "./common.ts";

const PROD = {
  payment: "https://corporateapi.flexpay.cd/api/rest/v1",
  check: "https://apicheck.flexpaie.com/api/rest/v1",
};

function urls() {
  const sandbox = Deno.env.get("FLEXPAY_SANDBOX_URL");
  return sandbox ? { payment: sandbox, check: sandbox } : PROD;
}

async function call(method: "GET" | "POST", url: string, body?: Record<string, unknown>) {
  const ctrl = new AbortController();
  const t = setTimeout(() => ctrl.abort(), 30_000);
  try {
    const res = await fetch(url, {
      method,
      redirect: "manual",
      signal: ctrl.signal,
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        Authorization: `Bearer ${env("FLEXPAY_TOKEN")}`,
      },
      body: method === "POST" ? JSON.stringify({ merchant: env("FLEXPAY_MERCHANT"), ...body }) : undefined,
    });
    const data = await res.json().catch(() => null);
    if (!res.ok || !data) throw new Error(`FlexPay HTTP ${res.status}`);
    return data as Record<string, any>;
  } finally {
    clearTimeout(t);
  }
}

/** Demande de paiement : le client reçoit une demande de confirmation sur son téléphone. */
export async function pay(p: { phone: string; amount: number; currency: "USD" | "CDF"; reference: string; callbackUrl: string }) {
  const d = await call("POST", `${urls().payment}/paymentService`, {
    type: "1",
    phone: p.phone,
    amount: p.amount,
    currency: p.currency,
    reference: p.reference,
    callback_url: p.callbackUrl,
  });
  return { accepted: String(d.code) === "0", orderNumber: (d.orderNumber ?? null) as string | null, message: String(d.message ?? "") };
}

/** État d'une transaction : 0 = réussie, 1 = échouée, autre = en attente. */
export async function check(orderNumber: string) {
  const d = await call("GET", `${urls().check}/check/${encodeURIComponent(orderNumber)}`);
  const tx = d.transaction ?? null;
  if (String(d.code) !== "0" || !tx) return { state: "pending" as const, amount: null, currency: null, message: String(d.message ?? "") };
  const st = String(tx.status);
  return {
    state: st === "0" ? ("paid" as const) : st === "1" ? ("failed" as const) : ("pending" as const),
    amount: tx.amount === undefined || tx.amount === null ? null : Number(tx.amount),
    currency: (tx.currency ?? null) as string | null,
    message: String(d.message ?? ""),
  };
}
