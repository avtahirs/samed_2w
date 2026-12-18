import Link from 'next/link'
import {notFound} from 'next/navigation'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import {ConnectManageForm,ConnectRespondForm} from '@/components/ConnectForms'
import {requireCompanyUser} from '@/lib/auth'
import {fmtDate} from '@/lib/utils'
import IdentityName from '@/components/IdentityName'

export default async function ConnectDetail({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const {supabase,profile}=await requireCompanyUser()
  const {data,error}=await supabase.rpc('connect_session_detail',{p_session:id})
  if(error)throw error
  const s=(data as any[])?.[0]
  if(!s)notFound()
  const {data:identityMediaRows}=await supabase.rpc('connect_identity_media',{p_sessions:[id]})
  const identityMedia=(identityMediaRows as any[])?.[0]||null
  const counterpartyLogoUrl=identityMedia?.counterparty_logo_path
    ?supabase.storage.from('profile-media').getPublicUrl(identityMedia.counterparty_logo_path).data.publicUrl
    :null
  const requesterPhotoUrl=identityMedia?.requester_image_path
    ?supabase.storage.from('profile-media').getPublicUrl(identityMedia.requester_image_path).data.publicUrl
    :null
  return <main className="wrap connect-detail">
    <RoleNav role={profile.role}/>
    <div className="discover-back"><Link href="/connect">← Connect merkezine dön</Link></div>
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU CONNECT</span><h1>{s.context_title}</h1><p><IdentityName name={s.counterparty_label} imageUrl={counterpartyLogoUrl} kind="company" className="compact"/> · {s.context_type==='transaction_room'?'İşlem bağlantılı':'Fırsat bağlantılı'} görüşme</p></div>
      <StatusBadge status={s.status}/>
    </section>

    <section className="card connect-summary-card">
      <div className="connect-summary-grid">
        <div><span>Talep Eden</span><b><IdentityName name={s.requester_name||'Yetkili kullanıcı'} imageUrl={requesterPhotoUrl} kind="person" className="compact"/></b></div>
        <div><span>Önerilen Zaman</span><b>{fmtDate(s.requested_start)}</b></div>
        <div><span>Kesin Zaman</span><b>{s.scheduled_start?fmtDate(s.scheduled_start):'Henüz belirlenmedi'}</b></div>
        <div><span>Süre</span><b>{s.duration_minutes} dakika</b></div>
      </div>
      {s.agenda&&<div className="connect-agenda"><b>Gündem</b><p>{s.agenda}</p></div>}
      {s.response_note&&<div className="notice"><b>Yanıt notu:</b> {s.response_note}</div>}
      <div className="actions"><Link className="btn secondary" href={s.context_href}>Bağlı Kaydı Aç</Link>{s.status==='accepted'&&s.meeting_url&&<a className="btn gold" href={s.meeting_url} target="_blank" rel="noreferrer">Görüşmeye Katıl</a>}</div>
    </section>

    {s.can_respond&&<section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>YANIT</span><h2>Görüşme Talebini Sonuçlandır</h2></div>
      <ConnectRespondForm sessionId={s.id} requestedStart={s.requested_start} duration={s.duration_minutes}/>
    </section>}

    {s.status==='accepted'&&s.can_manage&&<section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>YÖNETİM</span><h2>Planlanan Görüşme</h2></div>
      <ConnectManageForm sessionId={s.id} scheduledStart={s.scheduled_start} duration={s.duration_minutes} meetingUrl={s.meeting_url}/>
    </section>}

    {['declined','cancelled','completed'].includes(s.status)&&<section className="card" style={{marginTop:18}}>
      <div className="okbox">Bu Connect kaydı kapanmıştır. Görüşme içeriği sohbet geçmişine dönüştürülmez; yalnız bağlam, zamanlama ve sonuç kaydı korunur.</div>
    </section>}
  </main>
}
