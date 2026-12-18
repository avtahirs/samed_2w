import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {adminUpsertCategoryVerification} from '@/app/actions/core'
import {adminUpdateEkycSettings} from '@/app/actions/ekyc'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function VerificationAdmin(){
  const {supabase,can}=await requirePlatformAdmin('compliance.view')
  const canManage=can('compliance.manage')
  const [{data:companies},{data:rows},{data:ekycRows},{data:ekycSessionRows}]=await Promise.all([
    supabase.from('companies').select('id,name,city,sector').eq('is_active',true).order('name'),
    supabase.from('company_category_verifications')
      .select('*,companies(id,name,city,sector)')
      .order('updated_at',{ascending:false})
      .limit(200),
    supabase.rpc('admin_ekyc_settings'),
    supabase.rpc('admin_ekyc_sessions',{p_limit:100})
  ])
  const ekyc=(ekycRows as any[])?.[0]||null
  const ekycSessions=(ekycSessionRows||[]) as any[]

  return <main className={"wrap "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki bilgileri görebilirsiniz; değişiklik ve yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU GÜVEN OPERASYONU</span><h1>Kategori Bazlı Doğrulama</h1><p>Firma doğrulamasını kategori, yetki ve kanıt kapsamına indirin. Doğrulama süresi dolduğunda eşleşme sinyali otomatik olarak geçersizleşir.</p></div>
    </section>


    <section className="grid2 ekyc-admin-grid">
      <div className="card">
        <div className="section-heading"><span>e-KYC SAĞLAYICI</span><h2>Uzaktan Kimlik Doğrulama</h2></div>
        <p className="muted">NFC kimlik kartı, canlılık ve yüz eşleştirme akışı lisanslı sağlayıcı üzerinden çalışır. Sağlayıcı adaptörü ve sırlar yüklenmeden sistem etkinleştirilemez.</p>
        <div className="admin-system-state">
          <div><span>Sağlayıcı</span><b>{ekyc?.provider_label||ekyc?.provider_code||'Yapılandırılmadı'}</b></div>
          <div><span>Adaptör</span><b>{ekyc?.integration_ready?'HAZIR':'HAZIR DEĞİL'}</b></div>
          <div><span>Durum</span><b>{ekyc?.enabled?'AKTİF':'KAPALI'}</b></div>
          <div><span>Ortam</span><b>{ekyc?.environment||'sandbox'}</b></div>
        </div>
        {canManage&&<ActionForm className="form" action={adminUpdateEkycSettings}>
          <div className="grid2">
            <label>Sağlayıcı kodu<input name="provider_code" required maxLength={80} defaultValue={ekyc?.provider_code||'none'}/></label>
            <label>Sağlayıcı adı<input name="provider_label" maxLength={160} defaultValue={ekyc?.provider_label||''}/></label>
            <label>Ortam<select name="environment" defaultValue={ekyc?.environment||'sandbox'}><option value="sandbox">Sandbox</option><option value="production">Production</option></select></label>
            <label>Oturum süresi (dk)<input name="session_ttl_minutes" type="number" min={5} max={180} defaultValue={ekyc?.session_ttl_minutes||30}/></label>
          </div>
          <div className="policy-check-list">
            <label><input type="checkbox" name="require_nfc" defaultChecked={ekyc?.require_nfc!==false}/> NFC zorunlu</label>
            <label><input type="checkbox" name="require_liveness" defaultChecked={ekyc?.require_liveness!==false}/> Canlılık zorunlu</label>
            <label><input type="checkbox" name="require_face_match" defaultChecked={ekyc?.require_face_match!==false}/> Yüz eşleştirme zorunlu</label>
            <label><input type="checkbox" name="enabled" defaultChecked={!!ekyc?.enabled} disabled={!ekyc?.integration_ready}/> e-KYC aktif</label>
          </div>
          {!ekyc?.integration_ready&&<p className="notice">API/SDK adaptörü ve güvenli anahtarlar henüz yüklenmediği için etkinleştirme kapalıdır.</p>}
          <button className="btn gold">e-KYC Ayarlarını Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>e-KYC OTURUMLARI</span><h2>Son Doğrulamalar</h2></div>
        {!ekycSessions.length&&<p className="muted">Henüz e-KYC oturumu yok.</p>}
        {!!ekycSessions.length&&<div className="operation-list">
          {ekycSessions.slice(0,12).map((x:any)=><div className="operation-row" key={x.id}>
            <span className="operation-module">{x.status}</span>
            <b>{x.user_name||x.user_email||x.user_id}</b>
            <small>{x.provider_code} · NFC {x.nfc_passed===true?'✓':x.nfc_passed===false?'✕':'—'} · Canlılık {x.liveness_passed===true?'✓':x.liveness_passed===false?'✕':'—'} · Yüz {x.face_match_passed===true?'✓':x.face_match_passed===false?'✕':'—'}</small>
            <em>{fmtDate(x.completed_at||x.created_at)}</em>
          </div>)}
        </div>}
      </div>
    </section>

    <section className="grid2">
      <div className="card">
        <div className="section-heading"><span>YENİ / GÜNCELLE</span><h2>Kategori Doğrulaması</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpsertCategoryVerification}>
          <label>Firma<select name="company_id" required defaultValue=""><option value="" disabled>Firma seçin</option>{(companies||[]).map((c:any)=><option key={c.id} value={c.id}>{c.name} · {c.city||'—'} · {c.sector||'—'}</option>)}</select></label>
          <label>Kategori<input name="category" required placeholder="Örn. CNC İşleme, Endüstriyel Ambalaj, Kalıp Üretimi"/></label>
          <div className="grid2">
            <label>Durum<select name="status" defaultValue="verified"><option value="pending">Bekliyor</option><option value="verified">Doğrulandı</option><option value="failed">Başarısız</option><option value="expired">Süresi doldu</option></select></label>
            <label>Kaynak tipi<select name="source_mode" defaultValue="manual"><option value="manual">Manuel</option><option value="internal">WEONDU iç kayıt</option><option value="api">API</option></select></label>
            <label>Kaynak / doğrulayan<input name="source_provider" defaultValue="WEONDU" required/></label>
            <label>Geçerlilik sonu<input name="expires_at" type="datetime-local"/></label>
          </div>
          <label>Kanıt özeti<textarea name="evidence_summary" maxLength={2000} placeholder="Kontrol edilen belge, kapasite kanıtı, yetki, referans, saha kontrolü veya API kaynağı"/></label>
          <button className="btn gold">Doğrulamayı Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>AKTİF KAYITLAR</span><h2>Doğrulama Envanteri</h2></div>
        {!rows?.length&&<p className="muted">Henüz kategori doğrulaması yok.</p>}
        <div className="operation-list">{(rows||[]).map((v:any)=><div className="operation-row" key={v.id}>
          <span className="operation-module">{v.status}</span>
          <b><IdentityNameServer name={v.companies?.name||'Şirket'} entityType="company" entityId={v.companies?.id||v.company_id} className="compact"/> · {v.category_name}</b>
          <small>{v.source_provider} · {v.expires_at?'Son: '+fmtDate(v.expires_at):'Süresiz'}</small>
          <em>{fmtDate(v.updated_at)}</em>
        </div>)}</div>
      </div>
    </section>
  </main>
}
