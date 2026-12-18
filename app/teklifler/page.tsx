import Link from 'next/link'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import { requireCompanyUser } from '@/lib/auth'
import { fmtDate } from '@/lib/utils'

const kindLabel:Record<string,string>={goods_demand:'Ürün Talebi',goods_supply:'Ürün Sunumu',service_demand:'Hizmet Talebi',service_supply:'Hizmet Sunumu'}

export default async function Teklifler(){
  const {supabase,profile,companyId}=await requireCompanyUser()
  const {data:market}=companyId?await supabase.from('market_responses').select('*,market_posts(title,kind,city,status),market_bafo_requests(deadline,status)').eq('company_id',companyId).order('created_at',{ascending:false}):{data:[]}
  const total=market?.length||0
  return <main className="wrap">
    <RoleNav role={profile.role}/>
    <section className="platform-hero compact"><div><span className="platform-kicker">WEONDU TEKLİFLER</span><h1>Teklif ve Yanıt Merkezi</h1><p>Verdiğiniz ticari karşılıkları, fiyat tekliflerini ve durumlarını tek ekranda izleyin.</p></div><strong className="hero-number">{total}</strong></section>

    <section className="card">
      <div className="section-heading inline"><div><span>ÜRÜN & HİZMET</span><h2>Fırsat Yanıtları</h2></div><Link href="/kesfet">Yeni Fırsat Bul →</Link></div>
      {!market?.length&&<p className="muted">Henüz ürün veya hizmet fırsatına yanıt vermediniz.</p>}
      {!!market?.length&&<table className="table"><thead><tr><th>Fırsat</th><th>Tür</th><th>Şehir</th><th>Yanıt</th><th>BAFO</th><th>Durum</th><th>Tarih</th></tr></thead><tbody>{market.map((r:any)=><tr key={r.id}><td><Link href={'/firsatlar/'+r.post_id}><b>{r.market_posts?.title}</b></Link></td><td>{kindLabel[r.market_posts?.kind]||r.market_posts?.kind}</td><td>{r.market_posts?.city}</td><td>{r.response_kind==='offer'?new Intl.NumberFormat('tr-TR').format(Number(r.amount||0))+' '+(r.currency==='TRY'?'TL':r.currency):'İlgileniyorum'}</td><td>{(()=>{const b=Array.isArray(r.market_bafo_requests)?r.market_bafo_requests[0]:r.market_bafo_requests;return b?<span className="badge">{b.status==='requested'?'BAFO İstendi':b.status==='submitted'?'BAFO Gönderildi':b.status}</span>:'—'})()}</td><td><StatusBadge status={r.status}/></td><td>{fmtDate(r.created_at)}</td></tr>)}</tbody></table>}
    </section>

  </main>
}
