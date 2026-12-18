import Link from 'next/link'
import { createClient } from '@/lib/supabase/server'
import SponsoredPlacement from '@/components/SponsoredPlacement'
import ActionForm from '@/components/ActionForm'
import {toggleDiscoverySave,toggleDiscoveryInterest} from '@/app/actions/core'
import IdentityName from '@/components/IdentityName'

const moduleLabel:Record<string,string>={
  market:'Fırsat',
  work:'İş İlanı'
}

const urgencyLabel:Record<string,string>={
  normal:'Normal',
  urgent:'Acil',
  production_stopped:'Üretim Durdu'
}

const fallbackIcon:Record<string,string>={
  market:'◆',
  work:'▣'
}

function money(v:number|null,c:string|null){
  if(v==null)return null
  return new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(v))+' '+(c==='TRY'?'TL':c||'')
}

function normalize(s:unknown){
  return String(s||'').toLocaleLowerCase('tr-TR')
}

function chipHref(type:string,q:string){
  const p=new URLSearchParams()
  if(q)p.set('q',q)
  if(type!=='for_you')p.set('type',type)
  const qs=p.toString()
  return '/kesfet'+(qs?'?'+qs:'')
}

export default async function DiscoveryFeed({filters={}}:{filters?:{q?:string,type?:string}}){
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  const activeType=filters.type||'for_you'

  const [{data:feedItems,error:feedError},{data:jobItems,error:jobError},profileResult,personalizationResult,discoveryActionsResult]=await Promise.all([
    supabase.rpc('public_discovery_feed',{p_limit:80}),
    supabase.rpc('public_work_job_feed',{p_limit:40}),
    user
      ?supabase.from('profiles').select('role,full_name').eq('id',user.id).maybeSingle()
      :Promise.resolve({data:null,error:null} as any),
    user
      ?supabase.from('user_personalization_preferences').select('business_interests,hobbies,favorite_topics,business_weight,hobby_weight,favorite_weight').eq('user_id',user.id).maybeSingle()
      :Promise.resolve({data:null,error:null} as any),
    user
      ?supabase.from('discovery_user_actions').select('item_type,item_id,saved,interested').eq('user_id',user.id)
      :Promise.resolve({data:[] as any[],error:null} as any)
  ])

  const discoveryActions=new Map((((discoveryActionsResult as any)?.data||[]) as any[]).map((a:any)=>[a.item_type+':'+a.item_id,a]))

  const businessRows=((feedItems||[]) as any[])
    .filter((x:any)=>x.module==='market')
    .map((x:any)=>({...x,created_at:x.created_at||x.published_at}))
  const workRows=jobError?[]:((jobItems||[]) as any[]).map((j:any)=>({
    item_type:'job',
    module:'work',
    item_id:j.id,
    title:j.title,
    subtitle:[j.company_name,j.category].filter(Boolean).join(' · '),
    company_name:j.company_name,
    category:j.category,
    city:[j.city,j.country].filter(Boolean).join(', '),
    urgency:null,
    public_status:'Başvuruya açık',
    price:null,
    currency:null,
    created_at:j.published_at,
    cover_media_path:null,
    cover_media_type:null,
    raw:j
  }))

  const jobIds=((jobItems||[]) as any[]).map(j=>j.id)
  const {data:jobCompanyMediaRows}=jobIds.length
    ?await supabase.rpc('public_work_job_company_media',{p_jobs:jobIds})
    :{data:[] as any[]}
  const jobCompanyMedia=new Map<string,string>(((jobCompanyMediaRows||[]) as any[]).filter(x=>x.logo_path).map(x=>[
    x.job_id,
    supabase.storage.from('profile-media').getPublicUrl(x.logo_path).data.publicUrl
  ]))
  const {data:userMediaRows}=user
    ?await supabase.rpc('public_identity_media',{p_target_type:'user',p_target:user.id})
    :{data:[] as any[]}
  const userMedia=(userMediaRows as any[])?.[0]
  const userImageUrl=userMedia?.image_path
    ?supabase.storage.from('profile-media').getPublicUrl(userMedia.image_path).data.publicUrl
    :null

  const personalization=(personalizationResult as any)?.data
  const terms=[
    ...((personalization?.business_interests||[]) as string[]).map(term=>({term,weight:Number(personalization?.business_weight??3)})),
    ...((personalization?.hobbies||[]) as string[]).map(term=>({term,weight:Number(personalization?.hobby_weight??4)})),
    ...((personalization?.favorite_topics||[]) as string[]).map(term=>({term,weight:Number(personalization?.favorite_weight??4)}))
  ]
  const preferenceScore=(x:any)=>{
    const haystack=normalize([x.title,x.subtitle,x.city,x.public_status,moduleLabel[x.module],x.presentation_type,...(x.smart_tags||[])].filter(Boolean).join(' '))
    return terms.reduce((score,item)=>score+(item.term&&haystack.includes(normalize(item.term))?item.weight:0),0)
  }

  const rows=[...businessRows,...workRows].sort((a:any,b:any)=>{
    if(activeType==='for_you'){
      const scoreDiff=preferenceScore(b)-preferenceScore(a)
      if(scoreDiff)return scoreDiff
    }
    return new Date(b.created_at||0).getTime()-new Date(a.created_at||0).getTime()
  })

  const q=(filters.q||'').trim().toLocaleLowerCase('tr-TR')

  const filtered=rows.filter((x:any)=>{
    const haystack=normalize([x.title,x.subtitle,x.city,x.public_status,moduleLabel[x.module],...(x.smart_tags||[])].filter(Boolean).join(' '))
    if(q && !haystack.includes(q))return false

    if(activeType==='products'){
      return x.module==='market' && x.presentation_type==='product'
    }
    if(activeType==='opportunities'){
      return x.module==='market'
    }
    if(activeType==='offers'){
      return x.item_type==='sunum'
    }
    if(activeType==='jobs'){
      return x.module==='work'
    }
    if(activeType==='investment'){
      return x.presentation_type==='investment' || /yatırım|yatırımcı|ortak|sermaye/.test(haystack)
    }
    if(activeType==='logistics')return x.presentation_type==='logistics' || /lojistik|taşıma|nakliye/.test(haystack)
    if(activeType==='technology')return x.presentation_type==='technology' || /patent|teknoloji|lisans/.test(haystack)
    if(activeType==='property')return x.presentation_type==='property' || /gayrimenkul|ofis|arsa|otel/.test(haystack)
    if(activeType==='distributorship')return x.presentation_type==='distributorship' || /bayilik|distribütör/.test(haystack)
    return true
  })

  const ilan=rows.filter((x:any)=>x.item_type==='ilan'||x.item_type==='job').length
  const talep=rows.filter((x:any)=>x.item_type==='talep').length
  const sunum=rows.filter((x:any)=>x.item_type==='sunum').length
  const profile=(profileResult as any)?.data
  const firstName=String(profile?.full_name||'').trim().split(/\s+/)[0]

  const chips=[
    ['for_you','★','Sizin İçin'],
    ['products','◇','Ürünler'],
    ['opportunities','⌁','İş Fırsatları'],
    ['offers','◇','Sunumlar'],
    ['jobs','▣','İş İlanları'],
    ['investment','▥','Yatırım'],
    ['logistics','⌘','Lojistik'],
    ['technology','⚙','Patent / Teknoloji'],
    ['property','⌂','Gayrimenkul'],
    ['distributorship','◎','Bayilik'],
    ['all','▦','Tümü']
  ]

  return <main className="wrap discover-page discover-app-shell">
    <section className="discover-command-center">
      <div className="discover-welcome">
      <div className="discover-greeting">
        <span>{firstName?<>Merhaba <IdentityName name={firstName} imageUrl={userImageUrl} kind="person" className="compact"/>,</>:'Merhaba,'} bugün sizin için</span>
        <strong>{rows.length} aktif fırsat buldum.</strong>
      </div>
      <form className="discover-quick-search" method="get" action="/kesfet">
        <span aria-hidden="true">⌕</span>
        <input name="q" defaultValue={filters.q||''} placeholder="Ne arıyorsunuz / Ne sunuyorsunuz?" aria-label="Keşfet'te ara"/>
        {activeType!=='for_you'&&<input type="hidden" name="type" value={activeType}/>}
      </form>
      </div>

      <section className="discover-kpis" aria-label="Keşfet özeti">
      <div className="discover-kpi"><i>◎</i><span>Aktif Fırsatlar<strong>{rows.length}</strong></span></div>
      <div className="discover-kpi"><i>▤</i><span>İlanlar<strong>{ilan}</strong></span></div>
      <div className="discover-kpi"><i>◇</i><span>Aktif Talepler<strong>{talep}</strong></span></div>
      <div className="discover-kpi"><i>⌁</i><span>Sunumlar<strong>{sunum}</strong></span></div>
      </section>

      <nav className="discover-chipbar" aria-label="Keşfet kategorileri">
      {chips.map(([value,icon,label])=>
        <Link key={value} href={chipHref(value,q)} className={'discover-chip '+(activeType===value||(activeType==='for_you'&&value==='for_you')?'active':'')}>
          <span>{icon}</span>{label}
        </Link>
      )}
      </nav>
    </section>

    {(feedError||jobError)&&<div className="discover-inline-warning">Bazı Keşfet kaynakları geçici olarak yüklenemedi; erişilebilen kayıtlar gösteriliyor.</div>}

    <SponsoredPlacement surface={q?'search':'discover'} query={q||undefined} maxSlots={3} organicCount={filtered.length}/>

    {!rows.length&&<div className="discover-empty dark"><h3>Henüz yayında kayıt yok.</h3><p>İlk fırsatlar, sunumlar ve iş ilanları yayınlandığında burada görünecek.</p></div>}
    {!!rows.length&&!filtered.length&&<div className="discover-empty dark"><h3>Bu seçimde kayıt bulunamadı.</h3><p>Aramayı genişletin veya “Sizin İçin” akışına dönün.</p></div>}

    <section className="discover-showcase" aria-label="Keşfet fırsatları">
      {filtered.map((x:any,index:number)=>{
        const detail=x.module==='market'
          ?'/firsatlar/'+x.item_id
          :x.module==='work'
            ?'/work/jobs/'+x.item_id
            :null

        const action=detail || (user?'/dashboard':'/auth/login')
        const mediaUrl=x.cover_media_path
          ?supabase.storage.from('opportunity-media').getPublicUrl(x.cover_media_path).data.publicUrl
          :null
        const badge=x.module==='work'
          ?'İŞ İLANI'
          :x.item_type==='sunum'
            ?'SUNUM'
            :'FIRSAT'
        const cardClass='discover-showcase-card module-'+x.module
        const price=money(x.price,x.currency)
        const commercial=x.commercial_model
        const minimum=x.minimum_order!=null?'Min. '+new Intl.NumberFormat('tr-TR',{maximumFractionDigits:3}).format(Number(x.minimum_order))+(x.minimum_order_unit?' '+x.minimum_order_unit:''):null
        const lead=x.lead_time_days!=null?x.lead_time_days+' gün':null
        const presentationType=x.presentation_type
        const presentationLabel=presentationType==='distributorship'?'Bayilik / Distribütörlük'
          :presentationType==='investment'?'Yatırım'
          :presentationType==='technology'?'Teknoloji / Patent'
          :presentationType==='property'?'Gayrimenkul'
          :presentationType==='logistics'?'Lojistik'
          :presentationType==='service'?'Hizmet'
          :presentationType==='product'?'Ürün'
          :presentationType==='procurement'?'Satın Alma'
          :null
        const hoverDescription=[
          x.subtitle,
          x.public_status,
          x.city?'Konum: '+x.city:null,
          price?'Fiyat: '+(commercial==='starting_from'?'Başlangıç '+price:price):null,
          minimum,
          lead?'Termin '+lead:null
        ].filter(Boolean).join(' · ')

        return <article className={cardClass} key={x.module+'-'+x.item_id}>
          <Link href={action} className="discover-media-link" aria-label={x.title} title={hoverDescription?x.title+' — '+hoverDescription:x.title}>
            {mediaUrl&&x.cover_media_type==='image'&&<img className="discover-showcase-cover" src={mediaUrl} alt="" loading="lazy"/>}
            {mediaUrl&&x.cover_media_type==='video'&&<>
              <video className="discover-showcase-cover" src={mediaUrl} preload="metadata" muted playsInline/>
              <span className="discover-play" aria-hidden="true">▶</span>
            </>}
            {!mediaUrl&&<div className="discover-fallback-visual" aria-hidden="true"><span>{fallbackIcon[x.module]||'◆'}</span><small>{moduleLabel[x.module]||'WEONDU'}</small></div>}
          </Link>
          <div className="discover-card-shade"/>
          <div className="discover-hover-info" aria-hidden="true">
            <strong>{x.title}</strong>
            <span>{hoverDescription||'Detayları görüntülemek için kartı açın.'}</span>
            <em>{x.module==='work'?'İş ilanını aç':'Fırsatı incele'} →</em>
          </div>
          <div className="discover-card-content">
            <div className="discover-card-badge-row">
              <span className={'discover-premium-badge '+x.module}>{badge}</span>
            </div>
            <div className="discover-card-copy">
              <h3><Link href={action}>{x.title}</Link></h3>
              {x.subtitle&&<p>{x.module==='work'
                ?<><IdentityName name={x.company_name||'Şirket'} imageUrl={jobCompanyMedia.get(x.item_id)} kind="company" className="compact"/>{x.category?' · '+x.category:''}</>
                :x.subtitle}</p>}
              {x.module==='market'&&<div className="discover-meta-chips">
                {presentationLabel&&<span>{presentationLabel}</span>}
                {minimum&&<span>{minimum}</span>}
                {lead&&<span>Termin {lead}</span>}
              </div>}
              {x.module==='market'&&!!x.smart_tags?.length&&<div className="discover-smarttags">{x.smart_tags.slice(0,3).map((tag:string)=><span key={tag}>#{tag}</span>)}</div>}
            </div>
            <div className="discover-card-info">
              <span className="discover-location">⌖ {x.city||'Küresel'}</span>
              {price&&<strong>{commercial==='starting_from'?'Başlangıç '+price:price}</strong>}
              {!price&&x.urgency&&<strong>{urgencyLabel[x.urgency]||x.urgency}</strong>}
            </div>
            <div className="discover-card-foot">
              <span className="discover-trust">◆ WEONDU Kaydı</span>
              {user&&<div className="discover-card-user-actions">
                <ActionForm action={toggleDiscoverySave} showFeedback={false}>
                  <input type="hidden" name="item_type" value={x.module==='work'?'job':'market'}/>
                  <input type="hidden" name="item_id" value={x.item_id}/>
                  <button aria-label={discoveryActions.get((x.module==='work'?'job':'market')+':'+x.item_id)?.saved?'Kaydı kaldır':'Kaydet'} title={discoveryActions.get((x.module==='work'?'job':'market')+':'+x.item_id)?.saved?'Kaydı kaldır':'Kaydet'}>
                    {discoveryActions.get((x.module==='work'?'job':'market')+':'+x.item_id)?.saved?'★':'☆'}
                  </button>
                </ActionForm>
                <ActionForm action={toggleDiscoveryInterest} showFeedback={false}>
                  <input type="hidden" name="item_type" value={x.module==='work'?'job':'market'}/>
                  <input type="hidden" name="item_id" value={x.item_id}/>
                  <button aria-label={discoveryActions.get((x.module==='work'?'job':'market')+':'+x.item_id)?.interested?'İlgiyi kaldır':'İlgileniyorum'} title={discoveryActions.get((x.module==='work'?'job':'market')+':'+x.item_id)?.interested?'İlgiyi kaldır':'İlgileniyorum'}>
                    {discoveryActions.get((x.module==='work'?'job':'market')+':'+x.item_id)?.interested?'♥':'♡'}
                  </button>
                </ActionForm>
              </div>}
              <Link href={action} className="discover-card-action" title={x.module==='work'?'Başvur':'İncele'}>{x.module==='work'?'Başvur':'İncele'}</Link>
            </div>
          </div>
        </article>
      })}
    </section>

    <section className="discover-privacy-note">
      <strong>Keşfet açık, hassas işlem bilgileri kapalı.</strong>
      <span>Firma adı, tam adres, telefon ve işlem içi belgeler yalnız yetkili eşleşme ve işlem aşamasında açılır.</span>
    </section>

  </main>
}
