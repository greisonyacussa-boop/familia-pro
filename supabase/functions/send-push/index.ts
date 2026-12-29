// v17: automatic delivery through a private per-message outbox, explicit device opt-in.
// Existing VAPID credentials remain exclusively in Supabase Secrets.
import {createClient} from "jsr:@supabase/supabase-js@2.95.2";
import webpush from "npm:web-push@3.6.7";
// BEGIN PUSH CORE
export const VERSION='familia-pro-push-v17';
export const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function validEndpoint(value){
 if(typeof value!=='string'||value.length>2048)return false;
 try{
  const u=new URL(value),h=u.hostname.toLowerCase();
  if(u.protocol!=='https:'||u.username||u.password||u.port||u.hash||u.pathname==='/')return false;
  // Only browser push provider infrastructure; never fetch arbitrary client URLs.
  return ['fcm.googleapis.com','android.googleapis.com','updates.push.services.mozilla.com','push.services.mozilla.com','web.push.apple.com'].includes(h)||h.endsWith('.push.apple.com')||h.endsWith('.notify.windows.com')||h.endsWith('.wns.windows.com')||h.endsWith('.push.services.mozilla.com');
 }catch{return false}
}
export function cleanSub(input){
 if(!input||!validEndpoint(input.endpoint))return null;
 const p256dh=input.keys?.p256dh,auth=input.keys?.auth;
 if(typeof p256dh!=='string'||!/^B[A-Za-z0-9_-]{86}$/.test(p256dh)||typeof auth!=='string'||! /^[A-Za-z0-9_-]{22}$/.test(auth))return null;
 return {endpoint:input.endpoint,p256dh,auth};
}
const labels={comprado:['✅ Item comprado','Um item foi marcado como comprado.'],nao_achei:['❌ Item não encontrado','Um item não foi encontrado.'],falta:['🛒 Falta comprar','Um item foi marcado como faltando.'],mensagem:['💬 Nova mensagem','Sua família enviou uma mensagem.'],alerta:['🔔 Novo alerta','Sua família enviou um alerta.']};
export function notificationFor(msg,preview=false){
 const [label,generic]=labels[msg.kind]||labels.alerta;
 return {title:'Família Pro · '+label,body:preview?((msg.author_name||'Família')+': '+String(msg.body||'')).replace(/[\r\n]+/g,' ').slice(0,180):generic+' Abra o app para ver.',tag:'familia-msg-'+msg.id,url:'/?notificacao=1'};
}
export function retryableStatus(status){return !status||status===429||status>=500;}
export function expiredStatus(status){return status===404||status===410;}
// END PUSH CORE
const env=(k:string)=>(Deno.env.get(k)||"").trim().replace(/^["']|["']$/g,"").trim();
function serviceKey(){
 const explicit=env("SUPABASE_SERVICE_ROLE_KEY")||env("SUPABASE_SECRET_KEY");
 if(explicit)return explicit;
 try{const j=JSON.parse(env("SUPABASE_SECRET_KEYS"));return j.default||Object.values(j)[0]||""}catch{return ""}
}
const pub=env("VAPID_PUBLIC_KEY"),priv=env("VAPID_PRIVATE_KEY"),subject=env("VAPID_SUBJECT")||"https://familia-pro-eight.vercel.app";
let configured=false;
try{if(/^B[A-Za-z0-9_-]{86}$/.test(pub)&&/^[A-Za-z0-9_-]{43}$/.test(priv)){webpush.setVapidDetails(subject,pub,priv);configured=true}}catch{}
const fingerprint=configured?[...new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(pub)))].slice(0,12).map(b=>b.toString(16).padStart(2,"0")).join(""):"";
const cors={"access-control-allow-origin":"https://familia-pro-eight.vercel.app","access-control-allow-headers":"authorization, apikey, content-type, x-client-info","access-control-allow-methods":"GET, POST, OPTIONS","cache-control":"no-store","content-type":"application/json"};
const json=(data:Record<string,unknown>,status=200)=>new Response(JSON.stringify({version:VERSION,...data}),{status,headers:cors});
const fail=(error:string,status=400)=>{if(status>=500)console.warn("push-v17:",error);return json({ok:false,error},status)};
const now=()=>new Date().toISOString();
async function send(sb:any,sub:any,payload:any){
 if(!cleanSub({endpoint:sub.endpoint,keys:{p256dh:sub.p256dh,auth:sub.auth}}))return {sent:0,expired:0,failed:1,retry:0};
 try{
  await webpush.sendNotification({endpoint:sub.endpoint,keys:{p256dh:sub.p256dh,auth:sub.auth}},JSON.stringify(payload),{TTL:1800,urgency:"high",timeout:8000});
  return {sent:1,expired:0,failed:0,retry:0};
 }catch(e:any){
  const status=Number(e?.statusCode)||0;
  if(expiredStatus(status)){await sb.from("push_subscriptions").delete().eq("id",sub.id).eq("endpoint",sub.endpoint).eq("updated_at",sub.updated_at);return {sent:0,expired:1,failed:0,retry:0}}
  // A 401/403 may be a VAPID configuration error; do not delete devices.
  return {sent:0,expired:0,failed:1,retry:retryableStatus(status)?1:0};
 }
}
async function dispatch(sb:any,mid:string,token:string){
 if(!UUID.test(mid)||!UUID.test(token))return fail("unauthorized",401);
 const {data:job,error}=await sb.from("family_push_outbox").select("message_id,token,attempts,created_at,lease_until,done_at").eq("message_id",mid).eq("token",token).maybeSingle();
 if(error)return fail("queue_unavailable",503);
 if(!job)return fail("unauthorized",401);
 if(job.done_at||job.attempts>=3||Date.now()-Date.parse(job.created_at)>1800000)return json({ok:true,duplicate:true});
 if(!configured)return fail("vapid_not_configured",503);
 const lease=new Date(Date.now()+110000).toISOString();
 const {data:claim,error:claimErr}=await sb.from("family_push_outbox").update({attempts:job.attempts+1,lease_until:lease}).eq("message_id",mid).eq("token",token).eq("attempts",job.attempts).is("done_at",null).or("lease_until.is.null,lease_until.lt."+now()).select("message_id");
 if(claimErr)return fail("queue_claim_failed",503);
 if(!claim?.length)return json({ok:true,duplicate:true});
 const finish=async(sent:number,result:string,retry=false)=>{
  const changes=retry&&job.attempts<2?{lease_until:null,next_attempt_at:new Date(Date.now()+60000).toISOString(),last_result:result}:{lease_until:null,done_at:now(),sent,last_result:result};
  await sb.from("family_push_outbox").update(changes).eq("message_id",mid).eq("token",token).eq("lease_until",lease);
  if(sent>0)await sb.from("family_messages").update({push_sent_at:now()}).eq("id",mid);
  return json({ok:true,sent,result});
 };
 try{
  const {data:msg,error:e}=await sb.from("family_messages").select("id,family_id,user_id,kind,author_name,body").eq("id",mid).maybeSingle();
  if(e)return await finish(0,"message_query_failed",true);
  if(!msg||!msg.user_id)return await finish(0,"message_gone");
  // Verify sender is still a member, and resolve current recipients, never use client-specified family/user IDs.
  const {data:members,error:merr}=await sb.from("family_members").select("user_id").eq("family_id",msg.family_id);
  if(merr)return await finish(0,"members_query_failed",true);
  if(!members?.some((m:any)=>m.user_id===msg.user_id))return await finish(0,"sender_no_longer_member");
  const ids=[...new Set(members.filter((m:any)=>m.user_id!==msg.user_id).map((m:any)=>m.user_id))];
  if(!ids.length)return await finish(0,"no_recipients");
  const {data:subs,error:se}=await sb.from("push_subscriptions").select("id,endpoint,p256dh,auth,preview,updated_at").in("user_id",ids).not("enabled_at","is",null).eq("vapid_fingerprint",fingerprint).limit(100);
  if(se)return await finish(0,"subscriptions_query_failed",true);
  if(!subs?.length)return await finish(0,"no_enabled_devices");
  const totals={sent:0,expired:0,failed:0,retry:0};
  for(let i=0;i<subs.length;i+=10){
   const results=await Promise.all(subs.slice(i,i+10).map((s:any)=>send(sb,s,notificationFor(msg,s.preview===true))));
   for(const r of results){totals.sent+=r.sent;totals.failed+=r.failed;totals.expired+=r.expired;totals.retry+=r.retry}
  }
  // Retry a total transient failure only; never deliberately resend to devices already accepted.
  return await finish(totals.sent,totals.sent?"accepted:"+totals.sent+"/failed:"+totals.failed:"failed:"+totals.failed+"/expired:"+totals.expired,totals.sent===0&&totals.retry>0);
 }catch{return await finish(0,"dispatch_failed",true)}
}
Deno.serve(async req=>{
 if(req.method==="OPTIONS")return new Response(null,{headers:cors});
 try{
  const actionURL=new URL(req.url).searchParams.get("action");
  let body:any={};
  if(req.method==="POST"){const raw=await req.text();if(raw.length>16000)return fail("request_too_large",413);body=JSON.parse(raw);if(!body||typeof body!=="object")return fail("invalid_request")}
  else if(req.method!=="GET")return fail("method",405);
  const action=body.action||actionURL;
  const key=serviceKey(),url=env("SUPABASE_URL");
  if(!url||!key)return fail("server_configuration",503);
  const sb=createClient(url,String(key),{auth:{persistSession:false,autoRefreshToken:false}});
  if(action==="config"){
   const [queue,members,messages,devices]=await Promise.all([
    sb.from("family_push_outbox").select("message_id",{head:true}).limit(0),
    sb.from("family_members").select("family_id,user_id",{head:true}).limit(0),
    sb.from("family_messages").select("id,family_id,user_id,kind,author_name,body",{head:true}).limit(0),
    sb.from("push_subscriptions").select("id,enabled_at",{head:true}).limit(0)
   ]);
   const registrationReady=!members.error&&!devices.error;
   const queueReady=!queue.error&&!messages.error&&!members.error&&!devices.error;
   if(!queueReady)console.warn("push-v17: readiness",JSON.stringify({queue:queue.error?.code,membership:members.error?.code,messages:messages.error?.code,devices:devices.error?.code}));
   return json({ok:true,configured,queueReady,registrationReady,revision:"20261229.2",publicKey:configured?pub:"",publicKeyFingerprint:fingerprint});
  }
  if(req.method!=="POST")return fail("method",405);
  if(action==="dispatch")return await dispatch(sb,String(body.message_id||""),String(body.token||""));
  const header=req.headers.get("authorization")||"";
  if(!header.startsWith("Bearer "))return fail("unauthorized",401);
  const {data,error}=await sb.auth.getUser(header.slice(7));const user=data?.user;
  if(error||!user)return fail("unauthorized",401);
  const endpoint=String(body.endpoint||body.subscription?.endpoint||"");
  if(action==="unregister"){
   if(!validEndpoint(endpoint))return fail("invalid_endpoint");
   const {error:e}=await sb.from("push_subscriptions").delete().eq("endpoint",endpoint).eq("user_id",user.id);
   return e?fail("unregister_failed",503):json({ok:true});
  }
  if(!configured)return fail("vapid_not_configured",503);
  if(action==="register"){
   const sub=cleanSub(body.subscription);if(!sub)return fail("invalid_subscription");
   // A device opt-in must belong to a currently authenticated member account.
   const {data:member,error:me}=await sb.from("family_members").select("family_id").eq("user_id",user.id).limit(1);
   if(me)return fail("membership_unavailable",503);
   if(!member?.length)return fail("join_family_first",403);
   const {data:existing,error:ex}=await sb.from("push_subscriptions").select("id,user_id,p256dh,auth").eq("endpoint",sub.endpoint).maybeSingle();
   if(ex)return fail("subscription_unavailable",503);
   if(existing&&existing.user_id!==user.id&&(existing.p256dh!==sub.p256dh||existing.auth!==sub.auth))return fail("invalid_subscription",403);
   if(!existing||existing.user_id!==user.id){
    const {count,error:ce}=await sb.from("push_subscriptions").select("id",{head:true,count:"exact"}).eq("user_id",user.id).not("enabled_at","is",null);
    if(ce)return fail("subscription_unavailable",503);
    if((count||0)>=10)return fail("device_limit",429);
   }
   const ts=now();
   const {data:row,error:e}=await sb.from("push_subscriptions").upsert({...sub,user_id:user.id,enabled_at:ts,updated_at:ts,preview:body.preview===true,vapid_fingerprint:fingerprint,user_agent:String(body.user_agent||"").slice(0,300)},{onConflict:"endpoint"}).select("id,user_id,enabled_at").single();
   if(e||row?.user_id!==user.id||!row?.enabled_at)return fail("register_failed",503);
   return json({ok:true,registered:true});
  }
  if(action==="status"||action==="test"){
   if(!validEndpoint(endpoint))return fail("invalid_endpoint");
   const {data:sub,error:e}=await sb.from("push_subscriptions").select("id,endpoint,p256dh,auth,preview,updated_at,last_test_at").eq("endpoint",endpoint).eq("user_id",user.id).not("enabled_at","is",null).eq("vapid_fingerprint",fingerprint).maybeSingle();
   if(e)return fail("subscription_unavailable",503);
   if(action==="status")return json({ok:true,registered:!!sub,preview:sub?.preview===true});
   if(!sub)return fail("no_subscription",404);
   const cutoff=new Date(Date.now()-30000).toISOString();
   const {data:claim,error:te}=await sb.from("push_subscriptions").update({last_test_at:now()}).eq("id",sub.id).eq("user_id",user.id).or("last_test_at.is.null,last_test_at.lt."+cutoff).select("id");
   if(te)return fail("test_unavailable",503);
   if(!claim?.length)return fail("wait_between_tests",429);
   const r=await send(sb,sub,{title:"Família Pro 🔔",body:"Notificação de teste. Você ativou os avisos neste aparelho!",tag:"familia-teste",url:"/?notificacao=1"});
   return r.sent?json({ok:true,accepted:true}):fail(r.expired?"subscription_expired":"push_delivery_failed",503);
  }
  return fail("invalid_action");
 }catch{return fail("request_failed",503)}
});
