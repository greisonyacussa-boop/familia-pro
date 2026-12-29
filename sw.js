// Família Pro PWA — cache apenas da casca pública e Web Push.
const CACHE = "familia-pro-push17r2";
const SHELL = ["/", "/index.html", "/config.js?v=20261229-push17r2", "/manifest.webmanifest", "/icon.svg"];
const SHELL_PATHS = new Set(["/","/index.html","/config.js","/manifest.webmanifest","/icon.svg","/icon-192.png","/icon-512.png"]);
const OPEN_URL = "/?notificacao=1";
self.addEventListener("install", e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL.map(url=>new Request(url,{cache:"reload"})))).then(() => self.skipWaiting()));
});
self.addEventListener("activate", e => {
  e.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k=>k.startsWith("familia-pro-") && k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim()));
});
self.addEventListener("fetch", e => {
  const u=new URL(e.request.url);
  if(e.request.method!=="GET" || u.origin!==self.location.origin || !SHELL_PATHS.has(u.pathname))return;
  const navigation=e.request.mode==="navigate";
  e.respondWith((async()=>{
    const cache=await caches.open(CACHE), key=navigation?"/index.html":e.request;
    try{
      const res=await fetch(e.request,{cache:"no-store"});
      if(res.ok && (navigation || !u.search || u.pathname==="/config.js"))await cache.put(key,res.clone());
      return res;
    }catch{
      return (await cache.match(key)) || Response.error();
    }
  })());
});
self.addEventListener("push",e=>{
  let p={};try{p=e.data?.json()||{};}catch{}
  const title=String(p.title||"Família Pro").slice(0,100);
  const body=String(p.body||"Você tem um novo alerta. Abra o Família Pro.").slice(0,240);
  e.waitUntil(self.registration.showNotification(title,{
    body,icon:"/icon-192.png",badge:"/icon-192.png",tag:String(p.tag||"familia-alerta").slice(0,100),
    data:{url:OPEN_URL}
  }));
});
self.addEventListener("notificationclick",e=>{
  e.notification.close();
  e.waitUntil((async()=>{
    const windows=await self.clients.matchAll({type:"window",includeUncontrolled:true});
    const existing=windows.find(c=>new URL(c.url).origin===self.location.origin);
    if(existing){await existing.focus();existing.postMessage({type:"family-push-open"});return;}
    await self.clients.openWindow(OPEN_URL);
  })());
});
