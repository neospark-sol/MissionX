import { createRemoteJWKSet, jwtVerify } from "jose";

export const DAY = 86_400;
export const scope = "missionx:control";
const encoder = new TextEncoder();
const google = createRemoteJWKSet(new URL("https://www.googleapis.com/oauth2/v3/certs"));
const hex = bytes => Array.from(new Uint8Array(bytes), byte => byte.toString(16).padStart(2, "0")).join("");
export const now = () => Math.floor(Date.now() / 1000);
export async function nonceFor(handle) {
  return hex(await crypto.subtle.digest("SHA-256", encoder.encode("missionx-consent-v1:" + handle)));
}

export async function verifyGoogle(token, nonce, env, keyResolver = google) {
  if (!env.GOOGLE_CLIENT_ID || !env.OWNER_EMAIL || !nonce || !token) throw new Error("Missing sign-in");
  const { payload } = await jwtVerify(token, keyResolver, {
    issuer: ["accounts.google.com", "https://accounts.google.com"],
    audience: env.GOOGLE_CLIENT_ID,
    algorithms: ["RS256"],
    maxTokenAge: 300,
    requiredClaims: ["iat", "exp", "sub", "email", "nonce"]
  });
  if (payload.nonce !== nonce || payload.email_verified !== true ||
      typeof payload.email !== "string" || !payload.sub || typeof payload.sub !== "string" ||
      payload.aud !== env.GOOGLE_CLIENT_ID ||
      (payload.azp && payload.azp !== env.GOOGLE_CLIENT_ID)) throw new Error("Not authorized");
  if (payload.email.toLowerCase() !== env.OWNER_EMAIL.toLowerCase()) throw new Error("Owner mismatch");
  return { subject: payload.sub, email: payload.email.toLowerCase(), expiresAt: payload.iat + DAY };
}

export function validSession(props, env, seconds = now()) {
  return Boolean(typeof props?.subject === "string" && props.subject.trim() &&
    typeof env.OWNER_EMAIL === "string" && env.OWNER_EMAIL && typeof props.email === "string" &&
    props.email.toLowerCase() === env.OWNER_EMAIL.toLowerCase() &&
    Number.isSafeInteger(props.expiresAt) && seconds < props.expiresAt && props.expiresAt <= seconds + DAY);
}

export async function bridgeHeaders(keyString, body) {
  if (!/^[0-9a-f]{64}$/.test(keyString)) throw new Error("Private bridge unavailable");
  const stamp = String(now()), nonce = crypto.randomUUID();
  const key = await crypto.subtle.importKey("raw", encoder.encode(keyString),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode([stamp, nonce, body].join("\n")));
  return { "content-type": "application/json", "x-missionx-time": stamp,
    "x-missionx-nonce": nonce, "x-missionx-signature": hex(signature) };
}
