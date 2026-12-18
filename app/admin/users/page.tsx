import ActionForm from '@/components/ActionForm'
import { adminCreatePilotInvite, adminSetUserActive } from '@/app/actions/core'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import { requirePlatformAdmin } from '@/lib/platform-admin'
import { fmtDate } from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function Users(){
  const {supabase,user,can}=await requirePlatformAdmin('users.view')
  const canManage=can('users.manage')
  const {data:rows}=await supabase.from('profiles').select('*').order('created_at',{ascending:false}).limit(500)
  return <main className={"wrap "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki bilgileri görebilirsiniz; değişiklik ve yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <div className="pagehead"><div><div className="eyebrow">WEONDU YÖNETİM</div><h1>Kullanıcılar ve Pilot Davetleri</h1></div></div>
    <div className="grid2">
      <div className="card">
        <h3>Pilot Davet Kodu Oluştur</h3>
        {canManage&&<ActionForm className="form" action={adminCreatePilotInvite}>
          <label>Davet kodu<input name="code" minLength={10} placeholder="WEONDU-..." required/></label>
          <label>E-posta ile sınırla (isteğe bağlı)<input name="email" type="email"/></label>
          <div className="grid2">
            <label>Kullanım sayısı<input name="max_uses" type="number" min="1" max="1000" defaultValue="1"/></label>
            <label>Son geçerlilik<input name="expires_at" type="datetime-local"/></label>
          </div>
          <button className="btn gold">Davet Kodu Oluştur</button>
        </ActionForm>}
        <p className="muted">Kod açık metin olarak veritabanında tutulmaz; yalnız hash değeri saklanır.</p>
      </div>
      <div className="card">
        <h3>Kontrollü Pilot</h3>
        <p>Yeni Fabrika / İşletme ve Teknik Servis hesapları yalnız geçerli davet koduyla açılır. Mevcut hesaplar etkilenmez.</p>
      </div>
    </div>
    <div className="card" style={{marginTop:16}}><table className="table"><thead><tr><th>Ad</th><th>Rol</th><th>Görev</th><th>Telefon</th><th>Kayıt</th><th>Durum</th><th></th></tr></thead><tbody>{rows?.map((u:any)=><tr key={u.id}><td><IdentityNameServer name={u.full_name||'—'} entityType="user" entityId={u.id} className="compact"/></td><td>{u.role}</td><td>{u.job_title||'—'}</td><td>{u.phone||'—'}</td><td>{fmtDate(u.created_at)}</td><td><StatusBadge status={u.is_active?'active':'suspended'}/></td><td>{canManage&&u.id!==user.id&&<ActionForm action={adminSetUserActive} confirmMessage={u.is_active?'Bu kullanıcıyı askıya almak istediğinizden emin misiniz?':undefined}><input type="hidden" name="user_id" value={u.id}/><input type="hidden" name="active" value={u.is_active?'false':'true'}/><button className={u.is_active?'btn danger':'btn secondary'}>{u.is_active?'Askıya Al':'Aktifleştir'}</button></ActionForm>}</td></tr>)}</tbody></table></div>
  </main>
}
