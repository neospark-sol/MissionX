import test from "node:test";
import assert from "node:assert/strict";
import { awayHandler } from "../src/away.mjs";
import { awayPage } from "../src/away-page.mjs";
import { now } from "../src/security.mjs";
const origin="https://away.example.test";
const id=crypto.randomUUID();
const cookie="__Host-mx-away="+crypto.randomUUID()+crypto.randomUUID();
const valid={subject:"synthetic",email:"owner@example.test",expiresAt:now()+500};
function setup(props=valid) {
  const calls=[];
  const env={ORIGIN:origin, OWNER_EMAIL:valid.email, GOOGLE_CLIENT_ID:"test-id",BRIDGE_KEY:"b".repeat(64),
    OAUTH_KV:{get:async k=>{assert.match(k,/^mx:away:[a-f0-9]{64}$/);return props}, delete:async k=>calls.push(k)},
    MAC:{fetch:async (_,opts)=>{calls.push(JSON.parse(opts.body));return Response.json({ok:true,result:{locked:true}})}}};
  function api(input,headers={},route="api") {
    const body=JSON.stringify(input);
    return awayHandler(new Request(origin+"/away/"+route,{method:"POST",body,headers:{
      "content-length":String(Buffer.byteLength(body)),cookie,"content-type":"application/json",origin,
      "x-missionx-away":"1",...headers}}),env);
  }
  return {env,api,calls};
}
test("Public landing page contains a bound challenge and no inbox",async()=>{
  const {env}=setup();
  const response=await awayHandler(new Request(origin+"/away"),env);
  assert.match(response.headers.get("set-cookie"),/^__Host-mx-login-[0-9a-f-]+=.*HttpOnly; Secure; SameSite=Lax/);
  assert.match(response.headers.get("content-security-policy"),/frame-ancestors 'none'/);
  const html=await response.text();
  assert.match(html,/google.accounts.id.initialize/);assert.doesNotMatch(html,/owner@example|commandForm/);
});
test("Dashboard contains no third party scripts or untrusted interpolation",async()=>{
  const {env}=setup();
  const response=await awayHandler(new Request(origin+"/away",{headers:{cookie}}),env);
  const html=await response.text();
  assert.doesNotMatch(html,/accounts.google.com|__NONCE__|\.innerHTML|owner@example/);
  assert.match(html,/commandForm/);assert.match(response.headers.get("cache-control"),/no-store/);
  const nonce=html.match(/<script nonce="([^"]+)">/)[1];
  assert.ok(response.headers.get("content-security-policy").includes("'nonce-"+nonce+"'"));
});
for(const [name,props] of [["wrong owner",{...valid,email:"b@example.test"}],["expired",{...valid,expiresAt:now()}],["unknown",null]]){
  test("Blocked phone grant "+name,async()=>{const {api,calls}=setup(props);assert.equal((await api({action:"status"})).status,401);assert.equal(calls.length,0)});
}
for(const [name,headers] of [["CSRF",{origin:"https://other.example.test"}],["no header",{"x-missionx-away":""}],["no cookie",{cookie:""}],["oversize",{"content-length":"3000"}],["duplicate cookie",{cookie:cookie+"; "+cookie}]]) {
  test("Block "+name,async()=>{const {api,calls}=setup();assert.ok((await api({action:"status"},headers)).status>=400);assert.equal(calls.length,0)});
}
for(const [action,expected,fields] of [["queue","queue",{operation:"workspace",target:"Design"}],["approve","phone_approve",{id}],["cancel","cancel_queued",{id}],["status","phone_status",{}]]){
  test("Map phone "+action+" only to intended tool",async()=>{
    const {api,calls}=setup();assert.equal((await api({action,...fields})).status,200);
    assert.deepEqual(calls,[{name:"missionx_"+expected,arguments:fields}]);
  });
}
for(const bad of [{action:"focus",id},{action:"queue",operation:"shell",target:"Demo"},{action:"queue",operation:"show",target:"A\u202eB"},{action:"approve",id,force:true},{action:"approve",id:"unknown"}]){
  test("No side effects for "+JSON.stringify(bad),async()=>{const {api,calls}=setup();assert.equal((await api(bad)).status,400);assert.equal(calls.length,0)});
}
test("Sign-out deletes hashed session reference and clears cookie",async()=>{
  const {api,calls}=setup();const reply=await api({},{},"logout");
  assert.match(reply.headers.get("set-cookie"),/Max-Age=0/);assert.match(calls[0],/^mx:away:[a-f0-9]{64}$/);
});
test("Phone commands only prepare supported drafts",()=>{
  const html=awayPage(), script=html.split('<script nonce="__NONCE__">')[1].split("</script>")[0];
  new Function(script);
  const parse=new Function(script.slice(script.indexOf("function parse("),script.indexOf("$('commandForm').addEventListener"))+";return parse")();
  assert.deepEqual(parse("Queue my Design workspace."),{operation:"workspace",target:"Design"});
  assert.deepEqual(parse("Minimise all Safari windows."),{operation:"minimize",target:"Safari"});
  assert.deepEqual(parse("How is my Mac?"),{status:true});
  assert.equal(parse("Run a script"),null);
});
test("Independent sign-ins survive an idle five minutes and other tabs",async()=>{
  const {env}=setup();
  const load=async()=>{
    const response=await awayHandler(new Request(origin+"/away"),env);
    const html=await response.text(), binding=response.headers.get("set-cookie");
    assert.match(binding,/Max-Age=1800/);
    assert.match(html,/refreshIfStale/);
    const flow=html.match(/flow:'([0-9a-f-]+)'/)[1];
    assert.ok(binding.startsWith("__Host-mx-login-"+flow+"="));
    return {flow,token:binding.split(";")[0]};
  };
  const a=await load(),b=await load();
  assert.notEqual(a.flow,b.flow);
  async function tryLogin(flow,cookies) {
    return awayHandler(new Request(origin+"/away/login",{method:"POST",headers:{
      "x-missionx-away":"1","content-type":"application/json",origin,cookie:cookies
    },body:JSON.stringify({flow,credential:"fake-signed-token"})}),env);
  }
  const stale=await tryLogin(a.flow,b.token);
  assert.equal(stale.status,409);assert.match((await stale.json()).error,/expired/);
  for (const {flow} of [a,b]) {
    const invalid=await tryLogin(flow,a.token+"; "+b.token);
    assert.equal(invalid.status,403);
    assert.match((await invalid.json()).error,/could not verify/);
    assert.equal(invalid.headers.get("set-cookie"),null);
  }
});
test("Body size is enforced when the browser omits Content-Length",async()=>{
  const {env,calls}=setup();
  const post=body=>awayHandler(new Request(origin+"/away/api",{method:"POST",headers:{
    "x-missionx-away":"1","content-type":"application/json",origin,cookie
  },body}),env);
  assert.equal((await post(JSON.stringify({action:"status"})+" ".repeat(2048))).status,400);
  assert.equal(calls.length,0);
  assert.equal((await post(JSON.stringify({action:"status"}))).status,200);
});
