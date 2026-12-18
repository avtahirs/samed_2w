import Link from 'next/link'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import { requireCompanyUser } from '@/lib/auth'
import { fmtDate, shortId } from '@/lib/utils'

const moduleLabel:Record<string,string>={market:'Ticaret',service:'Ticaret',rental:'Ticaret',transfer:'Ticaret',mission:'Görev',sample:'Numune'}
export default async function Islemler(){
  const {supabase,profile,companyId}=await requireCompanyUser()

  const {data:rooms}=companyId
    ?await supabase.from('transaction_rooms')
      .select('operation_id,module_code,status,opened_at,closed_at,updated_at')
      .or('owner_company_id.eq.'+companyId+',counterparty_company_id.eq.'+companyId)
      .order('updated_at',{ascending:false})
    :{data:[] as any[]}

  const active=(rooms||[]).filter((r:any)=>r.status==='open')
  const completed=(rooms||[]).filter((r:any)=>r.status==='completed')

  return <main className="wrap">
    <RoleNav role={profile.role}/>
    <section className="platform-hero compact"><div><span className="platform-kicker">WEONDU İŞLEM MERKEZİ</span><h1>Kabul Sonrası İşlemler</h1><p>Yalnız eşleşme veya teklif kabulünden sonra açılan işlem odaları burada görünür. Teklif verme ve karar aşaması Ticaret alanında kalır.</p></div><div className="hero-mini-stats"><span><b>{active.length}</b> Aktif</span><span><b>{completed.length}</b> Tamamlanan</span></div></section>
    <section className="card">
      <div className="section-heading"><span>İCRA</span><h2>Devam Eden İşlemler</h2></div>
      {!active.length&&<p className="muted">Kabul sonrası devam eden işlem yok.</p>}
      <div className="operation-list">{active.map((r:any)=><Link className="operation-row" key={r.operation_id} href={'/islemler/'+r.operation_id}>
        <span className="operation-module">{moduleLabel[r.module_code]||r.module_code}</span>
        <b>{shortId(r.operation_id)}</b>
        <small>Açılış: {fmtDate(r.opened_at)}</small>
        <em><StatusBadge status={r.status}/> →</em>
      </Link>)}</div>
    </section>
    <section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>KAPANIŞ</span><h2>Tamamlanan İşlemler</h2></div>
      {!completed.length&&<p className="muted">Tamamlanan işlem yok.</p>}
      <div className="operation-list">{completed.map((r:any)=><Link className="operation-row" key={r.operation_id} href={'/islemler/'+r.operation_id}>
        <span className="operation-module">{moduleLabel[r.module_code]||r.module_code}</span>
        <b>{shortId(r.operation_id)}</b>
        <small>{fmtDate(r.closed_at||r.updated_at)}</small>
        <em><StatusBadge status={r.status}/> →</em>
      </Link>)}</div>
    </section>
  </main>
}
