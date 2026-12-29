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
