import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
const html=read("index.html"),edge=read("supabase/functions/send-push/index.ts");
test("Permission migration grants only the necessary server columns",()=>{
 const sql=read("supabase/push-permissoes-v17.sql");
 assert.match(sql,/grant select \(family_id,user_id\) on public\.family_members to service_role/i);
 assert.match(sql,/grant select \(id,family_id,user_id,kind,author_name,body\) on public\.family_messages to service_role/i);
 assert.match(sql,/grant update \(push_sent_at\) on public\.family_messages to service_role/i);
 assert.doesNotMatch(sql,/to\s+(anon|authenticated|public)\b/i);
});
test("Public config checks actual REST access to members, messages and subscriptions",()=>{
 assert.match(edge,/registrationReady=!members\.error&&!devices\.error/);
 assert.match(edge,/queueReady=!queue\.error&&!messages\.error&&!members\.error&&!devices\.error/);
 assert.match(edge,/head:true\}\)\.limit\(0\)/);
});
test("Session refresh retries once and sends only the refreshed user's JWT",async()=>{
 const start=html.indexOf("async function pushCall("),end=html.indexOf("async function pushRegistration()",start);
 const calls=[];let token="old-token",refreshes=0;
 const ctx=vm.createContext({AbortController,setTimeout,clearTimeout,SUPABASE_URL:"https://example.test",SUPABASE_ANON:"publishable",PUSH_VERSION:"familia-pro-push-v17",me:{id:"user1"},
 sb:{auth:{getSession:async()=>({data:{session:{user:{id:"user1"},access_token:token}}}),refreshSession:async()=>{refreshes++;token="new-token";return {data:{session:{user:{id:"user1"}}}}}}},
 fetch:async(url,opt)=>{calls.push(opt.headers.Authorization);return {status:calls.length===1?401:200,ok:calls.length!==1,json:async()=>({version:"familia-pro-push-v17",ok:calls.length!==1,registered:calls.length!==1})}}});
 vm.runInContext(html.slice(start,end),ctx);
 const result=await ctx.pushCall("register",{subscription:{endpoint:"test"}});
 assert.equal(result.registered,true);assert.deepEqual(calls,["Bearer old-token","Bearer new-token"]);assert.equal(refreshes,1);
});
test("Cache updates keep the same worker scope and bypass cached navigation",()=>{
 assert.match(html,/register\("\/sw\.js", \{updateViaCache:"none"\}\)/);
 assert.match(html,/checkWorkerUpdate\(true\)/);
 const sw=read("sw.js");
 assert.match(sw,/familia-pro-push17r2/);
 assert.match(sw,/fetch\(e\.request,\{cache:"no-store"\}\)/);
 assert.match(sw,/k\.startsWith\("familia-pro-"\)/);
 assert.doesNotMatch(html,/localStorage\.clear\(/);
});
