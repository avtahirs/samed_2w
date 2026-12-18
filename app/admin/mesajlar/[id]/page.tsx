import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {adminReplyMessageThread,adminSetMessageThreadStatus,markAdminMessageThreadRead} from '@/app/actions/core'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import {notFound} from 'next/navigation'
import IdentityName from '@/components/IdentityName'

export default async function AdminMessageDetail({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const {supabase,can}=await requirePlatformAdmin('messages.view')
  const canManage=can('messages.reply')
  const [{data:thread},{data:entries}]=await Promise.all([
    supabase.from('admin_message_threads').select('*').eq('id',id).maybeSingle(),
    supabase.from('admin_message_entries').select('*').eq('thread_id',id).order('created_at')
  ])
  if(!thread)notFound()

  const userIds=[...new Set((entries||[]).map((x:any)=>x.sender_user_id).concat([thread.opened_by]))]
  const [{data:people},{data:company},{data:mediaRows}]=await Promise.all([
    supabase.from('profiles').select('id,full_name,role').in('id',userIds),
    thread.company_id?supabase.from('companies').select('id,name,city,sector').eq('id',thread.company_id).maybeSingle():Promise.resolve({data:null} as any),
    supabase.rpc('public_identity_media_batch',{p_user_ids:userIds,p_company_ids:thread.company_id?[thread.company_id]:[]})
  ])
  const names=new Map((people||[]).map((x:any)=>[x.id,x.full_name]))
  const media=new Map<string,string>(((mediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.entity_type+':'+x.entity_id,
    supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
  ]))

  return <main className={"wrap admin-message-page "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki bilgileri görebilirsiniz; değişiklik ve yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <div className="pagehead"><div><div className="eyebrow">Admin Mesaj Merkezi</div><h1>{thread.subject}</h1><p className="muted"><IdentityName name={names.get(thread.opened_by)||'Kullanıcı'} imageUrl={media.get('user:'+thread.opened_by)} kind="person" className="compact"/>{company?.name&&<> · <IdentityName name={company.name} imageUrl={media.get('company:'+company.id)} kind="company" className="compact"/></>} · {thread.status==='closed'?'Kapalı':'Açık'}</p></div><Link className="btn ghost" href="/admin/mesajlar">Mesaj Kuyruğu</Link></div>

    <section className="grid2 admin-message-detail-grid">
      <div className="card">
        <div className="admin-conversation">{(entries||[]).map((x:any)=><div className={'admin-message-bubble '+(x.sender_side==='admin'?'from-admin':'from-user')} key={x.id}>
          <IdentityName name={x.sender_side==='admin'?'WEONDU Yönetimi':names.get(x.sender_user_id)||'Kullanıcı'} imageUrl={x.sender_side==='admin'?null:media.get('user:'+x.sender_user_id)} kind={x.sender_side==='admin'?'brand':'person'}/><p>{x.body}</p><small>{fmtDate(x.created_at)}</small>
        </div>)}</div>
        {canManage&&<ActionForm className="form admin-message-reply" action={adminReplyMessageThread}>
          <input type="hidden" name="thread_id" value={thread.id}/>
          <label>Yönetim yanıtı<textarea name="body" minLength={1} maxLength={8000} required/></label>
          <button className="btn gold">Yanıt Gönder</button>
        </ActionForm>}
      </div>

      <aside className="card">
        <div className="section-heading"><span>GÖRÜŞME YÖNETİMİ</span><h2>Durum ve Kaynak</h2></div>
        <p><b>Kişi:</b> <IdentityName name={names.get(thread.opened_by)||'—'} imageUrl={media.get('user:'+thread.opened_by)} kind="person" className="compact"/></p>
        <p><b>Şirket:</b> {company?.name?<IdentityName name={company.name} imageUrl={media.get('company:'+company.id)} kind="company" className="compact"/>:'Kişisel mesaj'}</p>
        {company?.city&&<p><b>Şehir:</b> {company.city}</p>}
        <p><b>Başlangıç:</b> {fmtDate(thread.created_at)}</p>
        <p><b>Son hareket:</b> {fmtDate(thread.updated_at)}</p>
        <ActionForm action={markAdminMessageThreadRead}>
          <input type="hidden" name="thread_id" value={thread.id}/><button className="btn ghost">Okundu İşaretle</button>
        </ActionForm>
        {canManage&&<ActionForm action={adminSetMessageThreadStatus} confirmMessage={thread.status==='open'?'Bu görüşme kapatılsın mı?':undefined}>
          <input type="hidden" name="thread_id" value={thread.id}/><input type="hidden" name="status" value={thread.status==='open'?'closed':'open'}/>
          <button className={thread.status==='open'?'btn danger':'btn navy'}>{thread.status==='open'?'Görüşmeyi Kapat':'Görüşmeyi Yeniden Aç'}</button>
        </ActionForm>}
      </aside>
    </section>
  </main>
}
