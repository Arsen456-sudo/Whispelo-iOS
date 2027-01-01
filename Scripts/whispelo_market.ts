import { SignJWT, importPKCS8, decodeJwt } from "npm:jose@6.1.3";
const env = Deno.env;
const bundle = env.get("APPLE_BUNDLE_ID");
const issuer = env.get("APPLE_ISSUER_ID");
const kid = env.get("APPLE_KEY_ID");
const pem = env.get("APPLE_PRIVATE_KEY");
const ready = Boolean(bundle && issuer && kid && pem);
async function apple(tx:string) {
  if (!ready || typeof tx !== "string" || !/^\d{1,22}$/.test(tx)) throw Error();
  const key = await importPKCS8(pem!.replaceAll("\\n","\n"),"ES256");
  const jwt = await new SignJWT({bid:bundle}).setProtectedHeader({alg:"ES256",kid,typ:"JWT"})
    .setIssuer(issuer!).setIssuedAt().setExpirationTime("3m").setAudience("appstoreconnect-v1").sign(key);
  const res = await fetch("https://api.storekit.apple.com/inApps/v1/transactions/"+tx,
    {headers:{Authorization:"Bearer "+jwt},redirect:"error"});
  if (!res.ok) throw Error();
  // Only decode Apple's direct HTTPS response, never a client-supplied JWS.
  const p = decodeJwt((await res.json()).signedTransactionInfo);
  const match = /^app\.whispelo\.pells\.(100|500|1200)$/.exec(String(p.productId));
  const n = Number(p.quantity);
  if (!match || p.transactionId!==tx || p.bundleId!==bundle || p.environment!=="Production" ||
      !p.appAccountToken || !Number.isSafeInteger(n) || n<1 || n>10) throw Error();
  return JSON.stringify({tx,token:p.appAccountToken,credit:Number(match[1])*n,refund:!!p.revocationDate});
}
// Device bearer tokens are verified against the administrator-approved digest in the locked SQL row.
Deno.serve(async req => {
  const fail = (status: number) => new Response(null, {status});
  if (req.method !== "POST") return fail(405);
  const token = req.headers.get("x-whisp-device");
  if (!token || !/^[A-F0-9-]{72}$/.test(token)) return fail(401);
  if (Number(req.headers.get("content-length") ?? 0) > 1024) return fail(413);
  const body = await req.json().catch(() => null);
  const valid = (id: unknown) => typeof id === "string" && /^[a-zA-Z0-9+/]{43}=$/.test(id);
  if (!valid(body?.actor) || !["sync","profile","buy","equip","clear","claim","apple"].includes(body.action)
    || (body.action === "profile" && !valid(body.target))
    || (["buy","equip"].includes(body.action) && (typeof body.item !== "string" || !/^[a-z0-9-]{1,40}$/.test(body.item)))) return fail(400);
  const hash = await crypto.subtle.digest("SHA-256",new TextEncoder().encode(token));
  const fingerprint = Array.from(new Uint8Array(hash), b=>b.toString(16).padStart(2,"0")).join("");
  const secret = JSON.parse(env.get("SUPABASE_SECRET_KEYS") || "{}").default;
  const key = secret || env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!key) return fail(503);
  const rpc = (action:string,item:unknown) => fetch(Deno.env.get("SUPABASE_URL")+"/rest/v1/rpc/whisp_market", {
    method:"POST", headers:{apikey:key, ...(secret ? {} : {Authorization:"Bearer "+key}), "Content-Type":"application/json"},
    body:JSON.stringify({actor:body.actor,fingerprint,action,item,target:body.target??null})
  });
  let item = body.item??null;
  if (body.action==="apple") {
    const access = await rpc("sync",null);
    if (!access.ok || !(await access.json()).storeToken) return fail(401);
    try { item = await apple(item); } catch { return fail(422); }
  }
  const result = await rpc(body.action,item);
  if (!result.ok) return fail(502);
  const data = await result.json();
  return Response.json(data.error ? data : {...data,storeReady:ready},{headers:{"Cache-Control":"no-store"}});
});
