'use client'
import {useMemo,useState} from 'react'
import ActionForm from '@/components/ActionForm'
import MediaPicker from '@/components/MediaPicker'
import type {ActionResult} from '@/lib/action-errors'

type PropertyGate={
  allowed?:boolean
  blockers?:string[]
  identity_status?:string
  membership_ok?:boolean
  kyb_status?:string
  company_signatory_status?:string
  representation_status?:string
  signature_status?:string
}
type Props={
  action:(state:ActionResult,data:FormData)=>Promise<ActionResult>
  initialKind:string
  initialCity:string
  propertyGate?:PropertyGate|null
}

const typeLabel:Record<string,string>={
  product:'Ürün',service:'Hizmet',distributorship:'Bayilik / Distribütörlük',investment:'Yatırım',
  technology:'Teknoloji / Patent',property:'Gayrimenkul',logistics:'Lojistik',procurement:'Satın Alma Talebi',other:'Diğer'
}
const commercialLabel:Record<string,string>={
  quote:'Teklif Al',fixed_price:'Sabit Fiyat',starting_from:'Başlangıç Fiyatı',negotiable:'Pazarlığa Açık',contact:'Görüşerek'
}
const kindLabel:Record<string,string>={
  goods_demand:'Ürün Arıyorum',goods_supply:'Ürün / Fırsat Sunuyorum',service_demand:'Hizmet Arıyorum',service_supply:'Hizmet Sunuyorum'
}

export default function OpportunityComposer({action,initialKind,initialCity,propertyGate}:Props){
  const [kind,setKind]=useState(initialKind)
  const [title,setTitle]=useState('')
  const [category,setCategory]=useState('')
  const [city,setCity]=useState(initialCity)
  const [country,setCountry]=useState('TÜRKİYE')
  const [presentationType,setPresentationType]=useState(initialKind==='goods_demand'||initialKind==='service_demand'?'procurement':initialKind==='service_supply'?'service':'product')
  const [commercialModel,setCommercialModel]=useState('quote')
  const [price,setPrice]=useState('')
  const [currency,setCurrency]=useState('USD')
  const [minimumOrder,setMinimumOrder]=useState('')
  const [minimumOrderUnit,setMinimumOrderUnit]=useState('adet')
  const [leadTime,setLeadTime]=useState('')
  const [targets,setTargets]=useState('')
  const [description,setDescription]=useState('')
  const [technicalRequirements,setTechnicalRequirements]=useState('')
  const [quantity,setQuantity]=useState('')
  const [unit,setUnit]=useState('adet')
  const [deliveryDate,setDeliveryDate]=useState('')
  const [offerDeadline,setOfferDeadline]=useState('')
  const [budgetMin,setBudgetMin]=useState('')
  const [budgetMax,setBudgetMax]=useState('')
  const [verificationNote,setVerificationNote]=useState('')
  const [hsCode,setHsCode]=useState('')
  const [originCountry,setOriginCountry]=useState('')
  const [exportMarkets,setExportMarkets]=useState('')
  const [manualSmartTags,setManualSmartTags]=useState('')

  const isSupply=kind==='goods_supply'||kind==='service_supply'
  const isDemand=kind==='goods_demand'||kind==='service_demand'
  const isGoods=kind==='goods_demand'||kind==='goods_supply'
  const requestQuality=useMemo(()=>{
    if(!isDemand)return null
    const breakdown=[
      ['Kategori',category.trim().length>=2?10:0,10],
      ['Başlık',title.trim().length>=12?10:title.trim().length>=3?5:0,10],
      ['Açıklama',description.trim().length>=120?15:description.trim().length>=60?10:0,15],
      ['Teknik kapsam',technicalRequirements.trim().length>=40?20:technicalRequirements.trim().length>=15?10:0,20],
      ['Miktar / kapsam',(quantity&&unit)||leadTime?10:0,10],
      ['Teslim tarihi',deliveryDate?10:0,10],
      ['Teklif son tarihi',offerDeadline?5:0,5],
      ['Bütçe',budgetMin&&budgetMax?10:(budgetMin||budgetMax)?5:0,10],
      ['Doğrulama notu',verificationNote.trim().length>=10?5:0,5]
    ] as [string,number,number][]
    return {score:breakdown.reduce((a,x)=>a+x[1],0),breakdown}
  },[isDemand,category,title,description,technicalRequirements,quantity,unit,leadTime,deliveryDate,offerDeadline,budgetMin,budgetMax,verificationNote])
  const smartTags=useMemo(()=>{
    const tags:string[]=[]
    const add=(value:string)=>{const v=value.trim();if(v&&!tags.some(x=>x.toLocaleLowerCase('tr-TR')===v.toLocaleLowerCase('tr-TR')))tags.push(v)}
    add(kindLabel[kind]||'')
    add(typeLabel[presentationType]||'')
    add(category)
    if(hsCode){add('HS '+hsCode.replace(/\D/g,'').slice(0,4));if(hsCode.replace(/\D/g,'').length>=6)add('HS '+hsCode.replace(/\D/g,'').slice(0,6))}
    add(country);add(city)
    if(originCountry)add('Menşe: '+originCountry)
    if(commercialModel)add(commercialLabel[commercialModel]||'')
    if(Number(leadTime)>0&&Number(leadTime)<=7)add('Hızlı Termin')
    else if(Number(leadTime)>7&&Number(leadTime)<=30)add('30 Gün İçinde')
    if(verificationNote.trim())add('Belge / Doğrulama')
    targets.split(',').map(x=>x.trim()).filter(Boolean).forEach(add)
    exportMarkets.split(',').map(x=>x.trim()).filter(Boolean).forEach(x=>add('İhracat: '+x))
    manualSmartTags.split(',').map(x=>x.trim()).filter(Boolean).slice(0,8).forEach(add)
    return tags.slice(0,24)
  },[kind,presentationType,category,hsCode,country,city,originCountry,commercialModel,leadTime,verificationNote,targets,exportMarkets,manualSmartTags])

  const priceText=useMemo(()=>{
    if(!isSupply)return 'Teklif / eşleşme sonrası'
    if(commercialModel==='fixed_price'&&price)return new Intl.NumberFormat('tr-TR').format(Number(price))+' '+currency
    if(commercialModel==='starting_from'&&price)return new Intl.NumberFormat('tr-TR').format(Number(price))+' '+currency+'’den başlayan'
    return commercialLabel[commercialModel]||'Teklif Al'
  },[isSupply,commercialModel,price,currency])

  return <div className="opportunity-composer">
    <ActionForm className="form opportunity-editor" action={action}>
      <section className="composer-section">
        <div className="composer-section-head"><span>01</span><div><b>Sunum / Talep Türü</b><small>Kayıt tipini ve ticari bağlamı belirleyin.</small></div></div>
        <div className="grid2">
          <label>Fırsat türü<select name="kind" value={kind} onChange={e=>{const v=e.target.value;setKind(v);if(v==='goods_demand'||v==='service_demand')setPresentationType('procurement');else if(v==='service_supply')setPresentationType('service')}}>
            <option value="goods_demand">Ürün Arıyorum</option>
            <option value="goods_supply">Ürün / Fırsat Sunuyorum</option>
            <option value="service_demand">Hizmet Arıyorum</option>
            <option value="service_supply">Hizmet Sunuyorum</option>
          </select></label>
          <label>Sunum türü<select name="presentation_type" value={presentationType} onChange={e=>setPresentationType(e.target.value)}>
            <option value="product">Ürün</option><option value="service">Hizmet</option><option value="distributorship">Bayilik / Distribütörlük</option>
            <option value="investment">Yatırım</option><option value="technology">Teknoloji / Patent</option><option value="property">Gayrimenkul</option>
            <option value="logistics">Lojistik</option><option value="procurement">Satın Alma Talebi</option><option value="other">Diğer</option>
          </select></label>
        </div>
      </section>

      {presentationType==='property'&&<section className={'composer-section property-gate '+(propertyGate?.allowed?'ready':'blocked')}>
        <div className="composer-section-head"><span>GY</span><div><b>Ticari Gayrimenkul Doğrulama Kapısı</b><small>Gayrimenkul yayını için kimlik, şirket kaydı ve temsil yetkisi zorunludur.</small></div></div>
        <div className="property-gate-grid">
          <span className={propertyGate?.identity_status==='clear'?'ok':''}>Kimlik</span>
          <span className={propertyGate?.membership_ok?'ok':''}>Şirket Üyeliği</span>
          <span className={propertyGate?.kyb_status==='clear'?'ok':''}>Şirket / KYB</span>
          <span className={propertyGate?.company_signatory_status==='clear'?'ok':''}>Şirket İmza Yapısı</span>
          <span className={propertyGate?.representation_status==='clear'?'ok':''}>Temsil Yetkisi</span>
        </div>
        {propertyGate?.allowed
          ?<div className="okbox">Ticari gayrimenkul yayını için zorunlu doğrulamalar tamam.</div>
          :<div className="warningbox"><b>Yayın kapalı.</b> {(propertyGate?.blockers||['Zorunlu doğrulamalar tamamlanmalı']).join(' · ')}</div>}
      </section>}

      <section className="composer-section">
        <div className="composer-section-head"><span>02</span><div><b>Temel Bilgiler</b><small>Keşfet kartında ve detay sayfasında kullanılacak ana bilgiler.</small></div></div>
        <div className="grid2">
          <label>Başlık<input name="title" required maxLength={220} value={title} onChange={e=>setTitle(e.target.value)} placeholder={isSupply?'Örn. Avrupa pazarı için endüstriyel ambalaj üretimi':'Örn. 20.000 adet gıda uyumlu cam şişe aranıyor'}/></label>
          <label>Kategori<input name="category" required maxLength={120} value={category} onChange={e=>setCategory(e.target.value)} placeholder="Makine, ambalaj, lojistik, teknoloji..."/></label>
          <label>Ülke<input name="country" required maxLength={100} value={country} onChange={e=>setCountry(e.target.value)}/></label>
          <label>Şehir<input name="city" required maxLength={100} value={city} onChange={e=>setCity(e.target.value)}/></label>
          <label>Miktar<input name="quantity" type="number" min="0.001" step="0.001" value={quantity} onChange={e=>setQuantity(e.target.value)} placeholder="İsteğe bağlı"/></label>
          <label>Birim<select name="unit" value={unit} onChange={e=>setUnit(e.target.value)}><option>adet</option><option>kg</option><option>ton</option><option>metre</option><option>m²</option><option>lot</option><option>palet</option><option>hizmet</option><option>proje</option></select></label>
        </div>
        <label>Açıklama<textarea name="description" required maxLength={8000} value={description} onChange={e=>setDescription(e.target.value)} placeholder="Teknik özellikler, kapasite, standartlar, kullanım alanı, rekabet avantajı, teslim koşulları ve önemli kriterler..."/></label>
        {isDemand&&<label>Teknik kapsam / şartname<textarea name="technical_requirements" maxLength={5000} value={technicalRequirements} onChange={e=>setTechnicalRequirements(e.target.value)} placeholder="Malzeme standardı, ölçü, tolerans, kalite standardı, hizmet kapsamı, kabul kriteri veya diğer zorunlu teknik koşullar..."/></label>}
      </section>

      <section className="composer-section">
        <div className="composer-section-head"><span>03</span><div><b>Ticari Model</b><small>Fiyat ve minimum sipariş gibi koşulları yapılandırın.</small></div></div>
        <div className="grid2">
          <label>Ticari model<select name="commercial_model" value={commercialModel} onChange={e=>setCommercialModel(e.target.value)}>
            <option value="quote">Teklif Al</option><option value="fixed_price">Sabit Fiyat</option><option value="starting_from">Başlangıç Fiyatı</option>
            <option value="negotiable">Pazarlığa Açık</option><option value="contact">Görüşerek</option>
          </select></label>
          <label>Para birimi<select name="currency" value={currency} onChange={e=>setCurrency(e.target.value)}><option value="USD">USD</option><option value="EUR">EUR</option><option value="TRY">TL</option><option value="GBP">GBP</option></select></label>
          <label>Fiyat<input name="price" type="number" min="0.01" step="0.01" value={price} onChange={e=>setPrice(e.target.value)} placeholder={['fixed_price','starting_from'].includes(commercialModel)?'Zorunlu':'İsteğe bağlı'}/></label>
          <label>Minimum sipariş / hacim<input name="minimum_order" type="number" min="0.001" step="0.001" value={minimumOrder} onChange={e=>setMinimumOrder(e.target.value)} placeholder="İsteğe bağlı"/></label>
          <label>Minimum sipariş birimi<input name="minimum_order_unit" maxLength={40} value={minimumOrderUnit} onChange={e=>setMinimumOrderUnit(e.target.value)}/></label>
          <label>Termin (gün)<input name="lead_time_days" type="number" min="0" max="3650" value={leadTime} onChange={e=>setLeadTime(e.target.value)} placeholder="İsteğe bağlı"/></label>
          <label>Teslim / hizmet tarihi<input name="delivery_date" type="date" value={deliveryDate} onChange={e=>setDeliveryDate(e.target.value)}/></label>
          <label>Teklif son tarihi<input name="offer_deadline" type="date" value={offerDeadline} onChange={e=>setOfferDeadline(e.target.value)}/></label>
          {isDemand&&<label>Asgari bütçe<input name="budget_min" type="number" min="0.01" step="0.01" value={budgetMin} onChange={e=>setBudgetMin(e.target.value)} placeholder="İsteğe bağlı"/></label>}
          {isDemand&&<label>Azami bütçe<input name="budget_max" type="number" min="0.01" step="0.01" value={budgetMax} onChange={e=>setBudgetMax(e.target.value)} placeholder="İsteğe bağlı"/></label>}
        </div>
        <label>Hedef pazarlar<input name="target_markets" maxLength={1000} value={targets} onChange={e=>setTargets(e.target.value)} placeholder="Almanya, Körfez, Kuzey Afrika, TÜRKİYE... (virgülle ayırın)"/></label>
      </section>

      <section className="composer-section">
        <div className="composer-section-head"><span>04</span><div><b>Medya ve Doğrulama</b><small>İlk medya kapak olur. Belge ve doğrulama bilgisini açıkça belirtin.</small></div></div>
        <MediaPicker bucket="opportunity-media"/>
        {isGoods&&<div className="trade-data-entry">
          <div className="composer-section-head"><span>GT</span><div><b>Dış Ticaret Veri Katmanı</b><small>Ürünün HS/GTİP kimliği ile menşe ve ihracat pazarlarını yapılandırın. Dış kaynak doğrulaması ayrıca gösterilir.</small></div></div>
          <div className="grid2">
            <label>HS / GTİP kodu<input name="hs_code" inputMode="numeric" value={hsCode} onChange={e=>setHsCode(e.target.value)} placeholder="Örn. 842139 veya 842139259000"/></label>
            <label>Menşe ülkesi<input name="origin_country" value={originCountry} onChange={e=>setOriginCountry(e.target.value)} placeholder="Örn. TÜRKİYE"/></label>
          </div>
          {kind==='goods_supply'&&<label>Fiilen ihracat yapılan pazarlar (virgülle)<input name="export_markets" value={exportMarkets} onChange={e=>setExportMarkets(e.target.value)} placeholder="Almanya, Fransa, Suudi Arabistan"/></label>}
          <p className="muted">Bu alanlar firma beyanıdır. Lisanslı API, kamu kaydı veya WEONDU doğrulamasıyla gelen dış ticaret sinyalleri ayrı güven katmanında gösterilir.</p>
        </div>}
                <label>Doğrulama / belge notu<textarea name="verification_note" maxLength={1200} value={verificationNote} onChange={e=>setVerificationNote(e.target.value)} placeholder="Örn. ISO 9001 belgesi mevcut, CE dokümanı paylaşılabilir, kapasite raporu doğrulanabilir..."/></label>
      </section>

      <section className="composer-section smarttag-lite-editor">
        <div className="composer-section-head"><span>ST</span><div><b>SmartTag Lite</b><small>WEONDU yapılandırılmış alanlardan açıklanabilir etiketleri otomatik üretir; isterseniz en fazla 8 ek etiket ekleyebilirsiniz.</small></div></div>
        <label>Ek SmartTag'ler<input name="smart_tags" maxLength={500} value={manualSmartTags} onChange={e=>setManualSmartTags(e.target.value)} placeholder="Örn. gıda uyumlu, OEM, hızlı teslim, özel üretim (virgülle ayırın)"/></label>
        <div className="smarttag-preview">{smartTags.length?smartTags.map(tag=><span key={tag}>{tag}</span>):<em>Formu doldurdukça SmartTag'ler burada oluşur.</em>}</div>
        <p className="muted">SmartTag'ler Keşfet aramasında ve iç havuz eşleşmesinde kullanılır; nihai etiket seti sunucu tarafında yeniden üretilir.</p>
      </section>

      {requestQuality&&<section className={'request-quality '+(requestQuality.score>=60?'ready':'needs-work')}>
        <div className="request-quality-head"><div><span>TALEP KALİTE PUANI</span><strong>{requestQuality.score}<small>/95 + medya 5</small></strong></div><b>{requestQuality.score>=60?'Yayın eşiği sağlandı':'Yayın için en az 60 puan gerekir'}</b></div>
        <div className="request-quality-grid">{requestQuality.breakdown.map(([label,pts,max])=><div key={label}><span>{label}</span><b>{pts}/{max}</b></div>)}</div>
        <p>WEONDU yayın sırasında puanı sunucu tarafında yeniden hesaplar. Yüklenen en az bir medya/teknik belge +5 puan ekler; düşük kaliteli talepler yayınlanmaz.</p>
      </section>}
      <div className="notice">Keşfet'te firma adı, telefon, tam adres ve özel iletişim bilgileri yayınlanmaz. Hassas bilgiler eşleşme ve işlem aşamasında yetkili taraflara açılır.</div>
      <button className="btn gold composer-publish" disabled={presentationType==='property'&&!propertyGate?.allowed}>{presentationType==='property'&&!propertyGate?.allowed?'Doğrulamalar Tamamlanmalı':'Yayınla'}</button>
    </ActionForm>

    <aside className="composer-preview">
      <div className="composer-preview-sticky">
        <div className="eyebrow">CANLI ÖNİZLEME</div>
        <div className="preview-card">
          <div className="preview-cover"><span>{typeLabel[presentationType]||'WEONDU'}</span><b>{category||'Kategori'}</b></div>
          <div className="preview-copy">
            <span className="preview-kind">{kindLabel[kind]}</span>
            <h3>{title||'Başlığınız burada görünecek'}</h3>
            <p>{description||'Açıklamanızın ilk bölümü burada önizlenir.'}</p>
            <div className="preview-meta"><span>⌖ {city||'Şehir'}, {country||'Ülke'}</span><strong>{priceText}</strong></div>
            {minimumOrder&&<div className="preview-note">Min. {minimumOrder} {minimumOrderUnit}</div>}
            {leadTime&&<div className="preview-note">Termin: {leadTime} gün</div>}
            {targets&&<div className="preview-tags">{targets.split(',').map(x=>x.trim()).filter(Boolean).slice(0,4).map(x=><span key={x}>{x}</span>)}</div>}
            {!!smartTags.length&&<div className="preview-tags smarttag-card-tags">{smartTags.slice(0,4).map(x=><span key={x}>#{x}</span>)}</div>}
          </div>
        </div>
        <div className="preview-guide"><b>Yayın kontrolü</b><span>1. Teknik kapsamı netleştirin</span><span>2. Teslim ve bütçe koşullarını girin</span><span>3. Medya / belge ekleyin</span><span>4. Kalite eşiğini geçip yayınlayın</span></div>
      </div>
    </aside>
  </div>
}
