import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {adminUpdateCase} from '@/app/actions/core'
import {adminResolveTransactionCase} from '@/app/actions/transaction-room'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate,shortId} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function Cases(){
  const {supabase,can}=await requirePlatformAdmin('approvals.view')
  const canManage=can('approvals.manage')
  const [{data:legacy},{data:transactionCases}]=await Promise.all([
    supabase.from('support_cases').select('*').order('created_at',{ascending:false}),
    supabase.from('transaction_cases')
      .select('*,companies:opened_company_id(id,name),transaction_case_events(*)')
      .order('created_at',{ascending:false})
  ])

  return <main className={"wrap "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU GÜVEN OPERASYONU</span><h1>Uyuşmazlık ve Garanti Merkezi</h1><p>İşlem bazlı kalite, teslim, ödeme, teknik uygunluk ve garanti dosyalarını ortak olay iziyle yönetin.</p></div>
      <div className="hero-mini-stats"><span><b>{(transactionCases||[]).filter((c:any)=>!['resolved','closed'].includes(c.status)).length}</b> Açık</span><span><b>{(transactionCases||[]).filter((c:any)=>['resolved','closed'].includes(c.status)).length}</b> Çözülen</span></div>
    </section>

    <section className="card">
      <div className="section-heading"><span>İŞLEM DOSYALARI</span><h2>Yeni Uyuşmazlık / Garanti Kayıtları</h2></div>
      {!transactionCases?.length&&<p className="muted">Henüz işlem bazlı uyuşmazlık dosyası yok.</p>}
      {(transactionCases||[]).map((c:any)=><div className="admin-case-card" key={c.id}>
        <div className="section-heading inline"><div><span>{c.case_type}</span><h3><IdentityNameServer name={c.companies?.name||'Firma'} entityType="company" entityId={c.companies?.id||c.opened_company_id} className="compact"/> · {shortId(c.operation_id)}</h3></div><span className="badge">{c.status}</span></div>
        <p><b>Talep edilen çözüm:</b> {c.requested_resolution}</p>
        <p>{c.description}</p>
        <div className="case-timeline">{(c.transaction_case_events||[]).sort((a:any,b:any)=>new Date(a.created_at).getTime()-new Date(b.created_at).getTime()).map((e:any)=><div className="case-event" key={e.id}><b>{e.event_type}</b><span>{e.body}</span><small>{fmtDate(e.created_at)}</small></div>)}</div>
        {canManage&&<ActionForm className="form" action={adminResolveTransactionCase}>
          <input type="hidden" name="case_id" value={c.id}/>
          <div className="grid2">
            <label>Durum<select name="status" defaultValue={c.status==='open'||c.status==='waiting_counterparty'?'under_review':c.status}><option value="under_review">İnceleniyor</option><option value="resolved">Çözüldü</option><option value="closed">Kapandı</option></select></label>
            <label>Yönetim kararı / çözüm<input name="resolution" defaultValue={c.admin_resolution||''} required placeholder="İnceleme sonucu ve çözüm gerekçesi"/></label>
          </div>
          <button className="btn gold">Dosyayı Güncelle</button>
        </ActionForm>}
      </div>)}
    </section>

    <section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>ESKİ SERVİS KAYITLARI</span><h2>Legacy Destek Vakaları</h2></div>
      {!legacy?.length&&<p className="muted">Eski servis vaka kaydı yok.</p>}
      {!!legacy?.length&&<table className="table"><thead><tr><th>Talep</th><th>Konu</th><th>Durum</th><th>Öncelik</th><th>Tarih</th><th>İşlem</th></tr></thead><tbody>{legacy.map((c:any)=><tr key={c.id}><td>{shortId(c.request_id)}</td><td>{c.subject}<p>{c.description}</p></td><td>{c.status}</td><td>{c.priority}</td><td>{fmtDate(c.created_at)}</td><td>{canManage?<ActionForm action={adminUpdateCase}><input type="hidden" name="case_id" value={c.id}/><select name="status" defaultValue={c.status}><option value="open">Açık</option><option value="investigating">İnceleniyor</option><option value="waiting_party">Taraf Bekleniyor</option><option value="resolved">Çözüldü</option><option value="closed">Kapandı</option></select><input name="resolution" placeholder="Çözüm notu" defaultValue={c.resolution||''}/><button className="btn ghost">Kaydet</button></ActionForm>:<span className="muted">Salt okunur</span>}</td></tr>)}</tbody></table>}
    </section>
  </main>
}
