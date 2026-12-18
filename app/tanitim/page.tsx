import ActionForm from '@/components/ActionForm'
import {createAdvertisingCampaign,setAdvertisingCampaignState} from '@/app/actions/advertising'
import {requireUser} from '@/lib/auth'
import {fmtDate} from '@/lib/utils'

const statusLabel:Record<string,string>={
  draft:'Taslak',pending_review:'İnceleme Bekliyor',active:'Aktif',paused:'Duraklatıldı',
  completed:'Tamamlandı',rejected:'Reddedildi',cancelled:'İptal'
}
const productLabel:Record<string,string>={boost:'Öne Çıkar',targeted:'Hedefli Tanıtım',sponsorship:'Sponsorluk'}

export default async function PromotionCenter(){
  const {supabase,user,profile}=await requireUser()
  const [{data:member},{data:products},{data:settings},{data:personalWallet},{data:personalProfile},{data:personalPosts}]=await Promise.all([
    supabase.from('company_members').select('company_id').eq('user_id',user.id).limit(1).maybeSingle(),
    supabase.from('advertising_products').select('*').eq('is_active',true).order('sort_order'),
    supabase.from('advertising_settings').select('mode').eq('id',1).maybeSingle(),
    supabase.from('personal_credit_wallets').select('balance_credits').eq('user_id',user.id).maybeSingle(),
    supabase.from('professional_profiles').select('user_id,headline').eq('user_id',user.id).maybeSingle(),
    supabase.from('content_posts').select('id,title,company_id,author_kind').eq('author_user_id',user.id).eq('status','published').order('published_at',{ascending:false}).limit(100)
  ])

  const companyId=(member as any)?.company_id as string|undefined
  const [{data:company},{data:companyWallet},{data:marketPosts},{data:jobs},{data:campaigns}]=await Promise.all([
    companyId?supabase.from('companies').select('id,name').eq('id',companyId).maybeSingle():Promise.resolve({data:null} as any),
    companyId?supabase.from('company_credit_wallets').select('balance_credits').eq('company_id',companyId).maybeSingle():Promise.resolve({data:null} as any),
    companyId?supabase.from('market_posts').select('id,title').eq('company_id',companyId).eq('status','active').order('published_at',{ascending:false}).limit(100):Promise.resolve({data:[]} as any),
    companyId?supabase.from('job_postings').select('id,title').eq('company_id',companyId).eq('status','published').order('published_at',{ascending:false}).limit(100):Promise.resolve({data:[]} as any),
    companyId
      ?supabase.from('ad_campaigns').select('*').or('owner_user_id.eq.'+user.id+',owner_company_id.eq.'+companyId).order('created_at',{ascending:false}).limit(100)
      :supabase.from('ad_campaigns').select('*').eq('owner_user_id',user.id).order('created_at',{ascending:false}).limit(100)
  ])

  const previewMode=settings?.mode==='preview'
  const businessContent=(personalPosts||[]).filter((x:any)=>x.company_id===companyId)
  const personalContent=(personalPosts||[]).filter((x:any)=>!x.company_id||x.author_kind==='professional')
  const businessSubjects=[
    ...(company?[{value:'company:'+company.id,label:'Şirket · '+company.name}]:[]),
    ...(marketPosts||[]).map((x:any)=>({value:'market_post:'+x.id,label:'Ticaret · '+x.title})),
    ...businessContent.map((x:any)=>({value:'content_post:'+x.id,label:'Akış · '+x.title})),
    ...(jobs||[]).map((x:any)=>({value:'job_posting:'+x.id,label:'Work ilanı · '+x.title}))
  ]
  const personalSubjects=[
    ...(personalProfile?[{value:'professional_profile:'+user.id,label:'Profesyonel profil · '+personalProfile.headline}]:[]),
    ...personalContent.map((x:any)=>({value:'content_post:'+x.id,label:'Gönderi · '+x.title}))
  ]

  const metrics=await Promise.all((campaigns||[]).map(async(c:any)=>{
    const [{data},{data:effectiveSpend}]=await Promise.all([
      supabase.rpc('my_ad_campaign_metrics',{p_campaign:c.id}),
      supabase.rpc('my_ad_campaign_effective_spend',{p_campaign:c.id})
    ])
    const row={...((data as any[])?.[0]||{}),effective_spend:Number(effectiveSpend||0)}
    return [c.id,row] as const
  }))
  const metricMap=new Map(metrics)

  const CampaignForm=({owner,subjects}:{owner:'company'|'person',subjects:{value:string,label:string}[]})=>
    <ActionForm className="form" action={createAdvertisingCampaign}>
      <input type="hidden" name="owner_kind" value={owner}/>
      <label>Tanıtılacak kayıt<select name="subject" required defaultValue=""><option value="" disabled>Seçin</option>{subjects.map(x=><option value={x.value} key={x.value}>{x.label}</option>)}</select></label>
      <div className="grid2">
        <label>Ürün<select name="product_code" defaultValue="boost">{(products||[]).map((x:any)=><option value={x.code} key={x.code}>{x.name}</option>)}</select></label>
        <label>Kampanya adı<input name="name" minLength={3} maxLength={160} required placeholder="Örn. Almanya CNC alıcıları"/></label>
        <label>Hedef<select name="objective" defaultValue="qualified_visit"><option value="visibility">Görünürlük</option><option value="qualified_visit">Nitelikli ziyaret</option><option value="connect">Connect</option><option value="offer">Teklif</option><option value="application">Başvuru</option><option value="transaction">İşlem</option></select></label>
        <label>Süre · gün<input name="days" type="number" min="1" max="365" defaultValue="7" required/></label>
        <label>{previewMode?'Deneme limiti · Credit karşılığı':'Bütçe · Credit'}<input name="budget_credits" type="number" min="1" max="10000000" defaultValue="100"/><small>{previewMode?'Bu değer ölçüm ve limit içindir; ücretsiz dönemde Credit düşülmez ve tahsilat yapılmaz.':'Öne Çıkar’da süre tarifesi esas alınır; diğerlerinde bütçe kullanılır.'}</small></label>
      </div>
      <fieldset><legend>Gösterim alanları</legend><div className="check-grid">
        <label className="checkline"><input type="checkbox" name="placements" value="discover" defaultChecked/> Keşfet</label>
        <label className="checkline"><input type="checkbox" name="placements" value="feed" defaultChecked/> Akış</label>
        <label className="checkline"><input type="checkbox" name="placements" value="search"/> Arama</label>
        <label className="checkline"><input type="checkbox" name="placements" value="work"/> Work</label>
      </div></fieldset>
      <div className="grid2">
        <label>Ülkeler<input name="target_countries" placeholder="TÜRKİYE, Almanya"/></label>
        <label>Şehirler<input name="target_cities" placeholder="İstanbul, Bursa"/></label>
        <label>Sektörler<input name="target_sectors" placeholder="Makine, Ambalaj"/></label>
        <label>Kategoriler<input name="target_categories" placeholder="CNC, Endüstriyel ambalaj"/></label>
      </div>
      <label>Anahtar kelimeler<input name="target_keywords" placeholder="cnc, torna, tedarik"/></label>
      <button className="btn gold">Kampanyayı Oluştur</button>
    </ActionForm>

  return <main className="wrap">
    <section className="platform-hero">
      <div><span className="platform-kicker">WEONDU TANITIM & GÖRÜNÜRLÜK</span><h1>İş değerini hızlandırın.</h1><p>{previewMode?'Kasım sonuna kadar tanıtım kullanımı ücretsizdir. Öne Çıkar ve Hedefli Tanıtım gerçek kullanıcı davranışlarıyla ölçülür; Sponsorluk yalnız yönetim onayıyla açılır. Ücretsiz görünürlük güven, doğrulama veya ticari karar puanı sağlamaz.':'Öne Çıkar, Hedefli Tanıtım ve Sponsorluk tek merkezde. Credit görünürlük satın alır; güven, doğrulama ve ticari karar puanları satın alınamaz.'}</p></div>
      <div className="hero-mini-stats"><span><b>{companyWallet?.balance_credits||0}</b> Şirket Credit</span><span><b>{personalWallet?.balance_credits||0}</b> Kişisel Credit</span></div>
    </section>

    {previewMode&&<div className="notice"><b>Ücretsiz tanıtım dönemi aktif.</b> Kasım sonuna kadar kampanya oluştururken Credit düşülmez ve gerçek tahsilat yapılmaz. Hesap başına aynı anda en fazla 3 aktif/incelemede kampanya kullanılabilir.</div>}
    {profile.role==='admin'&&<div className="notice"><b>Platform sahibi hesabı reklam satın alamaz.</b> Yönetim ve denetim ayrımı korunur. Kampanya testi için normal Business veya Work hesabı kullanılır.</div>}

    <section className="grid3" style={{marginTop:16}}>
      {(products||[]).map((p:any)=><article className="card" key={p.code}><span className="platform-kicker">{p.billing_model==='fixed_daily'?'SÜRE BAZLI':p.billing_model==='qualified_click'?'PERFORMANS':'PAKET'}</span><h2>{p.name}</h2><p>{p.description}</p><b>{previewMode?(p.code==='sponsorship'?'Ücretsiz dönem · yönetim onaylı':'Ücretsiz dönem · tahsilat yok'):(p.base_credits+' Credit '+(p.billing_model==='fixed_daily'?'/ gün':p.billing_model==='qualified_click'?'/ nitelikli tıklama':'taban'))}</b></article>)}
    </section>

    {profile.role!=='admin'&&<section className="grid2" style={{marginTop:16}}>
      <div className="card"><div className="section-heading"><span>BUSINESS</span><h2>Şirket Tanıtımı</h2></div>
        {!companyId?<p className="muted">Business kampanyası için bir şirkete bağlı olmanız gerekir.</p>:!businessSubjects.length?<p className="muted">Tanıtılabilecek aktif şirket kaydı bulunamadı.</p>:<CampaignForm owner="company" subjects={businessSubjects}/>}
      </div>
      <div className="card"><div className="section-heading"><span>WORK / KİŞİSEL</span><h2>Profesyonel Tanıtım</h2></div>
        {!personalSubjects.length?<p className="muted">Kişisel kampanya için profesyonel profil veya profesyonel gönderi oluşturun.</p>:<CampaignForm owner="person" subjects={personalSubjects}/>}
      </div>
    </section>}

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>KAMPANYALARIM</span><h2>Performans ve Credit</h2></div>
      {!(campaigns||[]).length?<p className="muted">Henüz kampanyanız yok.</p>:<div className="operation-list">{(campaigns||[]).map((c:any)=>{
        const m:any=metricMap.get(c.id)||{}
        return <div className="operation-row" key={c.id}>
          <span className="operation-module">{productLabel[c.product_code]||c.product_code}</span>
          <div><b>{c.name}</b><small>{statusLabel[c.status]||c.status} · {fmtDate(c.created_at)} · {c.placements.join(', ')}</small></div>
          <small>{m.impressions||0} gösterim · {m.qualified_clicks||0} nitelikli tıklama · {m.connects||0} Connect · {m.offers||0} teklif · {m.transactions||0} işlem</small>
          <em>{m.effective_spend||0}/{c.charged_credits||c.budget_credits} Credit</em>
          <div className="actions">
            {c.status==='active'&&<ActionForm action={setAdvertisingCampaignState}><input type="hidden" name="campaign_id" value={c.id}/><input type="hidden" name="campaign_action" value="pause"/><button className="btn ghost">Duraklat</button></ActionForm>}
            {c.status==='paused'&&<ActionForm action={setAdvertisingCampaignState}><input type="hidden" name="campaign_id" value={c.id}/><input type="hidden" name="campaign_action" value="resume"/><button className="btn ghost">Sürdür</button></ActionForm>}
            {['active','paused','pending_review'].includes(c.status)&&<ActionForm action={setAdvertisingCampaignState} confirmMessage="Kampanya iptal edilecek; kullanılmamış uygun Credit iade edilecek. Devam edilsin mi?"><input type="hidden" name="campaign_id" value={c.id}/><input type="hidden" name="campaign_action" value="cancel"/><button className="btn ghost">İptal</button></ActionForm>}
          </div>
        </div>
      })}</div>}
    </section>
  </main>
}
