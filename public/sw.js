const CACHE='weondu-public-shell-v3';
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(['/']))));
self.addEventListener('activate',e=>e.waitUntil((async()=>{for(const k of await caches.keys())if(k.startsWith('weondu-')&&k!==CACHE)await caches.delete(k);await self.clients.claim()})()));
// Authenticated HTML, API responses, RSC payloads and signed documents are NEVER cached.
self.addEventListener('fetch',e=>{
 if(e.request.method!=='GET'||e.request.mode!=='navigate')return;
 e.respondWith(fetch(e.request).catch(async()=>{
   const u=new URL(e.request.url);
   if(u.origin===self.location.origin&&u.pathname==='/')return (await caches.match('/'))||new Response('Çevrimdışı',{status:503});
   return new Response('<!doctype html><html lang="tr"><meta charset="utf-8"><title>Çevrimdışı</title><p>Bu ekran internet bağlantısı gerektirir. Bağlantı sağlandığında sayfayı yenileyin.</p></html>',{status:503,headers:{'Content-Type':'text/html; charset=utf-8'}})
 }));
});
