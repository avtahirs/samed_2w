import ActionForm from '@/components/ActionForm'
import Link from 'next/link'
import { markNotificationRead } from '@/app/actions/core'
import { requireUser } from '@/lib/auth'
import { fmtDate } from '@/lib/utils'

export default async function Notifications(){
  const {supabase,profile,user}=await requireUser()
  const {data:rows}=await supabase.from('notifications').select('*').eq('user_id',user.id).order('created_at',{ascending:false}).limit(100)
  return <main className="wrap">
    <div className="pagehead">
      <div><div className="eyebrow">Sistem Uyarıları</div><h1>Bildirimler</h1><p className="muted">Yeni fırsat eşleşmesi, teklif, durum değişikliği, uyuşmazlık ve diğer sistem olayları burada bildirilir. İş bağlantılı görüşmeler Connect'te; WEONDU yönetimiyle yazışmalar Yönetime Mesaj alanındadır.</p></div>
    </div>
    <div className="card">
      {!rows?.length&&<p className="muted">Henüz bildirim yok.</p>}
      {rows?.map((n:any)=><div key={n.id} style={{padding:'12px 0',borderBottom:'1px solid #eee'}}>
        <b>{n.title}</b>{!n.read_at&&<span className="badge warn" style={{marginLeft:8}}>Yeni</span>}
        <p>{n.body}</p>
        {n.entity_type==='repair_request'&&n.entity_id&&<Link className="btn secondary" href={'/islemler/'+n.entity_id}>İşlemi İncele</Link>}
        {n.entity_type==='rental_request'&&n.entity_id&&<Link className="btn secondary" href={'/islemler/'+n.entity_id}>İşlemi İncele</Link>}
        {n.entity_type==='market_post'&&n.entity_id&&<Link className="btn secondary" href={'/firsatlar/'+n.entity_id}>Fırsatı İncele</Link>}
        {n.entity_type==='transfer_listing'&&n.entity_id&&<Link className="btn secondary" href={'/islemler/'+n.entity_id}>İşlemi İncele</Link>}
        {n.entity_type==='transaction_room'&&n.entity_id&&<Link className="btn secondary" href={'/islemler/'+n.entity_id}>İşlem Odasını Aç</Link>}
        {n.entity_type==='company_invite'&&n.entity_id&&<Link className="btn secondary" href="/onboarding">Şirket Davetini Aç</Link>}
        {n.entity_type==='admin_message_thread'&&n.entity_id&&<Link className="btn secondary" href={(profile.role==='admin'?'/admin/mesajlar/':'/admin-mesajlari/')+n.entity_id}>Mesajı Aç</Link>}
        {n.entity_type==='content_post'&&n.entity_id&&<Link className="btn secondary" href={'/akis/'+n.entity_id}>Gönderiyi Aç</Link>}
        <small className="muted">{fmtDate(n.created_at)}</small>
        {!n.read_at&&<ActionForm action={markNotificationRead}><input type="hidden" name="id" value={n.id}/><button className="btn secondary">Okundu Olarak İşaretle</button></ActionForm>}
      </div>)}
    </div>
  </main>
}
