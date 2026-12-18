import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import {createZeroCreditOrder,saveBillingProfile} from '@/app/actions/billing'
import {requireUser} from '@/lib/auth'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const methodIcon:Record<string,string>={
  card:'Kart',
  debit_card:'Banka Kartı',
  mobile_billing:'Telefon',
  fast_transfer:'FAST',
  bank_transfer:'Havale/EFT',
  qr:'QR',
  digital_wallet:'Cüzdan'
}

export default async function WalletPage(){
  const {supabase,user,profile}=await requireUser()

  const [
    {data:contextRows},
    {data:settings},
    {data:packages},
    {data:methods},
    {data:profiles},
    {data:orders}
  ]=await Promise.all([
    supabase.rpc('current_billing_context'),
    supabase.from('payment_settings').select('*').eq('id',1).maybeSingle(),
    supabase.from('credit_packages').select('*').eq('is_active',true).order('sort_order'),
    supabase.from('payment_method_catalog').select('*').order('sort_order'),
    supabase.from('billing_profiles').select('*').order('updated_at',{ascending:false}),
    supabase.from('payment_orders').select('*').order('created_at',{ascending:false}).limit(30)
  ])

  const context=(contextRows as any[])?.[0]||{}
  const companyId=context.company_id as string|undefined
  const companyName=context.company_name as string|undefined
  const canCompanyManage=!!context.can_company_manage
  const personalProfile=(profiles||[]).find((x:any)=>x.owner_kind==='person')
  const companyProfile=(profiles||[]).find((x:any)=>x.owner_kind==='company'&&x.company_id===companyId)
  const personalMethods=(methods||[]).filter((x:any)=>x.supports_individual&&x.zero_mode_enabled)
  const companyMethods=(methods||[]).filter((x:any)=>x.supports_company&&x.zero_mode_enabled)
  const previewZero=settings?.checkout_mode==='preview_zero'&&settings?.zero_amount_active

  return <main className="wrap wallet-page">
    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">WEONDU CÜZDAN & FATURALAMA</span>
        <h1>Cüzdan & Faturalama</h1>
        <p>Kişisel ve şirket Credit bakiyenizi, ödeme yöntemlerini ve fatura bilgilerinizi tek merkezden yönetin. Ödeme altyapısı kart, banka kartı, mobil ödeme, FAST, havale/EFT, QR ve dijital cüzdan kanallarına hazırdır. Şu an tanıtım döneminde tahsil edilecek tutar <b>0,00 TL</b> olarak uygulanır.</p>
      </div>
      <div className="hero-mini-stats">
        <span><b>{Number(context.personal_balance_credits||0).toLocaleString('tr-TR')}</b> Kişisel Credit</span>
        {companyId&&<span><b>{Number(context.company_balance_credits||0).toLocaleString('tr-TR')}</b> Şirket Credit</span>}
        <span><b>0,00 TL</b> Şu anki ödeme</span>
      </div>
    </section>

    <section className="notice">
      <b>Kasım sonuna kadar WEONDU’da her şey ücretsiz!</b>
      <span>Hemen keşfedin, profilinizi oluşturun, fırsatları inceleyin ve WEONDU’nun sunduğu imkânlardan hiçbir ücret ödemeden yararlanın. Kasım sonuna kadar hiçbir ücret alınmaz ve gerçek ödeme işlemi yapılmaz.</span>
    </section>

    <section className="grid2" style={{marginTop:16}}>
      <article className="card wallet-owner-card">
        <div className="section-heading"><span>KİŞİSEL CÜZDAN</span><h2><IdentityNameServer name={profile.full_name||'Kullanıcı'} entityType="user" entityId={user.id}/></h2></div>
        <strong className="wallet-balance">{Number(context.personal_balance_credits||0).toLocaleString('tr-TR')} Credit</strong>
        <p className="muted">Work, kişisel tanıtım ve ileride bireysel ücretli kullanımlar için kişisel Credit bakiyesi.</p>
        {previewZero&&<ActionForm className="form" action={createZeroCreditOrder} retryOnReconnect>
          <input type="hidden" name="owner_kind" value="person"/>
          <label>Credit paketi
            <select name="package_code" defaultValue={(packages||[])[0]?.code||''} required>
              {(packages||[]).map((x:any)=><option key={x.code} value={x.code}>{x.label} · 0,00 TL</option>)}
            </select>
          </label>
          <label>Ödeme yöntemi
            <select name="payment_method" defaultValue="debit_card" required>
              {personalMethods.map((x:any)=><option key={x.code} value={x.code}>{x.label}</option>)}
            </select>
          </label>
          <div className="wallet-zero-total"><span>Ödenecek toplam</span><strong>0,00 TL</strong></div>
          <button className="btn gold">Credit Al</button>
          <small className="muted">Tanıtım döneminde kişisel cüzdan için ücretsiz Credit yüklemesi bir kez kullanılabilir.</small>
        </ActionForm>}
      </article>

      <article className="card wallet-owner-card">
        <div className="section-heading"><span>ŞİRKET CÜZDANI</span><h2>{companyName||'Şirket hesabı yok'}</h2></div>
        {companyId?<>
          <strong className="wallet-balance">{Number(context.company_balance_credits||0).toLocaleString('tr-TR')} Credit</strong>
          <p className="muted">Business, Ticaret, İşlemler ve kurumsal tanıtım kullanımları için şirket Credit bakiyesi.</p>
          {canCompanyManage&&previewZero?<ActionForm className="form" action={createZeroCreditOrder} retryOnReconnect>
            <input type="hidden" name="owner_kind" value="company"/>
            <input type="hidden" name="company_id" value={companyId}/>
            <label>Credit paketi
              <select name="package_code" defaultValue={(packages||[])[0]?.code||''} required>
                {(packages||[]).map((x:any)=><option key={x.code} value={x.code}>{x.label} · 0,00 TL</option>)}
              </select>
            </label>
            <label>Ödeme yöntemi
              <select name="payment_method" defaultValue="debit_card" required>
                {companyMethods.map((x:any)=><option key={x.code} value={x.code}>{x.label}</option>)}
              </select>
            </label>
            <div className="wallet-zero-total"><span>Ödenecek toplam</span><strong>0,00 TL</strong></div>
            <button className="btn navy">Şirket Credit Al</button>
            <small className="muted">Şirket adına Credit yüklemek için Faturalama Yönetimi yetkisi gerekir. Tanıtım dönemi ücretsiz yükleme bir kez kullanılabilir.</small>
          </ActionForm>:<div className="notice permission-help">
  <b>Şirket cüzdanını yönetmek için Faturalama Yönetimi yetkisi gerekir.</b>
  <span>Bu yetkiyi şirket admini veya Ekip & Yetki yönetme yetkisi bulunan bir kullanıcı verir.</span>
  <div className="actions"><Link className="btn ghost" href="/firma#faturalama-yetkisi">Nasıl Yetki Verilir?</Link></div>
</div>}
        </>:<div className="empty-premium"><b>Bağlı şirket bulunamadı.</b><span>Şirket hesabı oluşturduğunuzda Business cüzdanı burada görünür.</span></div>}
      </article>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>ÖDEME YÖNTEMLERİ</span><h2>Hazır kanal mimarisi</h2></div>
      <div className="payment-method-grid">
        {(methods||[]).map((x:any)=><article key={x.code} className="payment-method-card">
          <span>{methodIcon[x.code]||x.channel}</span>
          <b>{x.label}</b>
          <p>{x.description}</p>
          <small>{x.commercial_enabled?'Ticari kullanım aktif':'0 TL modunda seçim yapılabilir · gerçek tahsilat kapalı'}</small>
        </article>)}
      </div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>VERGİ KURALI</span><h2>WEONDU vergi kararı nasıl verilir?</h2></div>
      <div className="grid2">
        <div><b>TÜRKİYE</b><p className="muted">Fatura ülkesi TÜRKİYE ise abonelik ve dijital platform ücretlerinde genel kural %20 KDV'dir.</p></div>
        <div><b>Yurt dışı</b><p className="muted">Yurt dışındaki işletmeye satılan genel WEONDU aboneliği/dijital erişim, müşterinin WEONDU üzerinden hangi ülkeyle ticaret yaptığı sorulmadan hizmet ihracı olarak değerlendirilir. İşleme bağlı komisyon ve aracılık gelirleri ayrıca sınıflandırılır.</p></div>
      </div>
    </section>

    <section className="grid2" style={{marginTop:16}}>
      <article className="card">
        <div className="section-heading"><span>FATURA BİLGİLERİ</span><h2>Kişisel</h2></div>
        <ActionForm className="form" action={saveBillingProfile}>
          <input type="hidden" name="owner_kind" value="person"/>
          <label>Ad / Fatura unvanı<input name="legal_name" defaultValue={personalProfile?.legal_name||profile.full_name||''} required/></label>
          <div className="grid2">
            <label>Vergi / T.C. bilgisi<input name="tax_number" defaultValue={personalProfile?.tax_number||''}/></label>
            <label>Vergi dairesi<input name="tax_office" defaultValue={personalProfile?.tax_office||''}/></label>
          </div>
          <label>Adres<textarea name="address" defaultValue={personalProfile?.address||''}/></label>
          <div className="grid2">
            <label>Şehir<input name="city" defaultValue={personalProfile?.city||''}/></label>
            <label>Ülke<input name="country" defaultValue={personalProfile?.country||'TÜRKİYE'} required/></label>
            <label>Fatura ülkesi
              <select name="billing_country_scope" defaultValue={personalProfile?.billing_country_scope||'turkiye'}>
                <option value="turkiye">TÜRKİYE</option>
                <option value="abroad">Yurt dışı</option>
              </select>
            </label>
            <label>Müşteri statüsü
              <select name="customer_tax_status" defaultValue={personalProfile?.customer_tax_status||'consumer'}>
                <option value="consumer">Bireysel / tüketici</option>
                <option value="business">İşletme / profesyonel</option>
              </select>
            </label>
            <label>Yabancı VAT / vergi numarası<input name="foreign_vat_number" defaultValue={personalProfile?.foreign_vat_number||''}/></label>
            <small className="muted">Abonelik vergisi için fatura ülkesi ve müşteri statüsü esas alınır. Kullanıcının WEONDU üzerinden hangi ülkeyle ticaret yaptığı sorulmaz.</small>
          </div>
          <label>Fatura e-postası<input name="billing_email" type="email" defaultValue={personalProfile?.billing_email||user.email||''} required/></label>
          <button className="btn ghost">Fatura Bilgilerini Kaydet</button>
        </ActionForm>
      </article>

      <article className="card">
        <div className="section-heading"><span>FATURA BİLGİLERİ</span><h2>{companyName||'Şirket'}</h2></div>
        {companyId&&canCompanyManage?<ActionForm className="form" action={saveBillingProfile}>
          <input type="hidden" name="owner_kind" value="company"/>
          <input type="hidden" name="company_id" value={companyId}/>
          <label>Şirket unvanı<input name="legal_name" defaultValue={companyProfile?.legal_name||companyName||''} required/></label>
          <div className="grid2">
            <label>VKN<input name="tax_number" defaultValue={companyProfile?.tax_number||''}/></label>
            <label>Vergi dairesi<input name="tax_office" defaultValue={companyProfile?.tax_office||''}/></label>
          </div>
          <label>Fatura adresi<textarea name="address" defaultValue={companyProfile?.address||''}/></label>
          <div className="grid2">
            <label>Şehir<input name="city" defaultValue={companyProfile?.city||''}/></label>
            <label>Ülke<input name="country" defaultValue={companyProfile?.country||'TÜRKİYE'} required/></label>
            <label>Fatura ülkesi
              <select name="billing_country_scope" defaultValue={companyProfile?.billing_country_scope||'turkiye'}>
                <option value="turkiye">TÜRKİYE</option>
                <option value="abroad">Yurt dışı</option>
              </select>
            </label>
            <label>Yabancı VAT / vergi numarası<input name="foreign_vat_number" defaultValue={companyProfile?.foreign_vat_number||''}/></label>
            <small className="muted">Şirket aboneliğinde müşterinin fatura ülkesi esas alınır. İşleme bağlı komisyon/aracılık bedelleri abonelikten ayrı vergilendirme akışına girer.</small>
          </div>
          <input type="hidden" name="customer_tax_status" value="business"/>
          <label>Fatura e-postası<input name="billing_email" type="email" defaultValue={companyProfile?.billing_email||user.email||''} required/></label>
          <button className="btn ghost">Şirket Fatura Bilgilerini Kaydet</button>
        </ActionForm>:<div className="notice permission-help">
  <b>Şirket fatura bilgilerini düzenlemek için Faturalama Yönetimi yetkisi gerekir.</b>
  <span>Yetkiniz yoksa şirket yöneticinizden bu yetkiyi isteyin.</span>
  <div className="actions"><Link className="btn ghost" href="/firma#faturalama-yetkisi">Yetki Verme Adımlarını Gör</Link></div>
</div>}
      </article>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>ÖDEME & BELGE GEÇMİŞİ</span><h2>Son işlemler</h2></div>
      {!(orders||[]).length?<div className="empty-premium"><b>Henüz Credit alımı yok.</b><span>İlk Credit işleminiz burada görünecek.</span></div>:<div className="operation-list">
        {(orders||[]).map((x:any)=><div className="operation-row" key={x.id}>
          <span className="operation-module">{x.owner_kind==='company'?'ŞİRKET':'KİŞİSEL'}</span>
          <div><b>{Number(x.credits).toLocaleString('tr-TR')} Credit · 0,00 TL</b><small>{methodIcon[x.payment_method]||x.payment_method} · {x.status==='completed_zero'?'Tamamlandı':x.status}</small></div>
          <small>{x.invoice_status==='not_required_zero_amount'?'0 TL · belge oluşturulmadı':'Fatura: '+x.invoice_status}</small>
          <em>{fmtDate(x.created_at)}</em>
        </div>)}
      </div>}
    </section>
  </main>
}
