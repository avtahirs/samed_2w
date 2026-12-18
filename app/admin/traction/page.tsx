import RoleNav from '@/components/RoleNav'
import { requirePlatformAdmin } from '@/lib/platform-admin'

export default async function Traction(){
  const {supabase}=await requirePlatformAdmin('dashboard.view')
  const [
    {count:users},{count:companies},{count:providers},{count:verifiedProviders},
    {count:serviceOpen},{count:rentalOpen},{count:marketActive},{count:marketMatched},
    {count:transferPublished},{count:marketResponses},{count:quotes},{count:rentalOffers}
  ]=await Promise.all([
    supabase.from('profiles').select('*',{count:'exact',head:true}),
    supabase.from('companies').select('*',{count:'exact',head:true}),
    supabase.from('service_providers').select('*',{count:'exact',head:true}),
    supabase.from('service_providers').select('*',{count:'exact',head:true}).eq('verification_status','verified'),
    supabase.from('repair_requests').select('*',{count:'exact',head:true}).in('status',['open','quotes_received']),
    supabase.from('rental_requests').select('*',{count:'exact',head:true}).in('status',['open','offered']),
    supabase.from('market_posts').select('*',{count:'exact',head:true}).eq('status','active'),
    supabase.from('market_posts').select('*',{count:'exact',head:true}).eq('status','matched'),
    supabase.from('transfer_listings').select('*',{count:'exact',head:true}).eq('status','published'),
    supabase.from('market_responses').select('*',{count:'exact',head:true}),
    supabase.from('quotes').select('*',{count:'exact',head:true}),
    supabase.from('rental_offers').select('*',{count:'exact',head:true})
  ])
  const totalDemand=(serviceOpen||0)+(rentalOpen||0)+(marketActive||0)
  const totalResponses=(marketResponses||0)+(quotes||0)+(rentalOffers||0)
  return <main className="wrap">
    <RoleNav role="admin"/>
    <div className="pagehead"><div><div className="eyebrow">Faz 1 · Yatırımcı Kanıtı</div><h1>Çekiş Panosu</h1><p className="muted">Gelir yerine pazar likiditesi, arz-talep ve işlem davranışını izler.</p></div></div>
    <section className="kpis">
      <div className="card kpi"><span className="eyebrow">Kullanıcı</span><strong>{users||0}</strong><small>Toplam hesap</small></div>
      <div className="card kpi"><span className="eyebrow">İşletme</span><strong>{companies||0}</strong><small>Firma profili</small></div>
      <div className="card kpi"><span className="eyebrow">Servis</span><strong>{verifiedProviders||0}/{providers||0}</strong><small>Doğrulanmış / toplam</small></div>
      <div className="card kpi"><span className="eyebrow">Aktif Talep</span><strong>{totalDemand}</strong><small>Servis + Kirala + Fırsatlar</small></div>
      <div className="card kpi"><span className="eyebrow">Yanıt / Teklif</span><strong>{totalResponses}</strong><small>Toplam ticari karşılık</small></div>
      <div className="card kpi"><span className="eyebrow">Fırsat</span><strong>{marketActive||0}</strong><small>Aktif ürün/hizmet kaydı</small></div>
      <div className="card kpi"><span className="eyebrow">Eşleşen</span><strong>{marketMatched||0}</strong><small>Kabul edilmiş fırsat</small></div>
      <div className="card kpi"><span className="eyebrow">Devir</span><strong>{transferPublished||0}</strong><small>Yayındaki kayıt</small></div>
    </section>
    <section className="card" style={{marginTop:18}}>
      <h2>Faz 1 ölçütü</h2>
      <p className="muted">Öncelik ücret değil: gerçek talep, gerçek arz, nitelikli karşılık, eşleşme ve tekrar kullanımdır. Bu pano yatırımcıya gösterilecek çekiş kanıtının canlı temelidir.</p>
    </section>
  </main>
}
