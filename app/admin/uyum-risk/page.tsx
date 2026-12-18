import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {adminUpsertCompanyComplianceCheck,adminUpsertCompanyMemberAuthority,adminUpsertUserIdentityCheck} from '@/app/actions/core'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const checkLabel:Record<string,string>={
  kyb_registration:'Şirket / KYB Kaydı',
  sanctions_screening:'Yaptırım Taraması',
  beneficial_owner:'Nihai Faydalı Sahip',
  signatory_authority:'Temsil / İmza Yetkisi',
  tax_registry:'Vergi / Sicil',
  adverse_media:'Olumsuz Haber / Medya',
  bank_account:'Banka Hesabı Doğrulaması',
  other:'Diğer'
}

export default async function ComplianceRiskAdmin(){
  const {supabase,can}=await requirePlatformAdmin('compliance.view')
  const canManage=can('compliance.manage')
  const [{data:companies},{data:rows},{data:members},{data:identityRows},{data:authorityRows}]=await Promise.all([
    supabase.from('companies').select('id,name,city,sector').eq('is_active',true).order('name'),
    supabase.from('company_compliance_checks')
      .select('*,companies(name,city,sector)')
      .order('checked_at',{ascending:false})
      .limit(300),
    supabase.from('company_members').select('company_id,user_id,companies(name),profiles(full_name,job_title)').limit(1000),
    supabase.from('user_identity_checks').select('*,profiles(full_name,job_title)').order('checked_at',{ascending:false}).limit(300),
    supabase.from('company_member_authority_checks').select('*,companies(name),profiles(full_name,job_title)').order('checked_at',{ascending:false}).limit(300)
  ])

  return <main className={"wrap "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki bilgileri görebilirsiniz; değişiklik ve yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU GÜVEN VE UYUM</span><h1>Risk / Uyum Kontrolleri</h1><p>Şirket doğrulaması, yaptırım taraması, faydalı sahip, temsil yetkisi ve diğer işlem öncesi kontrolleri kaynak ve geçerlilik süresiyle yönetin. Eksik kayıt ile olumsuz kayıt ayrı değerlendirilir.</p></div>
      <div className="hero-mini-stats">
        <span><b>{(rows||[]).filter((x:any)=>x.status==='blocked').length}</b> Bloke</span>
        <span><b>{(rows||[]).filter((x:any)=>x.status==='review').length}</b> İncelemede</span>
      </div>
    </section>

    <section className="grid2">
      <div className="card">
        <div className="section-heading"><span>KİMLİK</span><h2>Kullanıcı Kimlik Doğrulaması</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpsertUserIdentityCheck}>
          <label>Kullanıcı<select name="user_id" required defaultValue=""><option value="" disabled>Kullanıcı seçin</option>{(members||[]).map((m:any)=><option key={m.company_id+':'+m.user_id} value={m.user_id}>{m.profiles?.full_name||'Kullanıcı'} · {m.companies?.name||'Şirket'} · {m.profiles?.job_title||'—'}</option>)}</select></label>
          <div className="grid2">
            <label>Durum<select name="status" defaultValue="clear"><option value="clear">Doğrulandı</option><option value="review">İncelemede</option><option value="blocked">Bloke</option><option value="expired">Süresi Doldu</option></select></label>
            <label>Kaynak tipi<select name="source_mode" defaultValue="manual"><option value="manual">Manuel</option><option value="internal">WEONDU iç kontrol</option><option value="licensed_api">Lisanslı API</option><option value="partner">Partner</option></select></label>
            <label>Kaynak / sağlayıcı<input name="source_provider" defaultValue="WEONDU" required/></label>
            <label>Kontrol zamanı<input name="checked_at" type="datetime-local"/></label>
            <label>Geçerlilik sonu<input name="expires_at" type="datetime-local"/></label>
          </div>
          <label>Kanıt özeti<textarea name="evidence_summary" maxLength={2000}/></label>
          <label>Kaynak referansı<input name="source_reference" maxLength={500}/></label>
          <button className="btn gold">Kimlik Doğrulamasını Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>GAYRİMENKUL YETKİSİ</span><h2>Temsil / İmza Yetkisi</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpsertCompanyMemberAuthority}>
          <p className="muted">Yetki kaydı yalnız seçilen şirketin aktif üyesi için oluşturulur; veritabanı bunu ayrıca doğrular.</p>
          <div className="grid2">
            <label>Şirket<select name="company_id" required defaultValue=""><option value="" disabled>Şirket seçin</option>{(companies||[]).map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
            <label>Kullanıcı<select name="user_id" required defaultValue=""><option value="" disabled>Kullanıcı seçin</option>{(members||[]).map((m:any)=><option key={m.company_id+':'+m.user_id} value={m.user_id}>{m.profiles?.full_name||'Kullanıcı'} · {m.companies?.name||'Şirket'}</option>)}</select></label>
            <label>Yetki türü<select name="authority_type" defaultValue="property_represent"><option value="property_represent">Ticari gayrimenkul temsil yetkisi</option><option value="property_sign">Ticari gayrimenkul imza yetkisi</option></select></label>
            <label>Durum<select name="status" defaultValue="clear"><option value="clear">Doğrulandı</option><option value="review">İncelemede</option><option value="blocked">Bloke</option><option value="expired">Süresi Doldu</option></select></label>
            <label>Kaynak tipi<select name="source_mode" defaultValue="public_registry"><option value="manual">Manuel</option><option value="internal">WEONDU iç kontrol</option><option value="public_registry">Kamu kaydı</option><option value="licensed_api">Lisanslı API</option><option value="partner">Partner</option></select></label>
            <label>Kaynak / sağlayıcı<input name="source_provider" defaultValue="WEONDU" required/></label>
            <label>Kontrol zamanı<input name="checked_at" type="datetime-local"/></label>
            <label>Geçerlilik sonu<input name="expires_at" type="datetime-local"/></label>
          </div>
          <label>Kanıt özeti<textarea name="evidence_summary" maxLength={2500}/></label>
          <label>Kaynak referansı<input name="source_reference" maxLength={500}/></label>
          <button className="btn gold">Yetki Kaydını Kaydet</button>
        </ActionForm>}
      </div>
    </section>

    <section className="grid2" style={{marginTop:16}}>
      <div className="card">
        <div className="section-heading"><span>KİMLİK ENVANTERİ</span><h2>Son Kimlik Kontrolleri</h2></div>
        <div className="operation-list">{(identityRows||[]).map((x:any)=><div className="operation-row" key={x.user_id}><span className="operation-module">{x.status}</span><b><IdentityNameServer name={x.profiles?.full_name||'Kullanıcı'} entityType="user" entityId={x.user_id} className="compact"/></b><small>{x.source_provider} · {x.expires_at?'Geçerlilik: '+fmtDate(x.expires_at):'Süresiz'}</small><em>{fmtDate(x.checked_at)}</em></div>)}</div>
      </div>
      <div className="card">
        <div className="section-heading"><span>YETKİ ENVANTERİ</span><h2>Gayrimenkul Temsil / İmza Kayıtları</h2></div>
        <div className="operation-list">{(authorityRows||[]).map((x:any)=><div className="operation-row" key={x.company_id+':'+x.user_id+':'+x.authority_type}><span className="operation-module">{x.status}</span><b><IdentityNameServer name={x.profiles?.full_name||'Kullanıcı'} entityType="user" entityId={x.user_id} className="compact"/> · <IdentityNameServer name={x.companies?.name||'Şirket'} entityType="company" entityId={x.company_id} className="compact"/></b><small>{x.authority_type==='property_sign'?'İmza yetkisi':'Temsil yetkisi'} · {x.source_provider}</small><em>{x.expires_at?'Son: '+fmtDate(x.expires_at):fmtDate(x.checked_at)}</em></div>)}</div>
      </div>
    </section>

    <section className="grid2">
      <div className="card">
        <div className="section-heading"><span>UYUM KAYDI</span><h2>Kontrol Ekle / Güncelle</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpsertCompanyComplianceCheck}>
          <label>Firma<select name="company_id" required defaultValue=""><option value="" disabled>Firma seçin</option>{(companies||[]).map((c:any)=><option key={c.id} value={c.id}>{c.name} · {c.city||'—'} · {c.sector||'—'}</option>)}</select></label>
          <div className="grid2">
            <label>Kontrol türü<select name="check_type" defaultValue="kyb_registration">
              {Object.entries(checkLabel).map(([value,label])=><option key={value} value={value}>{label}</option>)}
            </select></label>
            <label>Durum<select name="status" defaultValue="clear"><option value="clear">Temiz / Uygun</option><option value="review">İnceleme Gerekli</option><option value="blocked">Bloke</option><option value="expired">Süresi Doldu</option></select></label>
            <label>Kaynak tipi<select name="source_mode" defaultValue="manual"><option value="manual">Manuel</option><option value="internal">WEONDU iç kontrol</option><option value="public_registry">Kamu kaydı</option><option value="licensed_api">Lisanslı API</option><option value="partner">Partner</option></select></label>
            <label>Kaynak / sağlayıcı<input name="source_provider" defaultValue="WEONDU" required/></label>
            <label>Kontrol zamanı<input name="checked_at" type="datetime-local"/></label>
            <label>Geçerlilik sonu<input name="expires_at" type="datetime-local"/></label>
          </div>
          <label>Kanıt özeti<textarea name="evidence_summary" maxLength={3000} placeholder="Kontrol edilen kayıt, belge, servis veya doğrulama sonucu"/></label>
          <label>Kaynak referansı<input name="source_reference" maxLength={500} placeholder="Harici kayıt kimliği veya referans"/></label>
          <button className="btn gold">Uyum Kaydını Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>ENVANTER</span><h2>Son Uyum Kontrolleri</h2></div>
        {!rows?.length&&<p className="muted">Henüz uyum kontrolü yok.</p>}
        <div className="operation-list">{(rows||[]).map((x:any)=><div className="operation-row" key={x.id}>
          <span className="operation-module">{x.status}</span>
          <b><IdentityNameServer name={x.companies?.name||'Şirket'} entityType="company" entityId={x.company_id} className="compact"/> · {checkLabel[x.check_type]||x.check_type}</b>
          <small>{x.source_provider} · {x.expires_at?'Geçerlilik: '+fmtDate(x.expires_at):'Süresiz'}</small>
          <em>{fmtDate(x.checked_at)}</em>
        </div>)}</div>
      </div>
    </section>
  </main>
}
