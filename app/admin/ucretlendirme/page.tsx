import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {
  adminAdjustCompanyCredits,adminSetBillingMode,adminSetCompanyBillingPlan,
  adminUpdateCreditAction,adminUpdatePricingParameters,adminUpdateTaxSettings
} from '@/app/actions/core'
import {requirePlatformOwnerUnlocked} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function BillingAdmin(){
  const {supabase}=await requirePlatformOwnerUnlocked()
  const canManage=true
  const [{data:settings},{data:companies},{data:accounts},{data:wallets},{data:usage},{data:catalog},{data:paymentSettings},{data:paymentMethods}]=await Promise.all([
    supabase.from('billing_settings').select('*').eq('id',1).maybeSingle(),
    supabase.from('companies').select('id,name,city,sector').eq('is_active',true).order('name'),
    supabase.from('company_billing_accounts').select('*').order('updated_at',{ascending:false}),
    supabase.from('company_credit_wallets').select('*'),
    supabase.from('company_credit_usage_events').select('*').order('created_at',{ascending:false}).limit(100),
    supabase.from('billing_action_catalog').select('*').order('sort_order'),
    supabase.from('payment_settings').select('*').eq('id',1).maybeSingle(),
    supabase.from('payment_method_catalog').select('*').order('sort_order')
  ])
  const accountByCompany=new Map((accounts||[]).map((x:any)=>[x.company_id,x]))
  const walletByCompany=new Map((wallets||[]).map((x:any)=>[x.company_id,x]))
  const nameByCompany=new Map((companies||[]).map((x:any)=>[x.id,x.name]))

  return <main className={"wrap admin-billing-page "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki bilgileri görebilirsiniz; değişiklik ve yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU ÜCRETLENDİRME YÖNETİMİ</span><h1>Fiyat, Plan, Credit ve Kullanım Motoru</h1><p>Bu ekrandaki fiyat ve Credit değişiklikleri kod güncellemesi gerektirmeden sisteme uygulanır ve audit kaydına yazılır.</p></div>
      <div className="hero-mini-stats"><span><b>{settings?.mode==='commercial'?'TİCARİ':'ERKEN ERİŞİM'}</b> Mod</span><span><b>{settings?.credit_usd||1} USD</b> 1 Credit</span></div>
    </section>

    <section className="grid2">
      <div className="card">
        <div className="section-heading"><span>GLOBAL MOD</span><h2>Ücretlendirme Durumu</h2></div>
        <p className="muted">Commercial moda geçildiğinde aktif plan ve Credit kontrolleri gerçek işlem kapısı haline gelir.</p>
        {canManage&&<ActionForm className="form" action={adminSetBillingMode} confirmMessage={settings?.mode==='early_access'?'Commercial modu açmak ücretlendirme kurallarını gerçek işlemlerde etkinleştirir. Devam edilsin mi?':undefined}>
          <label>Mod<select name="mode" defaultValue={settings?.mode||'early_access'}><option value="early_access">Erken erişim · tahsilat yok</option><option value="commercial">Ticari · plan ve Credit aktif</option></select></label>
          <button className="btn gold">Global Modu Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>ANA FİYAT PARAMETRELERİ</span><h2>Paket ve Credit Değerleri</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpdatePricingParameters} confirmMessage="Genel fiyatlandırma değişkenleri güncellenecek. Devam edilsin mi?">
          <div className="grid2">
            <label>1 Credit · USD<input name="credit_usd" type="number" min="0.01" step="0.01" defaultValue={settings?.credit_usd??1} required/></label>
            <label>Business · aylık USD<input name="business_monthly" type="number" min="0" step="0.01" defaultValue={settings?.business_monthly_usd??29} required/></label>
            <label>Business · yıllık USD<input name="business_yearly" type="number" min="0" step="0.01" defaultValue={settings?.business_yearly_usd??290} required/></label>
            <label>Business · kullanıcı<input name="business_users" type="number" min="1" max="10000" defaultValue={settings?.business_included_users??2} required/></label>
            <label>Unlimited · aylık USD<input name="unlimited_monthly" type="number" min="0" step="0.01" defaultValue={settings?.unlimited_monthly_usd??299} required/></label>
            <label>Unlimited · yıllık USD<input name="unlimited_yearly" type="number" min="0" step="0.01" defaultValue={settings?.unlimited_yearly_usd??2990} required/></label>
            <label>Unlimited · kullanıcı<input name="unlimited_users" type="number" min="1" max="10000" defaultValue={settings?.unlimited_included_users??4} required/></label>
            <label>Tipik Credit alt sınırı<input name="credit_min" type="number" min="0" max="10000" defaultValue={settings?.credit_typical_min??10} required/></label>
            <label>Tipik Credit üst sınırı<input name="credit_max" type="number" min="0" max="10000" defaultValue={settings?.credit_typical_max??250} required/></label>
            <label>Yüksek değer sınırı · USD<input name="high_value_threshold" type="number" min="1" step="1" defaultValue={settings?.high_value_threshold_usd??1000000} required/></label>
            <label>Yüksek değer Credit tavanı<input name="high_value_cap" type="number" min="0" max="10000" defaultValue={settings?.high_value_credit_cap??250} required/></label>
          </div>
          <button className="btn navy">Fiyat Parametrelerini Kaydet</button>
        </ActionForm>}
      </div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>VERGİ MOTORU</span><h2>TÜRKİYE KDV ve Hizmet İhracı</h2></div>
      <p className="muted">Vergi kararı fatura ülkesi, müşteri statüsü ve hizmetten yararlanma yerine göre verilir. Yurt dışı B2C işlemler yabancı VAT/GST değerlendirmesi tamamlanana kadar ticari checkout'a açılmaz.</p>
      <ActionForm className="form" action={adminUpdateTaxSettings} confirmMessage="TÜRKİYE KDV oranı güncellenecek. Devam edilsin mi?">
        <label>TÜRKİYE genel KDV oranı · %<input name="turkiye_vat_rate" type="number" min="0" max="100" step="0.01" defaultValue={settings?.turkiye_vat_rate??20} required/></label>
        <button className="btn navy">Vergi Ayarını Kaydet</button>
      </ActionForm>
      <div className="notice" style={{marginTop:14}}>
        <b>Otomatik karar özeti</b>
        <span>TÜRKİYE veya TÜRKİYE'de yararlanma: KDV uygulanır · Yurt dışı B2B + yurt dışı yararlanma: hizmet ihracı değerlendirmesi · Yurt dışı B2C: yabancı VAT/GST kontrol kapısı.</span>
      </div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>ÖDEME ALTYAPISI</span><h2>Cüzdan & Tahsilat Durumu</h2></div>
      <div className="admin-report-kpis">
        <div><span>Checkout modu</span><b>{paymentSettings?.checkout_mode==='preview_zero'?'0 TL Tanıtım':'Ticari'}</b></div>
        <div><span>Aktif para birimi</span><b>{paymentSettings?.currency||'TRY'}</b></div>
        <div><span>Şu an tahsilat</span><b>{paymentSettings?.zero_amount_active?'0,00 TL':'Ticari'}</b></div>
        <div><span>Hazır yöntem</span><b>{(paymentMethods||[]).filter((x:any)=>x.zero_mode_enabled).length}</b></div>
      </div>
      <div className="payment-method-grid" style={{marginTop:14}}>
        {(paymentMethods||[]).map((x:any)=><article className="payment-method-card" key={x.code}>
          <span>{x.channel}</span>
          <b>{x.label}</b>
          <p>{x.description}</p>
          <small>{x.commercial_enabled?'Ticari sağlayıcı aktif':'Sağlayıcı bağlantısı kapalı · 0 TL seçim modu'}</small>
        </article>)}
      </div>
      <div className="notice" style={{marginTop:14}}>
        <b>Gerçek tahsilat henüz kapalı.</b>
        <span>Kart, banka kartı, mobil operatör, FAST/havale, QR ve dijital cüzdan kanalları veri modeline hazırdır. Gerçek sağlayıcı ancak sözleşme/API anahtarları tanımlandığında ayrıca aktive edilmelidir.</span>
      </div>
    </section>

    <section className="card admin-credit-catalog-editor" style={{marginTop:16}}>
      <div className="section-heading"><span>CREDIT KATALOĞU</span><h2>İşlem Başına Credit Değerleri</h2></div>
      <p className="muted">Buradan yapılan değişiklik yeni işlemlerde doğrudan kullanılır. Early Access açıkken kullanım ölçülür fakat tahsil edilmez.</p>
      <div className="admin-credit-editor-list">{canManage&&(catalog||[]).map((x:any)=><ActionForm className="admin-credit-editor-row" action={adminUpdateCreditAction} key={x.action_code}>
        <input type="hidden" name="action_code" value={x.action_code}/>
        <div className="admin-credit-editor-copy"><b>{x.label}</b><small>{x.description}</small><em>{x.action_code}</em></div>
        <label>Credit<input name="base_credits" type="number" min="0" max="10000" defaultValue={x.base_credits} required/></label>
        <label className="checkline"><input name="included_unlimited" type="checkbox" defaultChecked={x.included_in_unlimited}/> Unlimited dahil</label>
        <label className="checkline"><input name="is_active" type="checkbox" defaultChecked={x.is_active}/> Aktif</label>
        <button className="btn ghost">Güncelle</button>
      </ActionForm>)}</div>
    </section>

    <section className="grid2" style={{marginTop:16}}>
      <div className="card">
        <div className="section-heading"><span>ŞİRKET PLANI</span><h2>Plan ve Kullanıcı Sayısı</h2></div>
        {canManage&&<ActionForm className="form" action={adminSetCompanyBillingPlan}>
          <label>Şirket<select name="company_id" required defaultValue=""><option value="" disabled>Şirket seçin</option>{(companies||[]).map((x:any)=><option key={x.id} value={x.id}>{x.name} · {x.city||'—'}</option>)}</select></label>
          <div className="grid2">
            <label>Plan<select name="plan_code" defaultValue="business_access"><option value="early_access">Early Access</option><option value="business_access">Business Access</option><option value="unlimited_digital">Unlimited Digital</option></select></label>
            <label>Durum<select name="status" defaultValue="active"><option value="active">Aktif</option><option value="paused">Duraklatıldı</option><option value="cancelled">İptal</option></select></label>
            <label>Kullanıcı sayısı<input name="seats" type="number" min="1" max="10000" defaultValue={settings?.business_included_users??2}/></label>
          </div>
          <button className="btn gold">Planı Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>CREDIT BAKİYESİ</span><h2>Credit Ekle / Düzelt</h2></div>
        {canManage&&<ActionForm className="form" action={adminAdjustCompanyCredits}>
          <label>Şirket<select name="company_id" required defaultValue=""><option value="" disabled>Şirket seçin</option>{(companies||[]).map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
          <label>Değişim<input name="delta" type="number" step="1" required placeholder="Örn. 500 veya -100"/></label>
          <label>Gerekçe<textarea name="reason" minLength={3} maxLength={500} required placeholder="Kampanya kredisi, düzeltme, iade vb."/></label>
          <button className="btn navy">Credit Hareketini Kaydet</button>
        </ActionForm>}
      </div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>ŞİRKET ENVANTERİ</span><h2>Plan ve Credit Durumu</h2></div>
      <div className="operation-list">{(companies||[]).map((x:any)=>{
        const a=accountByCompany.get(x.id) as any
        const w=walletByCompany.get(x.id) as any
        return <div className="operation-row" key={x.id}><span className="operation-module">{a?.plan_code||'early_access'}</span><b><IdentityNameServer name={x.name} entityType="company" entityId={x.id} className="compact"/></b><small>{a?.status||'active'} · {a?.seats||1} kullanıcı</small><em>{w?.balance_credits||0} Credit</em></div>
      })}</div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>KULLANIM DEFTERİ</span><h2>Son Credit Olayları</h2></div>
      <div className="operation-list">{(usage||[]).map((x:any)=><div className="operation-row" key={x.id}><span className="operation-module">{x.billing_mode}</span><b><IdentityNameServer name={nameByCompany.get(x.company_id)||x.company_id} entityType="company" entityId={x.company_id} className="compact"/> · {x.action_code}</b><small>{x.charge_reason} · nominal {x.nominal_credits} / tahsil {x.charged_credits}</small><em>{fmtDate(x.created_at)}</em></div>)}</div>
    </section>
  </main>
}
