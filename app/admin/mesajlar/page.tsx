import Link from 'next/link'
import RoleNav from '@/components/RoleNav'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityName from '@/components/IdentityName'

export default async function AdminMessageCenter(){
  const {supabase}=await requirePlatformAdmin('messages.view')
  const [{data:threads},{data:profiles},{data:companies}]=await Promise.all([
    supabase.from('admin_message_threads').select('*').order('updated_at',{ascending:false}).limit(250),
    supabase.from('profiles').select('id,full_name,role,is_active'),
    supabase.from('companies').select('id,name')
  ])
  const userIds=[...new Set((threads||[]).map((x:any)=>x.opened_by).filter(Boolean))]
  const companyIds=[...new Set((threads||[]).map((x:any)=>x.company_id).filter(Boolean))]
  const {data:mediaRows}=await supabase.rpc('public_identity_media_batch',{p_user_ids:userIds,p_company_ids:companyIds})
  const person=new Map((profiles||[]).map((x:any)=>[x.id,x]))
  const company=new Map((companies||[]).map((x:any)=>[x.id,x]))
  const media=new Map<string,string>(((mediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.entity_type+':'+x.entity_id,
    supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
  ]))
  const unread=(threads||[]).filter((t:any)=>t.last_user_message_at&&(!t.last_admin_read_at||new Date(t.last_user_message_at)>new Date(t.last_admin_read_at))).length

  return <main className="wrap admin-message-page">
    <RoleNav role="admin"/>
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU ADMIN · MESAJ MERKEZİ</span><h1>Kişi ve Şirket Mesajları</h1><p>Kullanıcıların ve şirket yetkililerinin doğrudan yönetime gönderdiği mesajları tek kuyrukta yönetin.</p></div>
      <div className="hero-mini-stats"><span><b>{unread}</b> Okunmamış</span><span><b>{(threads||[]).filter((x:any)=>x.status==='open').length}</b> Açık Görüşme</span></div>
    </section>

    <section className="card">
      {!threads?.length?<p className="muted">Henüz yönetim mesajı yok.</p>:<div className="admin-message-thread-list">{threads.map((t:any)=>{
        const p=person.get(t.opened_by) as any
        const isUnread=t.last_user_message_at&&(!t.last_admin_read_at||new Date(t.last_user_message_at)>new Date(t.last_admin_read_at))
        return <Link href={'/admin/mesajlar/'+t.id} className="admin-message-thread-card" key={t.id}>
          <div className="admin-message-thread-head"><b>{t.subject}</b>{isUnread&&<span className="badge warn">Yeni</span>}<span className={'badge '+(t.status==='closed'?'':'ok')}>{t.status==='closed'?'Kapalı':'Açık'}</span></div>
          <p><IdentityName name={p?.full_name||'Kullanıcı'} imageUrl={media.get('user:'+t.opened_by)} kind="person" className="compact"/>{t.company_id&&<> · <IdentityName name={company.get(t.company_id)?.name||'Şirket'} imageUrl={media.get('company:'+t.company_id)} kind="company" className="compact"/></>}</p>
          <small>{p?.role||'user'} · {fmtDate(t.updated_at)}</small>
        </Link>
      })}</div>}
    </section>
  </main>
}
