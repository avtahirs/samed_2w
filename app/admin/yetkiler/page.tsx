import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {ownerSetPlatformAdminAccess} from '@/app/actions/admin-access'
import {PLATFORM_ADMIN_PERMISSION_GROUPS,requirePlatformOwnerUnlocked} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function PlatformAdminAccessPage(){
  const {supabase,user}=await requirePlatformOwnerUnlocked()
  const [{data:profiles},{data:delegates}]=await Promise.all([
    supabase.from('profiles').select('id,full_name,role,job_title,is_active,created_at').neq('id',user.id).eq('is_active',true).order('full_name'),
    supabase.from('platform_admin_members').select('*').order('updated_at',{ascending:false})
  ])
  const accessByUser=new Map((delegates||[]).map((x:any)=>[x.user_id,x]))

  return <main className="wrap admin-access-page">
    <RoleNav role="admin"/>
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU ADMIN · YETKİ YÖNETİMİ</span><h1>Yönetim Yetkileri</h1><p>Her yetki kutusu doğrudan o yetkiyi verir. İşareti kaldırdığınızda yetki kaldırılır; tüm kutular kaldırılırsa yönetim erişimi kapanır. Yetkiler süreli olabilir ve tüm değişiklikler audit kaydına yazılır.</p></div>
      <div className="hero-mini-stats"><span><b>{(delegates||[]).filter((x:any)=>x.active&&(!x.expires_at||new Date(x.expires_at)>new Date())).length}</b> Aktif Yetkili</span><span><b>{delegates?.length||0}</b> Toplam Kayıt</span></div>
    </section>

    <section className="admin-access-grid">
      {(profiles||[]).map((p:any)=>{
        const existing=accessByUser.get(p.id) as any
        const permissions=new Set<string>(existing?.permissions||[])
        return <article className="card admin-access-card" key={p.id}>
          <div className="section-heading inline"><div><span>{p.role}</span><h2><IdentityNameServer name={p.full_name||'İsimsiz kullanıcı'} entityType="user" entityId={p.id}/></h2></div><span className={'badge '+(existing?.active?'ok':'')}>{existing?.active?'Yetkili':'Yetkisiz'}</span></div>
          <p className="muted">{p.job_title||'Görev bilgisi yok'} · Kayıt {fmtDate(p.created_at)}</p>

          <ActionForm className="form" action={ownerSetPlatformAdminAccess} confirmMessage="Bu kullanıcının platform yönetim yetkileri güncellenecek. Devam edilsin mi?">
            <input type="hidden" name="user_id" value={p.id}/>
            <div className="admin-access-permission-groups">
              {PLATFORM_ADMIN_PERMISSION_GROUPS.map(group=><fieldset key={group.title} className="admin-access-permission-group">
                <legend>{group.title}</legend>
                <p>{group.description}</p>
                {group.items.map(([code,label])=><label className="checkline" key={code}>
                  <input type="checkbox" name="permissions" value={code} defaultChecked={permissions.has(code)}/>
                  <span><b>{label}</b><small>{code}</small></span>
                </label>)}
              </fieldset>)}
            </div>

            <div className="grid2">
              <label>Yetki bitiş tarihi<input type="datetime-local" name="expires_at" defaultValue={existing?.expires_at?new Date(existing.expires_at).toISOString().slice(0,16):''}/></label>
              <label>Yönetim notu<input name="note" maxLength={1000} defaultValue={existing?.note||''} placeholder="Görev, kapsam, geçici yetki nedeni vb."/></label>
            </div>
            <button className="btn gold">Yetkileri Kaydet</button>
          </ActionForm>
        </article>
      })}
    </section>
  </main>
}
