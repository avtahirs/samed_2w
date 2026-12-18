import Link from 'next/link'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import {requireCompanyUser} from '@/lib/auth'
import {fmtDate} from '@/lib/utils'
import IdentityName from '@/components/IdentityName'

export default async function ConnectCenter(){
  const {supabase,profile}=await requireCompanyUser()
  const {data:rows,error}=await supabase.rpc('my_connect_sessions')
  if(error)throw error
  const sessions=(rows||[]) as any[]
  const sessionIds=sessions.map((x:any)=>x.id)
  const {data:identityMediaRows}=sessionIds.length
    ?await supabase.rpc('connect_identity_media',{p_sessions:sessionIds})
    :{data:[] as any[]}
  const identityMedia=new Map<string,string>(((identityMediaRows||[]) as any[]).filter(x=>x.counterparty_logo_path).map(x=>[
    x.session_id,
    supabase.storage.from('profile-media').getPublicUrl(x.counterparty_logo_path).data.publicUrl
  ]))
  const incoming=sessions.filter(x=>x.direction==='incoming'&&x.status==='requested')
  const accepted=sessions.filter(x=>x.status==='accepted')
  const closed=sessions.filter(x=>['declined','cancelled','completed'].includes(x.status))
  return <main className="wrap connect-center">
    <RoleNav role={profile.role}/>
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU CONNECT</span><h1>İş Bağlantılı Görüşmeler</h1><p>Connect, fırsat veya işlem bağlamında görüşme planlar; bağımsız mesajlaşma ağı oluşturmaz.</p></div>
      <div className="hero-mini-stats"><span><b>{incoming.length}</b> Yanıt Bekleyen</span><span><b>{accepted.length}</b> Planlanan</span></div>
    </section>

    <section className="card">
      <div className="section-heading"><span>YANIT BEKLEYEN</span><h2>Gelen Görüşme Talepleri</h2></div>
      {!incoming.length&&<p className="muted">Yanıt bekleyen Connect talebi yok.</p>}
      <div className="operation-list">{incoming.map((x:any)=><Link className="operation-row" key={x.id} href={'/connect/'+x.id}>
        <span className="operation-module">CONNECT</span><b>{x.context_title}</b><small><IdentityName name={x.counterparty_label} imageUrl={identityMedia.get(x.id)} kind="company" className="compact"/> · {fmtDate(x.requested_start)} · {x.duration_minutes} dk</small><em>Yanıtla →</em>
      </Link>)}</div>
    </section>

    <section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>PLANLANAN</span><h2>Yaklaşan Görüşmeler</h2></div>
      {!accepted.length&&<p className="muted">Planlanmış Connect görüşmesi yok.</p>}
      <div className="operation-list">{accepted.map((x:any)=><Link className="operation-row" key={x.id} href={'/connect/'+x.id}>
        <span className="operation-module">CONNECT</span><b>{x.context_title}</b><small><IdentityName name={x.counterparty_label} imageUrl={identityMedia.get(x.id)} kind="company" className="compact"/> · {fmtDate(x.scheduled_start||x.requested_start)} · {x.duration_minutes} dk</small><em><StatusBadge status={x.status}/> →</em>
      </Link>)}</div>
    </section>

    <section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>GEÇMİŞ</span><h2>Tamamlanan / Kapanan</h2></div>
      {!closed.length&&<p className="muted">Kapanmış Connect kaydı yok.</p>}
      <div className="operation-list">{closed.map((x:any)=><Link className="operation-row" key={x.id} href={'/connect/'+x.id}>
        <span className="operation-module">CONNECT</span><b>{x.context_title}</b><small><IdentityName name={x.counterparty_label} imageUrl={identityMedia.get(x.id)} kind="company" className="compact"/> · {fmtDate(x.updated_at)}</small><em><StatusBadge status={x.status}/> →</em>
      </Link>)}</div>
    </section>
  </main>
}
