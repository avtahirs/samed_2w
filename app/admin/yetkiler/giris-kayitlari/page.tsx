import Link from 'next/link'
import RoleNav from '@/components/RoleNav'
import {requirePlatformOwnerUnlocked} from '@/lib/platform-admin'
import {fmtDate,shortId} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function AdminActivityPage(){
  const {supabase}=await requirePlatformOwnerUnlocked()
  const [{data:sessions},{data:audit}]=await Promise.all([
    supabase.from('platform_admin_access_sessions').select('*').order('entered_at',{ascending:false}).limit(500),
    supabase.from('audit_logs').select('id,actor_id,action,entity_type,entity_id,metadata,created_at').order('created_at',{ascending:false}).limit(1000)
  ])
  const ids=[...new Set([...(sessions||[]).map((x:any)=>x.user_id),...(audit||[]).map((x:any)=>x.actor_id).filter(Boolean)])]
  const {data:people}=ids.length?await supabase.from('profiles').select('id,full_name,role,job_title').in('id',ids):{data:[] as any[]}
  const names=new Map((people||[]).map((x:any)=>[x.id,x.full_name||x.id]))

  return <main className="wrap">
    <RoleNav role="admin"/>
    <div className="pagehead"><div><div className="eyebrow">PLATFORM SAHİBİ</div><h1>Yönetim Giriş ve İşlem Kayıtları</h1><p className="muted">Yalnız platform sahibinin görebildiği yönetici girişleri ve audit hareketleri.</p></div><Link className="btn gold" href="/admin/yetkiler/giris-kayitlari/export">CSV Çıktı Al</Link></div>

    <section className="card">
      <h2>Yönetim Paneline Girişler</h2>
      <table className="table"><thead><tr><th>Zaman</th><th>Kişi</th><th>Giriş</th><th>Oturum</th></tr></thead><tbody>
        {(sessions||[]).map((x:any)=><tr key={x.id}><td>{fmtDate(x.entered_at)}</td><td><IdentityNameServer name={names.get(x.user_id)||x.user_id} entityType="user" entityId={x.user_id} className="compact"/></td><td>{x.entry_mode}</td><td>{x.session_id.slice(0,12)}…</td></tr>)}
      </tbody></table>
      {!sessions?.length&&<p className="muted">Henüz yönetim paneli giriş kaydı yok.</p>}
    </section>

    <section className="card" style={{marginTop:16}}>
      <h2>Yönetim İşlem İzleri</h2>
      <table className="table"><thead><tr><th>Zaman</th><th>Kişi</th><th>İşlem</th><th>Kayıt Türü</th><th>ID</th></tr></thead><tbody>
        {(audit||[]).map((x:any)=><tr key={x.id}><td>{fmtDate(x.created_at)}</td><td>{x.actor_id?<IdentityNameServer name={names.get(x.actor_id)||x.actor_id} entityType="user" entityId={x.actor_id} className="compact"/>:'Sistem'}</td><td>{x.action}</td><td>{x.entity_type}</td><td>{x.entity_id?shortId(x.entity_id):'—'}</td></tr>)}
      </tbody></table>
    </section>
  </main>
}
