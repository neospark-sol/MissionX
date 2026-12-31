import { nonceFor, verifyGoogle, scope } from "./security.mjs";

const escape = text => String(text).replace(/[&<>"']/g,
  c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"})[c]);

function error(status = 400) {
  return new Response("MissionX could not authorize this request. Start again from your chat app.", {
    status, headers: {"cache-control":"no-store","content-type":"text/plain; charset=utf-8","x-content-type-options":"nosniff"}
  });
}

async function consentPage(request, env) {
  const oauth = env.OAUTH_PROVIDER;
  const auth = await oauth.parseAuthRequest(request);
  if (auth.codeChallengeMethod !== "S256" || !/^[\w-]{43}$/.test(auth.codeChallenge || "")) return error();
  const info = await oauth.describeConsent(auth);
  const target = new URL(info.redirectUri);
  if (target.protocol !== "https:" && !(target.protocol === "http:" && info.redirectIsLoopback)) return error();
  const {handle, headers} = await oauth.beginConsent(auth);
  const nonce = crypto.randomUUID();
  const challenge = await nonceFor(handle);
  headers.set("Content-Type","text/html; charset=utf-8");
  headers.set("Cache-Control","no-store");
  headers.set("Referrer-Policy","strict-origin");
  headers.set("Cross-Origin-Opener-Policy","same-origin-allow-popups");
  headers.set("X-Content-Type-Options","nosniff");
  headers.set("Content-Security-Policy",`default-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self' ${target.origin}; script-src 'nonce-${nonce}' https://accounts.google.com/gsi/client; style-src 'unsafe-inline' https://accounts.google.com/gsi/style; frame-src https://accounts.google.com; connect-src https://accounts.google.com; img-src https://accounts.google.com data:`);
  const html = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Connect to MissionX</title>
<style>
*{box-sizing:border-box}body{margin:0;padding:24px;background:#0c1426;color:#f5f8ff;font:16px/1.5 system-ui;min-height:100svh;display:grid;place-items:center}
main{max-width:490px;width:100%;padding:clamp(20px,5vw,36px);border:1px solid #304668;border-radius:24px;background:#14213a;overflow-wrap:anywhere}
header{font-weight:700;display:flex;align-items:center;gap:10px;color:#abcfff}svg{width:34px}h1{font-size:26px;line-height:1.2;margin:22px 0 14px}
p,li{color:#d0dbef}b{color:white}aside{background:#0c172d;padding:14px;border-radius:12px;font-size:14px}
aside small{display:block;color:#9fb2d5}aside strong{font-size:17px;color:#9ed3ff}ul{padding-left:20px;margin:18px 0}li{margin:6px 0}
footer{display:flex;justify-content:space-between;gap:12px;margin-top:20px}
button{padding:11px 16px;border:none;border-radius:10px;background:#31415d;color:white;font:600 15px system-ui;cursor:pointer}
#allow{background:#99d0ff;color:#061531}#allow:disabled{opacity:.42;cursor:default}#status{font-size:14px;color:#becfec}
</style>
<main><header><svg viewBox="0 0 36 36" fill="none" aria-hidden="true"><rect width="36" height="36" rx="10" fill="#2369fb"/><rect x="7" y="8" width="22" height="11" rx="3" fill="white"/><rect x="7" y="21" width="10" height="7" rx="2" fill="#95c4ff"/><rect x="19" y="21" width="10" height="7" rx="2" fill="#95c4ff"/></svg>MissionX</header>
<h1>Connect this app for 24 hours?</h1>
<aside><small>${info.clientDomain ? "Client domain" : "App name supplied by the client"}</small><b dir="auto">${escape(info.clientDomain || info.clientName)}</b><small>Access will go to</small><strong dir="ltr">${escape(target.host)}</strong></aside>
${info.redirectIsLoopback ? "<p>Only continue if you started this connection on this computer. Any local app could be listening.</p>" : "<p>Check the destination above. Only allow an app you trust.</p>"}
<ul><li>See installed app names, local help guides, window titles and saved workspace names.</li><li>While the Mac is unlocked, launch or activate an installed app and run its supported built-in navigation actions. These actions do not edit content or send messages.</li><li>While unlocked, request screen tasks using local OCR of the selected foreground window and Accessibility menus/buttons. Only sanitized navigation controls, your task and app help go to the AI model chosen on the Mac (Apple's on-device model, Codex Luna, Jev or a local model). Supported navigation runs automatically within bounded limits; other proposed interactions require review on your Mac. Check task status remotely.</li><li>Focus, minimise or maximise windows.</li><li>While unlocked, search open windows and file names (not file contents), open a file it found, and see the orders sent to this Mac in the last 24 hours. File search can be switched off in the MissionX menu.</li><li>Check processor, memory and network state, including the names of the busiest apps while unlocked.</li><li>Only if you turn each one on in the MissionX menu (both are off by default): receive a picture of one open window you ask for, and connect or disconnect Cloudflare WARP. Without the picture setting or App Control, screenshots stay on the Mac.</li><li>Only if you turn on advanced features in the MissionX menu (off by default) and the chat gives your two unlock values: for a short time, with no one at the Mac, this app can open a website, open a place you saved in My Places and run a chain of an app's own commands. It can also see the names of your saved places. The unlock is only for the app that gave the values. Other apps you have connected stay locked. The chat is told to show you each plan and wait for your yes before it runs.</li><li>Only if you turn on App Control in the MissionX menu (off by default), put an app on the list there and unlock this chat: see the windows of that app as pictures and text, and click, type and pick files in it. A banner with a Stop button stays on the Mac. Steps that can send, delete or share wait for your approval on the Mac.</li><li>In Away Mode, check Mac health and queue or cancel requests even while locked, subject to your Mac settings.</li><li>Search Office guides and send drafts for review. When you enable unattended Office saving on the Mac, create new Word, Excel and PowerPoint files in ~/MissionX Inbox without approving each file, including while locked in Away Mode. Existing files are preserved.</li><li>Ask you to approve closing a window or restoring a workspace on your Mac.</li></ul>
<form method="post" action="/authorize">
<input type="hidden" name="handle" value="${escape(handle)}"><input type="hidden" name="credential" id="credential">
<div id="google" data-client="${escape(env.GOOGLE_CLIENT_ID)}"></div>
<div role="status" id="status">Sign in with the authorised Google account to continue.</div>
<footer><button name="decision" value="deny">Cancel</button><button id="allow" disabled name="decision" value="approve">Allow for 24 hours</button></footer></form>
</main>
<script nonce="${nonce}">
function startSignIn(){
  const el=document.getElementById('google');
  google.accounts.id.initialize({client_id:el.dataset.client,nonce:'${challenge}',auto_select:false,callback:({credential})=>{
    if (!credential) return;
    document.getElementById('credential').value=credential;
    document.getElementById('allow').disabled=false;
    document.getElementById('status').textContent='Check the destination above, then allow or cancel.';
  }});
  google.accounts.id.renderButton(el,{type:'standard',size:'large',theme:'outline'});
}
</script><script nonce="${nonce}" src="https://accounts.google.com/gsi/client" async></script>
<script nonce="${nonce}">window.addEventListener('load',()=>{if(window.google?.accounts?.id) startSignIn();else document.getElementById('status').textContent='Google sign-in could not load. Open this page in a browser with Google sign-in enabled.'});</script></html>`;
  return new Response(html,{headers});
}

function redirect(headers, url) {
  headers.set("Location", url);
  headers.set("Referrer-Policy","no-referrer");
  headers.set("Cache-Control","no-store");
  return new Response(null,{status:303,headers});
}

export async function authHandler(request, env) {
  if (new URL(request.url).pathname !== "/authorize") return new Response("Not found", {status:404});
  try {
    if (request.method === "GET") return await consentPage(request,env);
    if (request.method !== "POST" || request.headers.get("origin") !== env.ORIGIN ||
        request.headers.get("content-type")?.split(";")[0] !== "application/x-www-form-urlencoded") return error(403);
    const size = Number(request.headers.get("content-length"));
    if (!Number.isSafeInteger(size) || size < 1 || size > 16384) return error();
    const form = new URLSearchParams(await request.text());
    const handle = form.get("handle"), decision = form.get("decision");
    const oauth = env.OAUTH_PROVIDER;
    if (!handle) return error();
    if (decision === "deny") {
      const denied = await oauth.denyConsent(request,handle);
      return redirect(denied.headers,denied.redirectTo);
    }
    if (decision !== "approve") return error();
    // `client` tells this connection from every other one, so the Mac can unlock one app and not the rest.
    const props = {...await verifyGoogle(form.get("credential"), await nonceFor(handle), env), client:crypto.randomUUID()};
    const approved = await oauth.approveConsent(request,handle,{scope:[scope,"offline_access"]});
    const grant = await oauth.completeAuthorization({request:approved.request,userId:props.subject,
      metadata:{},scope:approved.request.scope,props});
    return redirect(approved.headers,grant.redirectTo);
  } catch { return error(403); }
}
