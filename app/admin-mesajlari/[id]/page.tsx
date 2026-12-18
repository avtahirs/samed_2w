import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import {markAdminMessageThreadRead,replyAdminMessageThread} from '@/app/actions/core'
import {requireUser} from '@/lib/auth'
import {fmtDate} from '@/lib/utils'
import {notFound} from 'next/navigation'

export default async function AdminMessageDetailForUser({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const {supabase,profile}=await requireUser()
  if(profile.role==='admin')return <main className="wrap"><Link href={'/admin/mesajlar/'+id}>Admin görünümünü aç</Link></main>

  const [{data:thread},{data:entries}]=await Promise.all([
    supabase.from('admin_message_threads').select('*').eq('id',id).maybeSingle(),
    supabase.from('admin_message_entries').select('*').eq('thread_id',id).order('created_at')
  ])
  if(!thread)notFound()

  return <main className="wrap admin-message-page">
    <div className="pagehead"><div><div className="eyebrow">WEONDU Yönetim İletişimi</div><h1>{thread.subject}</h1><p className="muted">{thread.company_id?'Şirket adına görüşme':'Kişisel görüşme'} · {thread.status==='closed'?'Kapalı':'Açık'}</p></div><Link className="btn ghost" href="/admin-mesajlari">Tüm Görüşmeler</Link></div>

    <section className="card">
      <div className="admin-conversation">{(entries||[]).map((x:any)=><div className={'admin-message-bubble '+(x.sender_side==='admin'?'from-admin':'from-user')} key={x.id}>
        <b>{x.sender_side==='admin'?'WEONDU Yönetimi':'Siz'}</b><p>{x.body}</p><small>{fmtDate(x.created_at)}</small>
      </div>)}</div>

      {thread.status==='open'?<ActionForm className="form admin-message-reply" action={replyAdminMessageThread}>
        <input type="hidden" name="thread_id" value={thread.id}/>
        <label>Yanıt<textarea name="body" minLength={1} maxLength={8000} required/></label>
        <button className="btn navy">Yanıt Gönder</button>
      </ActionForm>:<div className="notice">Bu görüşme yönetim tarafından kapatılmıştır. Yeni bir konu için yeni görüşme başlatabilirsiniz.</div>}

      {!!thread.last_admin_message_at&&<ActionForm action={markAdminMessageThreadRead}>
        <input type="hidden" name="thread_id" value={thread.id}/>
        <button className="btn ghost">Yanıtları Okundu İşaretle</button>
      </ActionForm>}
    </section>
  </main>
}
