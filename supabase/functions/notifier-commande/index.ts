// MenuiPro — alerte « nouvelle commande » sur le téléphone de la quincaillerie (notification web push).
//   « cle »      : clé publique VAPID, pour que le téléphone s'abonne
//   « commande » : appelée par l'appli du menuisier juste après sa commande ; une seule alerte par commande
//   « essai »    : envoie une alerte d'essai sur ses propres téléphones
// Les clés VAPID sont créées ici au premier appel et restent dans la base (prive.secrets).
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const b64url = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ erreur: "methode" }, 405);
  const service = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: qui, error: errQui } = await service.auth.getUser(jwt);
  if (errQui || !qui?.user) return json({ erreur: "non_connecte" }, 401);
  let corps: Record<string, unknown>;
  try { corps = await req.json(); } catch { return json({ erreur: "requete_invalide" }, 400); }

  const clesVapid = async (): Promise<{ publique: string; privee: string }> => {
    let v = (await service.rpc("svc_lire_secret", { p_nom: "vapid" })).data as string | null;
    if (!v) {
      const k = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]) as CryptoKeyPair;
      const jwk = await crypto.subtle.exportKey("jwk", k.privateKey);
      const pub = new Uint8Array(await crypto.subtle.exportKey("raw", k.publicKey));
      const r = await service.rpc("svc_poser_secret", { p_nom: "vapid", p_valeur: JSON.stringify({ publique: b64url(pub), privee: jwk.d }) });
      if (r.error || !r.data) throw new Error("vapid");
      v = r.data as string; // si deux appels se croisent, la base garde la première paire
    }
    return JSON.parse(v);
  };
  // Envoie à tous les téléphones abonnés de ces comptes ; retire les abonnements morts (téléphone changé, alerte refusée).
  const envoyer = async (users: string[], message: Record<string, unknown>) => {
    if (!users.length) return 0;
    const { data: abos } = await service.from("abonnements_push").select("id,endpoint,p256dh,auth").in("user_id", users);
    if (!abos?.length) return 0;
    const v = await clesVapid();
    webpush.setVapidDetails("https://menuipro.onrender.com", v.publique, v.privee);
    let n = 0;
    await Promise.all(abos.map(async (a) => {
      try {
        await webpush.sendNotification({ endpoint: a.endpoint, keys: { p256dh: a.p256dh, auth: a.auth } }, JSON.stringify(message), { TTL: 86400, urgency: "high" });
        n++;
      } catch (e) {
        const code = (e as { statusCode?: number }).statusCode;
        if (code === 404 || code === 410) await service.from("abonnements_push").delete().eq("id", a.id);
        else console.error("push", code, String((e as Error).message || e).slice(0, 200));
      }
    }));
    return n;
  };

  try {
    const action = String(corps.action ?? "");
    if (action === "cle") return json({ cle: (await clesVapid()).publique });

    if (action === "essai") {
      const n = await envoyer([qui.user.id], { titre: "🔔 MenuiPro", corps: "Les alertes de commande marchent sur ce téléphone.", url: "/" });
      return json({ ok: true, envoyees: n });
    }

    if (action === "commande") {
      const id = String(corps.id ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ erreur: "commande_inconnue" }, 400);
      const { data: c } = await service.from("commandes").select("id,menuisier_id,quincaillerie_id,meuble,total").eq("id", id).maybeSingle();
      if (!c || c.menuisier_id !== qui.user.id) return json({ erreur: "commande_inconnue" }, 404); // seul l'auteur déclenche l'alerte
      const { data: neuve } = await service.rpc("svc_marquer_alerte", { p_commande: id });
      if (!neuve) return json({ ok: true, deja: true });
      const { data: m } = await service.from("profils").select("nom").eq("id", c.menuisier_id).maybeSingle();
      const { data: q } = await service.from("quincailleries").select("owner_id").eq("id", c.quincaillerie_id).maybeSingle();
      const { data: equipe } = await service.from("profils").select("id").eq("quincaillerie_id", c.quincaillerie_id).in("role", ["quincaillerie", "employe"]);
      const users = [...new Set([q?.owner_id, ...(equipe ?? []).map((e) => e.id)].filter(Boolean) as string[])];
      const total = c.total ? " · " + Number(c.total).toLocaleString("fr-FR") + " F" : "";
      const n = await envoyer(users, { titre: "📦 Nouvelle commande", corps: (m?.nom || "Un menuisier") + " : " + String(c.meuble || "").slice(0, 80) + total, url: "/?onglet=compte", tag: "commande-" + id });
      return json({ ok: true, envoyees: n });
    }
    return json({ erreur: "action_inconnue" }, 400);
  } catch (e) {
    console.error(String((e as Error).message || e));
    return json({ erreur: "erreur_serveur" }, 500);
  }
});
