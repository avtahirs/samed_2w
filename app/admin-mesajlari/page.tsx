import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import {openAdminMessageThread} from '@/app/actions/core'
import {requireUser} from '@/lib/auth'
import {fmtDate} from '@/lib/utils'

export default async function AdminMessagesForUser(){
  const {supabase,user,profile}=await requireUser()
  if(profile.role==='admin')return <main className="wrap"><p>Admin mesajları Yönetim panelindedir.</p><Link className="btn navy" href="/admin/mesajlar">Admin Mesaj Merkezi</Link></main>

  const [{data:memberships},{data:threads}]=await Promise.all([
    supabase.from('company_members').select('company_id,companies(id,name)').eq('user_id',user.id),
    supabase.from('admin_message_threads').select('*').order('updated_at',{ascending:false}).limit(100)
  ])

  return <main className="wrap admin-message-page">
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU YÖNETİM İLETİŞİMİ</span><h1>Yönetime Mesaj</h1><p>Kişisel hesabınızdan veya bağlı olduğunuz şirket adına WEONDU yönetimine doğrudan mesaj gönderebilirsiniz.</p></div>
      <div className="hero-mini-stats"><span><b>{threads?.length||0}</b> Görüşme</span></div>
    </section>

    <section className="grid2">
      <div className="card">
        <div className="section-heading"><span>YENİ MESAJ</span><h2>Yönetimle Yeni Görüşme Başlat</h2></div>
        <ActionForm className="form" action={openAdminMessageThread}>
          <label>Gönderen<select name="company_id" defaultValue="">
            <option value="">Kişisel hesabım</option>
            {(memberships||[]).map((m:any)=><option key={m.company_id} value={m.company_id}>{m.companies?.name||'Şirket hesabı'}</option>)}
          </select></label>
          <label>Konu<input name="subject" minLength={3} maxLength={180} required placeholder="Kısa ve açıklayıcı konu"/></label>
          <label>Mesaj<textarea name="body" minLength={1} maxLength={8000} required placeholder="Yönetime iletmek istediğiniz konu"/></label>
          <button className="btn gold">Mesajı Gönder</button>
        </ActionForm>
      </div>

      <div className="card">
        <div className="section-heading"><span>GÖRÜŞMELERİM</span><h2>Mesaj Geçmişi</h2></div>
        {!threads?.length?<p className="muted">Henüz yönetimle başlatılmış bir görüşme yok.</p>:<div className="admin-message-thread-list">{threads.map((t:any)=>{
          const unread=!!t.last_admin_message_at&&(!t.last_user_read_at||new Date(t.last_admin_message_at)>new Date(t.last_user_read_at))
          return <Link href={'/admin-mesajlari/'+t.id} className="admin-message-thread-card" key={t.id}>
            <div><b>{t.subject}</b>{unread&&<span className="badge warn">Yeni yanıt</span>}</div>
            <small>{t.company_id?'Şirket mesajı':'Kişisel'} · {t.status==='closed'?'Kapalı':'Açık'} · {fmtDate(t.updated_at)}</small>
          </Link>
        })}</div>}
      </div>
    </section>
  </main>
}
