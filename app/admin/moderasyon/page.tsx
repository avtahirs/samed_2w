import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {adminReviewModerationEvent} from '@/app/actions/moderation'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const categoryLabel:Record<string,string>={
  profanity:'Küfür',insult:'Hakaret',threat:'Tehdit',violence:'Şiddet',
  hate:'Nefret söylemi',sexual_harassment:'Cinsel taciz',restriction:'Kısıtlama'
}
const decisionLabel:Record<string,string>={
  revise:'Düzeltme istendi',block:'Engellendi',review:'İnceleme',restricted:'Kısıtlı'
}

export default async function ModerationAdmin(){
  const {supabase,can}=await requirePlatformAdmin('moderation.view')
  const canManage=can('moderation.manage')
  const [
    {data:day},{data:month},{data:events},{data:states},{data:reports},{data:profiles}
  ]=await Promise.all([
    supabase.rpc('admin_moderation_snapshot',{p_period:'day'}),
    supabase.rpc('admin_moderation_snapshot',{p_period:'month'}),
    supabase.from('moderation_events').select('*').order('created_at',{ascending:false}).limit(250),
    supabase.from('moderation_user_state').select('*').order('updated_at',{ascending:false}).limit(250),
    supabase.from('moderation_reports').select('*').order('created_at',{ascending:false}).limit(250),
    supabase.from('profiles').select('id,full_name,role,is_active').limit(1000)
  ])
  const person=new Map((profiles||[]).map((x:any)=>[x.id,x]))
  const d=(day as any)||{}
  const m=(month as any)||{}
  const restricted=(states||[]).filter((x:any)=>x.restricted_until&&new Date(x.restricted_until)>new Date())

  return <main className="wrap admin-command-center">
    <RoleNav role="admin"/>
    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">WEONDU ADMIN · MODERASYON & GÜVENLİK</span>
        <h1>İş iletişiminde sıfır toleranslı güvenlik katmanı.</h1>
        <p>Küfür, hakaret, tehdit, şiddet, nefret söylemi ve ağır taciz; Akış, yorum, mesaj, Ticaret, Work ve işlem alanlarında merkezi olarak denetlenir.</p>
      </div>
      <div className="hero-mini-stats">
        <span><b>{m.events||0}</b> Aylık Olay</span>
        <span><b>{restricted.length}</b> Aktif Kısıtlama</span>
      </div>
    </section>

    <section className="admin-report-period-grid">
      <article className="card admin-report-period">
        <div className="section-heading"><span>BUGÜN</span><h2>Moderasyon Özeti</h2></div>
        <div className="admin-report-kpis">
          <div><span>Olay</span><b>{d.events||0}</b></div>
          <div><span>Engellenen</span><b>{d.blocked||0}</b></div>
          <div><span>Düzeltme</span><b>{d.revise||0}</b></div>
          <div><span>İnceleme</span><b>{d.review||0}</b></div>
          <div><span>Kısıtlı kullanıcı</span><b>{d.restricted_users||0}</b></div>
          <div><span>Açık rapor</span><b>{d.open_reports||0}</b></div>
        </div>
      </article>
      <article className="card admin-report-period">
        <div className="section-heading"><span>BU AY</span><h2>İhlal Dağılımı</h2></div>
        <div className="admin-report-kpis">
          {(m.by_category||[]).map((x:any)=><div key={x.category}><span>{categoryLabel[x.category]||x.category}</span><b>{x.count}</b></div>)}
          {!(m.by_category||[]).length&&<div><span>İhlal</span><b>0</b></div>}
        </div>
      </article>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>OLAYLAR</span><h2>Son Moderasyon Kararları</h2></div>
      {!(events||[]).length?<p className="muted">Henüz moderasyon olayı yok.</p>:<div className="operation-list">{(events||[]).map((e:any)=>{
        const p=person.get(e.user_id) as any
        return <div className="operation-row" key={e.id}>
          <span className="operation-module">{categoryLabel[e.category]||e.category}</span>
          <div><b><IdentityNameServer name={p?.full_name||'Kullanıcı'} entityType="user" entityId={e.user_id} className="compact"/></b><small>{e.surface} · {decisionLabel[e.decision]||e.decision} · önem {e.severity}/100</small><p style={{margin:'6px 0 0'}}>{e.excerpt||'—'}</p></div>
          <small>{fmtDate(e.created_at)} · {e.status}</small>
          {canManage&&e.status==='open'&&<div className="actions">
            <ActionForm action={adminReviewModerationEvent}><input type="hidden" name="event_id" value={e.id}/><input type="hidden" name="decision" value="uphold"/><input type="hidden" name="note" value="WEONDU iletişim standardı kapsamında onaylandı."/><button className="btn navy">Kararı Onayla</button></ActionForm>
            <ActionForm action={adminReviewModerationEvent}><input type="hidden" name="event_id" value={e.id}/><input type="hidden" name="decision" value="dismiss"/><input type="hidden" name="note" value="Bağlam incelemesi sonucunda ihlal sayılmadı."/><button className="btn ghost">Yanlış Pozitif</button></ActionForm>
          </div>}
        </div>
      })}</div>}
    </section>

    <section className="grid2" style={{marginTop:16}}>
      <div className="card">
        <div className="section-heading"><span>KISITLAMALAR</span><h2>Kullanıcı Durumu</h2></div>
        {!restricted.length?<p className="muted">Aktif yazılı iletişim kısıtlaması yok.</p>:<div className="operation-list">{restricted.map((s:any)=>{
          const p=person.get(s.user_id) as any
          return <div className="operation-row" key={s.user_id}><b><IdentityNameServer name={p?.full_name||s.user_id} entityType="user" entityId={s.user_id} className="compact"/></b><small>30 gün: {s.violations_30d} ihlal · toplam {s.total_violations}</small><em>{fmtDate(s.restricted_until)}</em></div>
        })}</div>}
      </div>
      <div className="card">
        <div className="section-heading"><span>KULLANICI RAPORLARI</span><h2>Açık Bildirimler</h2></div>
        {!(reports||[]).length?<p className="muted">Henüz kullanıcı raporu yok.</p>:<div className="operation-list">{(reports||[]).filter((x:any)=>['open','reviewing'].includes(x.status)).slice(0,100).map((r:any)=>{
          const p=person.get(r.reporter_user_id) as any
          return <div className="operation-row" key={r.id}><span className="operation-module">{r.reason}</span><div><b><IdentityNameServer name={p?.full_name||'Kullanıcı'} entityType="user" entityId={r.reporter_user_id} className="compact"/></b><small>{r.target_type} · {r.details||'Açıklama yok'}</small></div><em>{fmtDate(r.created_at)}</em></div>
        })}</div>}
      </div>
    </section>
  </main>
}
