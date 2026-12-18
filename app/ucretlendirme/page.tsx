import type {Metadata} from 'next'
import Link from 'next/link'
import {PRICING} from '@/lib/pricing'
import {createClient} from '@/lib/supabase/server'

export const metadata:Metadata={
  title:'Ücretlendirme',
  description:'WEONDU özel açılış dönemi ve ücretlendirme modeli.'
}

const money=(v:number)=>new Intl.NumberFormat('en-US',{maximumFractionDigits:0}).format(v)

export default async function PricingPage(){
  const supabase=await createClient()
  const {data:rows}=await supabase.rpc('public_pricing_snapshot')
  const live=(rows as any[])?.[0]||null
  const earlyAccess=live?.mode!=='commercial'
  const businessMonthly=Number(live?.business_monthly_usd??PRICING.businessAccess.monthlyUsd)
  const businessYearly=Number(live?.business_yearly_usd??PRICING.businessAccess.yearlyUsd)
  const businessUsers=Number(live?.business_included_users??PRICING.businessAccess.includedUsers)
  const unlimitedMonthly=Number(live?.unlimited_monthly_usd??PRICING.unlimitedDigital.monthlyUsd)
  const unlimitedYearly=Number(live?.unlimited_yearly_usd??PRICING.unlimitedDigital.yearlyUsd)
  const unlimitedUsers=Number(live?.unlimited_included_users??PRICING.unlimitedDigital.includedUsers)
  const creditUsd=Number(live?.credit_usd??PRICING.credit.listValueUsd)
  const creditMin=Number(live?.credit_typical_min??PRICING.credit.typicalMin)
  const creditMax=Number(live?.credit_typical_max??PRICING.credit.typicalMax)
  const highValueThreshold=Number(live?.high_value_threshold_usd??1000000)
  const highValueCap=Number(live?.high_value_credit_cap??PRICING.credit.highValueCap)

  return <main className="wrap pricing-page">
    <section className="notice" style={{marginBottom:16}}>
      <b>Kasım sonuna kadar WEONDU’da her şey ücretsiz!</b>
      <span>Hemen keşfedin, profilinizi oluşturun, fırsatları inceleyin ve WEONDU’nun sunduğu imkânlardan hiçbir ücret ödemeden yararlanın. Kasım sonuna kadar hiçbir ücret alınmaz ve gerçek ödeme işlemi yapılmaz.</span>
    </section>
    <section className="pricing-hero">
      <div>
        <span className="platform-kicker">WEONDU ÜCRETLENDİRME</span>
        <h1>Giriş kolay. Kullanım arttıkça ölçeklenen sade model.</h1>
        <p>WEONDU, Buyer / Personal katmanında ücretsiz giriş; kurumsal kullanımda düşük sabit erişim + WEONDU Credit; yoğun kullanımda ise sınırsız dijital paket esasına dayanan hibrit bir model kullanır.</p>
      </div>
      <aside className="pricing-early-access">
        <span>{earlyAccess?PRICING.earlyAccess.label:'TİCARİ DÖNEM'}</span>
        <strong>{earlyAccess?PRICING.earlyAccess.title:'WEONDU ticari ücretlendirmesi aktif'}</strong>
        <p>{earlyAccess?PRICING.earlyAccess.description:'Paket, Credit ve kullanım bedelleri aşağıdaki güncel değerlerle uygulanır.'}</p>
        <Link className="btn gold" href="/auth/signup">{earlyAccess?'Ücretsiz Hesap Aç':'Hesap Aç'}</Link>
      </aside>
    </section>

    <section className="pricing-grid" aria-label="WEONDU ücretlendirme seçenekleri">
      <article className="pricing-card">
        <div className="pricing-card-head">
          <span>01 · GİRİŞ</span>
          <h2>{PRICING.buyerPersonal.name}</h2>
          <div className="pricing-price"><strong>$0</strong><small>temel erişim</small></div>
        </div>
        <p>{PRICING.buyerPersonal.description}</p>
        <ul>
          <li>Keşfet ve Akış erişimi</li>
          <li>WEONDU Work profesyonel profil ve başvuru akışı</li>
          <li>Temel ağ ve fırsat görünürlüğü</li>
          <li>Özel açılış döneminde Faz 1 platform kullanımı</li>
        </ul>
      </article>

      <article className="pricing-card featured">
        <div className="pricing-card-head">
          <span>02 · KURUMSAL</span>
          <h2>{PRICING.businessAccess.name}</h2>
          <div className="pricing-price"><strong>${money(businessMonthly)} + KDV</strong><small>/ ay</small></div>
          <div className="pricing-yearly">${money(businessYearly)} + KDV / yıl</div>
        </div>
        <p>{PRICING.businessAccess.description}</p>
        <ul>
          <li>{businessUsers} kullanıcı için</li>
          <li>Şirket Merkezi ve kurumsal yetki yapısı</li>
          <li>Yapılandırılmış talep ve sunum oluşturma</li>
          <li>Tedarik Projesi, kısa liste ve kayıtlı arama</li>
          <li>Teklif karşılaştırma ve BAFO akışı</li>
          <li>İşlem Odası Lite ve Connect Lite</li>
        </ul>
        <small className="pricing-footnote">Krediye bağlı ticari aksiyonlar paket ücretinden ayrı tüketilebilir.</small>
      </article>

      <article className="pricing-card">
        <div className="pricing-card-head">
          <span>03 · YOĞUN KULLANIM</span>
          <h2>{PRICING.unlimitedDigital.name}</h2>
          <div className="pricing-price"><strong>${money(unlimitedMonthly)} + KDV</strong><small>/ ay</small></div>
          <div className="pricing-yearly">${money(unlimitedYearly)} + KDV / yıl</div>
        </div>
        <p>{PRICING.unlimitedDigital.description}</p>
        <ul>
          <li>{unlimitedUsers} kullanıcı için</li>
          <li>Business Access kapsamı</li>
          <li>Platform içi dijital kullanımda genişletilmiş sınırsızlık</li>
          <li>Yoğun talep, teklif ve sourcing kullanımı için öngörülebilir maliyet</li>
          <li>Adil kullanım ve platform güvenlik kuralları geçerlidir</li>
        </ul>
        <small className="pricing-footnote">İnsan destekli hizmet, reklam/boost, üçüncü taraf hizmet bedelleri ve olağandışı API kullanımı dahil değildir.</small>
      </article>
    </section>

    <section className="card" style={{marginBottom:18}}>
      <div className="section-heading"><span>VERGİLENDİRME</span><h2>Fiyatlara vergi nasıl uygulanır?</h2></div>
      <div className="grid2">
        <article><b>TÜRKİYE</b><p>Gösterilen abonelik ve dijital platform fiyatları net liste fiyatıdır; TÜRKİYE müşterilerinde yürürlükteki KDV ayrıca hesaplanır.</p></article>
        <article><b>Yurt dışı</b><p>Yurt dışındaki işletmelere satılan genel WEONDU aboneliği ve dijital platform erişimi, müşterinin WEONDU üzerinden hangi ülkelerle ticaret yaptığına bakılmaksızın ayrı bir hizmet olarak değerlendirilir. İşleme bağlı komisyon, aracılık ve başarı primi ise işlem bağlantısına göre ayrıca vergilendirilir.</p></article>
      </div>
      <small className="pricing-footnote"><b>TÜRKİYE:</b> liste fiyatlarına yürürlükteki KDV ayrıca eklenir. <b>Yurt dışı B2B:</b> hizmet ihracı şartları oluştuğunda TÜRKİYE KDV'si hesaplanmaz. İşleme bağlı komisyon/aracılık gelirleri ayrıca değerlendirilir. Yurt dışı bireysel müşterilerde ilgili ülkenin VAT/GST kuralları ayrıca kontrol edilir.</small>
    </section>

    <section className="pricing-credit-card">
      <div>
        <span className="platform-kicker">KULLANIM BİRİMİ</span>
        <h2>{PRICING.credit.label}</h2>
        <p>{PRICING.credit.description}</p>
      </div>
      <div className="pricing-credit-value">
        <strong>1 Credit</strong>
        <span>≈ $<b>{creditUsd}</b> liste değeri</span>
      </div>
      <div className="pricing-credit-principles">
        <span>Premium ticari kullanımda tipik aralık {creditMin}–{creditMax} Credit</span>
        <span>${money(highValueThreshold)}+ yüksek hacimli işlemlerde Credit tavanı {highValueCap}</span>
        <span>API çağrısı başına gizli ücret yok</span>
        <span>Kredi tüketimi aksiyondan önce görünür</span>
        <span>Kullanılmayan özellik için zorunlu paket yükseltme yok</span>
      </div>
    </section>

    <section className="pricing-boundaries">
      <div className="section-heading"><span>ŞEFFAFLIK</span><h2>Neler paket fiyatına dahil değildir?</h2></div>
      <div className="pricing-boundary-grid">
        <article><b>Üçüncü taraf giderleri</b><p>Escrow/emanet, banka, sigorta, lojistik, denetim ve benzeri harici hizmet bedelleri sağlayıcısına aittir.</p></article>
        <article><b>İnsan emeği yoğun hizmetler</b><p>Özel danışmanlık, manuel operasyon veya ayrı uzmanlık gerektiren hizmetler dijital paket kapsamında değildir.</p></article>
        <article><b>Reklam ve görünürlük</b><p>Kurumsal reklam, sponsorlu görünürlük ve boost ürünleri üyelikten bağımsız fiyatlandırılabilir.</p></article>
        <article><b>Haricî ödeme</b><p>Faz 1'de WEONDU ödeme tahsil etmez; tarafların dışarıda yaptığı ödeme için durum, teyit ve kanıt kaydı tutulur.</p></article>
      </div>
    </section>

    <section className="pricing-final-cta">
      <div><span>ŞU ANDA</span><h2>{earlyAccess?'Özel açılış dönemi devam ediyor.':'Ticari ücretlendirme aktif.'}</h2><p>{earlyAccess?'Kasım sonuna kadar Faz 1 kapsamındaki platform özelliklerinden ücretsiz yararlanabilirsiniz. Ücretlendirmeye geçiş tarihi ve koşulları önceden, açık ve şeffaf biçimde duyurulur.':'Güncel paket ve Credit değerleri bu sayfada yönetim panelindeki değerlerle eş zamanlı gösterilir.'}</p></div>
      <div className="actions">
        <Link className="btn gold" href="/auth/signup">Hesap Aç</Link>
        <Link className="btn ghost" href="/kesfet">Keşfet</Link>
      </div>
    </section>
  </main>
}
