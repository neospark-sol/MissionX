import { z } from "zod";
import { nonceFor, now, validSession, verifyGoogle } from "./security.mjs";
import { callMac, queueSchema } from "./tools.mjs";
import { awayPage } from "./away-page.mjs";

// A tab owns its own binding. A second tab or a speculative page load must
// never invalidate a sign-in already in progress.
const challengeTTL = 1800;
const loginCookie = flow => "__Host-mx-login-" + flow;
const sessionCookie = "__Host-mx-away";
const value = () => crypto.randomUUID() + crypto.randomUUID();
const cookie = (name, token, seconds) =>
  name+"="+token+"; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age="+seconds;
function read(req,name) {
  const key = name+"=";
  const matches = (req.headers.get("cookie")||"").split(";").map(x=>x.trim()).filter(x=>x.startsWith(key));
  const token = matches.length === 1 && matches[0].slice(key.length);
  return token && /^[0-9a-f-]{72}$/.test(token) ? token : null;
}
const common = {"cache-control":"private, no-store","x-content-type-options":"nosniff",
  "referrer-policy":"no-referrer","x-frame-options":"DENY","permissions-policy":"camera=(), microphone=(), geolocation=()"};
const json = (data,status=200)=>Response.json(data,{status,headers:common});
const error = (status,message)=>json({error:message},status);
const storageKey = async token=>"mx:away:"+await nonceFor("session-"+token);
const schema = z.discriminatedUnion("action",[
  z.strictObject({action:z.literal("status")}),
  queueSchema.extend({action:z.literal("queue")}),
  z.strictObject({action:z.enum(["cancel","approve"]),id:z.string().uuid()})
]);

function page(html,nonce,google=false) {
  const g = google ? " https://accounts.google.com" : "";
  return new Response(html,{headers:{...common,"content-type":"text/html; charset=utf-8",
    "referrer-policy":google?"strict-origin":"no-referrer",
    "cross-origin-opener-policy":"same-origin-allow-popups",
    "content-security-policy":`default-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'; script-src 'nonce-${nonce}'${g}; style-src 'unsafe-inline'${g}; connect-src 'self'${g}; frame-src ${google?g:"'none'"}; img-src data:${g}`
  }});
}

async function signIn(env,nonce) {
  const challenge = value(), flow = crypto.randomUUID();
  const id = env.GOOGLE_CLIENT_ID;
  if (!/^[a-zA-Z0-9._-]+$/.test(id)) return error(503,"Google sign-in unavailable.");
  const response = page(`<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
  <title>MissionX • Away Mode</title><style>
  *{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at 40% 10%,#183569,#081322 60%);color:#edf5ff;font:16px/1.55 system-ui;display:grid;place-items:center;min-height:100svh;padding:20px}
  main{background:#101e34;border:1px solid #2a4265;border-radius:25px;padding:clamp(22px,5vw,40px);width:min(100%,440px)}h1{font-size:32px;line-height:1.1;margin:24px 0 14px;letter-spacing:-1px}
  p{color:#bed1eb;margin:12px 0 26px}b{display:flex;align-items:center;gap:10px;font-size:19px}i{background:linear-gradient(#fff 49%,transparent 49% 60%,#9fc5ff 60%) content-box,#287bff;padding:8px 6px;width:36px;height:36px;border-radius:11px}
  small{display:block;color:#9db5d6;margin-top:22px}#warn{color:#ffcc9c;margin-top:14px}a{color:#a4d9ff;font-weight:600}</style>
  <main><b><i></i>MissionX</b><h1>Away from your Mac?</h1><p>Check its health and queue work for your return. Your Mac stays locked until you unlock it.</p>
  <div id="signin"></div><div id="warn" role="status"></div><a id="retry" href="/away" hidden>Restart sign-in</a><small>Only the authorised Google account can sign in. Access expires in 24 hours.</small></main>
  <script nonce="${nonce}" src="https://accounts.google.com/gsi/client"></script>
  <script nonce="${nonce}">
  const warn=document.getElementById('warn');
  const retry=document.getElementById('retry');
  let checking=false;
  const opened=Date.now();
  function refreshIfStale(){
    if(!checking && !document.hidden && Date.now()-opened>=(${challengeTTL}-120)*1000) location.replace('/away');
  }
  window.addEventListener('pageshow',refreshIfStale);
  document.addEventListener('visibilitychange',refreshIfStale);
  setInterval(refreshIfStale,30000);
  if(!window.google?.accounts?.id){warn.textContent='Open this link in a browser that allows Google sign-in.';retry.hidden=false}
  else{
    google.accounts.id.initialize({client_id:'${id}',nonce:'${await nonceFor("phone-"+challenge)}',auto_select:false,callback:async result=>{
      if(checking)return;checking=true;retry.hidden=true;
      try{
        warn.textContent='Checking your account…';
        const response=await fetch('/away/login',{method:'POST',headers:{'content-type':'application/json','X-MissionX-Away':'1'},body:JSON.stringify({credential:result.credential,flow:'${flow}'})});
        if(response.ok){location.replace('/away');return}
        const body=await response.json().catch(()=>({}));
        warn.textContent=body.error || 'Sign-in is temporarily unavailable. Please try again.';
      }catch{warn.textContent='Could not reach MissionX. Check your network and try again.'}
      checking=false;retry.hidden=false;
    }});
    google.accounts.id.renderButton(document.getElementById('signin'),{size:'large',theme:'outline',shape:'pill'});
  }</script></html>`,nonce,true);
  response.headers.append("set-cookie",cookie(loginCookie(flow),challenge,challengeTTL));
  return response;
}

// Browser fetch can omit Content-Length. Limit the actual bytes in either case.
async function boundedJSON(request,limit) {
  if (!request.body || Number(request.headers.get("content-length"))>limit) return null;
  const reader=request.body.getReader();
  let bytes=0, text="";
  const decoder=new TextDecoder("utf-8",{fatal:true});
  try {
    while (true) {
      const {value,done}=await reader.read();
      if (done) return JSON.parse(text+decoder.decode());
      bytes+=value.byteLength;
      if (bytes>limit) { await reader.cancel();return null; }
      text+=decoder.decode(value,{stream:true});
    }
  } catch { return null; }
}

export async function awayHandler(request,env) {
  const path = new URL(request.url).pathname;
  const get = request.method==="GET" && path==="/away";
  if (!get && (request.method!=="POST" || !["/away/api","/away/logout","/away/login"].includes(path) ||
      request.headers.get("origin")!==env.ORIGIN || request.headers.get("x-missionx-away")!=="1" ||
      request.headers.get("content-type")?.split(";")[0]!=="application/json")) return error(403,"Request denied.");
  const nonce = crypto.randomUUID();
  try {
    if (path==="/away/login") {
      const input = await boundedJSON(request,16384);
      const parsed = z.strictObject({flow:z.string().uuid(),credential:z.string().min(1)}).safeParse(input);
      if (!parsed.success) return error(400,"This page needs to be refreshed. Restart sign-in.");
      const {credential,flow} = parsed.data;
      const challenge = read(request,loginCookie(flow));
      if (!challenge) return error(409,"This sign-in page expired or cookies are disabled. Allow cookies and restart sign-in.");
      let props;
      try {
        props = await verifyGoogle(credential,await nonceFor("phone-"+challenge),env);
      } catch (cause) {
        if (cause.message==="Owner mismatch") return error(403,"Choose the Google account authorised for this Mac.");
        if (cause.code==="ERR_JWKS_TIMEOUT" || cause instanceof TypeError) return error(503,"Google verification is temporarily unavailable. Try again.");
        return error(403,"Google could not verify this sign-in. Restart sign-in for a fresh check.");
      }
      const token = value();
      await env.OAUTH_KV.put(await storageKey(token),JSON.stringify(props),{expiration:props.expiresAt});
      const res = json({ok:true});
      res.headers.append("set-cookie",cookie(sessionCookie,token,props.expiresAt-now()));
      res.headers.append("set-cookie",cookie(loginCookie(flow),"",0));
      return res;
    }
    const token = read(request,sessionCookie);
    if (path==="/away/logout") {
      if (token) await env.OAUTH_KV.delete(await storageKey(token));
      const res = json({ok:true});
      res.headers.set("set-cookie",cookie(sessionCookie,"",0));
      return res;
    }
    const props = token && await env.OAUTH_KV.get(await storageKey(token),"json");
    if (!validSession(props,env)) return get ? await signIn(env,nonce) : error(401,"Sign in again.");
    if (get) return page(awayPage().replace("__NONCE__",nonce),nonce);
    const parsed = schema.safeParse(await boundedJSON(request,2048));
    if (!parsed.success) return error(400,"Choose one supported action and a short app or workspace name.");
    const {action,...args} = parsed.data;
    const name = {status:"phone_status",queue:"queue",approve:"phone_approve",cancel:"cancel_queued"}[action];
    const result = await callMac(env,"missionx_"+name,args);
    const data = JSON.parse(result.content[0].text);
    return json(data,result.isError?503:200);
  } catch { return error(503,"MissionX could not reach the session service. Please try again."); }
}
