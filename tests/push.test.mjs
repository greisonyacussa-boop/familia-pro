import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";
import {cleanSub,validEndpoint,notificationFor,expiredStatus,retryableStatus} from "../supabase/functions/send-push/push-core.mjs";
const read=p=>readFileSync(new URL("../"+p,import.meta.url),"utf8");
test("Single-file edge function contains the exact tested core",()=>{
  assert.ok(read("supabase/functions/send-push/index.ts").includes(read("supabase/functions/send-push/push-core.mjs")));
});
test("Only known HTTPS browser push endpoints and valid subscription keys",()=>{
  for(const url of ["https://fcm.googleapis.com/fcm/send/example","https://web.push.apple.com/Qabc","https://updates.push.services.mozilla.com/wpush/v2/example","https://wns2.notify.windows.com/x"])assert.equal(validEndpoint(url),true,url);
  for(const url of ["http://fcm.googleapis.com/foo","https://127.0.0.1/x","https://fcm.googleapis.com.evil.test/x","https://fcm.googleapis.com@evil.test/x","https://fcm.googleapis.com:8080/x","https://localhost/x"])assert.equal(validEndpoint(url),false,url);
  assert.ok(cleanSub({endpoint:"https://fcm.googleapis.com/fcm/send/example",keys:{p256dh:"B"+"a".repeat(86),auth:"a".repeat(22)}}));
  assert.equal(cleanSub({endpoint:"https://fcm.googleapis.com/fcm/send/example",keys:{p256dh:"invalid",auth:"invalid"}}),null);
});
test("Private content stays off the lock screen unless opted in",()=>{
  const msg={id:"demo",kind:"comprado",author_name:"Pessoa Teste",body:"Conteúdo privado"};
  const privateResult=notificationFor(msg);
  assert.match(privateResult.title,/comprado/);
  assert.doesNotMatch(privateResult.body,/Pessoa Teste|Conteúdo privado/);
  assert.match(notificationFor(msg,true).body,/Pessoa Teste: Conteúdo privado/);
  assert.equal(notificationFor(msg).tag,"familia-msg-demo");
});
test("Only gone endpoints expire; rate limit/network failures retry",()=>{
  assert.equal(expiredStatus(404),true);assert.equal(expiredStatus(410),true);
  assert.equal(expiredStatus(403),false);assert.equal(expiredStatus(401),false);
  for(const code of [0,429,500,503])assert.equal(retryableStatus(code),true);
  assert.equal(retryableStatus(403),false);
});
test("Service worker displays Push with app closed and opens its own origin",async()=>{
  const handlers={},notifications=[],opened=[];
  const self={location:{origin:"https://familia-pro-eight.vercel.app"},addEventListener:(k,v)=>handlers[k]=v,
    registration:{showNotification:async(t,o)=>notifications.push({t,o})},
    clients:{matchAll:async()=>[],openWindow:async url=>opened.push(url)}};
  vm.runInNewContext(read("sw.js"),{self,URL,Set,Response});
  let promise;
  handlers.push({data:{json:()=>({title:"Família Pro",body:"Teste",tag:"test",url:"https://evil.test"})},waitUntil:p=>promise=p});
  await promise;assert.equal(notifications[0].o.body,"Teste");assert.equal(notifications[0].o.data.url,"/?notificacao=1");
  handlers.notificationclick({notification:{close(){}},waitUntil:p=>promise=p});
  await promise;assert.deepEqual(opened,["/?notificacao=1"]);
});
test("Server queues only new messages and restricts dispatch token to service role",()=>{
  const sql=read("supabase/push-automatico.sql"),edge=read("supabase/functions/send-push/index.ts");
  assert.match(sql,/after insert on public\.family_messages/i);
  assert.match(sql,/revoke all on public\.family_push_outbox from public, anon, authenticated/i);
  assert.match(sql,/token uuid not null default gen_random_uuid/i);
  assert.match(edge,/\.eq\("token",token\)/);
  assert.match(edge,/m\.user_id!==msg\.user_id/);
  assert.match(edge,/\.not\("enabled_at","is",null\)/);
  assert.doesNotMatch(sql,/insert into public\.family_push_outbox[^;]+select/i);
});
