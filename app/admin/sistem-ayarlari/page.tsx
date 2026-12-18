import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {adminSetPilotInviteActive,adminUpdateRuntimeSettings} from '@/app/actions/core'
import {requirePlatformOwnerUnlocked} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'

export default async function SystemSettingsAdmin(){
  const {supabase}=await requirePlatformOwnerUnlocked()
  const canManage=true
  const canInviteManage=true
  const [{data:settings},{data:invites}]=await Promise.all([
    supabase.from('platform_runtime_settings').select('*').eq('id',1).maybeSingle(),
    supabase.from('pilot_invites').select('id,email,active,max_uses,used_count,expires_at,created_at,last_used_at').order('created_at',{ascending:false}).limit(50)
  ])

  return <main className="wrap admin-system-settings">
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki bilgileri görebilirsiniz; değişiklik ve yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU SİSTEM YÖNETİMİ</span><h1>Sistem Ayarları</h1><p>Kod değiştirmeden yönetilebilen platform davranışlarını buradan kontrol edin.</p></div>
      <div className="hero-mini-stats"><span><b>{settings?.registration_mode==='closed'?'KAPALI':settings?.registration_mode==='invite_only'?'DAVETLİ':'AÇIK'}</b> Yeni Kayıt</span><span><b>{(invites||[]).filter((x:any)=>x.active).length}</b> Aktif Davet</span></div>
    </section>

    <section className="grid2">
      <div className="card">
        <div className="section-heading"><span>KAYIT ERİŞİMİ</span><h2>Yeni Hesap Açma Politikası</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpdateRuntimeSettings} confirmMessage="Kayıt politikası değiştirilecek. Devam edilsin mi?">
          <label>Kayıt modu<select name="registration_mode" defaultValue={settings?.registration_mode||'open'}>
            <option value="open">Açık · herkes hesap açabilir</option>
            <option value="invite_only">Davetli · geçerli davet kodu gerekir</option>
            <option value="closed">Kapalı · yeni hesap oluşturulamaz</option>
          </select></label>
          <label>Kayıt ekranı yönetim notu<textarea name="signup_notice" maxLength={1000} defaultValue={settings?.signup_notice||''} placeholder="Örn. Pilot başvuruları sınırlı kontenjanla kabul edilmektedir."/></label>
          <button className="btn gold">Sistem Ayarını Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>DAVET DURUMU</span><h2>Pilot Erişim Özeti</h2></div>
        <p className="muted">Davetli mod seçildiğinde yalnız aktif, süresi geçmemiş ve kullanım hakkı bulunan kodlar hesap açabilir.</p>
        <div className="admin-system-state">
          <div><span>Mod</span><b>{settings?.registration_mode||'open'}</b></div>
          <div><span>Aktif Davet</span><b>{(invites||[]).filter((x:any)=>x.active).length}</b></div>
          <div><span>Toplam Kullanım</span><b>{(invites||[]).reduce((s:number,x:any)=>s+Number(x.used_count||0),0)}</b></div>
        </div>
      </div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>DAVET ENVANTERİ</span><h2>Son Pilot Davetleri</h2></div>
      {!invites?.length?<p className="muted">Henüz davet kaydı yok.</p>:<div className="operation-list">{invites.map((x:any)=><div className="operation-row" key={x.id}>
        <span className="operation-module">{x.active?'aktif':'kapalı'}</span>
        <b>{x.email||'E-posta kısıtı yok'}</b>
        <small>{x.used_count}/{x.max_uses} kullanım · {x.expires_at?'Son: '+fmtDate(x.expires_at):'Süresiz'}</small>
        <em>{x.last_used_at?'Son kullanım: '+fmtDate(x.last_used_at):'Kullanılmadı'}</em>
        {canInviteManage&&<ActionForm action={adminSetPilotInviteActive} confirmMessage={x.active?'Bu davet kapatılsın mı?':undefined}>
          <input type="hidden" name="invite_id" value={x.id}/>
          <input type="hidden" name="active" value={x.active?'false':'true'}/>
          <button className={x.active?'btn danger':'btn ghost'}>{x.active?'Kapat':'Yeniden Aç'}</button>
        </ActionForm>}
      </div>)}</div>}
    </section>
  </main>
}
