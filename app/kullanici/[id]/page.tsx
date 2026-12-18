import Link from 'next/link'
import {notFound} from 'next/navigation'
import {createClient} from '@/lib/supabase/server'
import {EndorsementNetwork,TrustScorePanel,VerificationBasis} from '@/components/TrustProfilePanel'
import IdentityName from '@/components/IdentityName'
import {PublicProfileDocuments} from '@/components/ProfileDocuments'

const kindLabel:Record<string,string>={
  personal:'Kişisel hesap',
  company_rep:'Şirket yetkilisi hesabı',
  alias:'Takma isimli hesap',
  professional:'Profesyonel hesap',
  other:'WEONDU hesabı'
}

export default async function PublicUserIdentityPage({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const supabase=await createClient()

  const [
    {data:identityRows},
    {data:profileRows},
    {data:mediaRows},
    {data:professionalRows},
    {data:trustRows},
    {data:endorsementRows},
    {data:{user}}
  ]=await Promise.all([
    supabase.rpc('public_weondu_identity',{p_target_type:'user',p_target:id}),
    supabase.rpc('public_user_identity_profile',{p_user:id}),
    supabase.rpc('public_identity_media',{p_target_type:'user',p_target:id}),
    supabase.rpc('public_professional_profile',{p_user:id}),
    supabase.rpc('public_professional_trust_profile',{p_user:id}),
    supabase.rpc('public_trust_endorsements',{p_target_type:'professional',p_target:id}),
    supabase.auth.getUser()
  ])

  const identity=(identityRows as any[])?.[0]
  const profile=(profileRows as any[])?.[0]
  const professional=(professionalRows as any[])?.[0]||null
  const trust=(trustRows as any[])?.[0]||null
  const media=(mediaRows as any[])?.[0]||null
  const photoUrl=media?.image_path
    ?supabase.storage.from('profile-media').getPublicUrl(media.image_path).data.publicUrl
    :null

  if(!identity||!profile)notFound()

  const {data:endorsementMediaRows}=professional
    ?await supabase.rpc('public_trust_endorsement_media',{p_target_type:'professional',p_target:id})
    :{data:[] as any[]}

  const endorsementMedia=Object.fromEntries(((endorsementMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.endorsement_id,
    supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
  ]))

  let canEndorse=false
  if(user&&user.id!==id&&professional){
    const {data:viewerProfile}=await supabase.from('profiles').select('role').eq('id',user.id).maybeSingle()
    canEndorse=viewerProfile?.role!=='admin'
  }

  const displayName=profile.display_name||identity.weondu_handle||'WEONDU kullanıcısı'

  const verificationItems=professional?[
    {label:'Kimlik',status:trust?.identity_clear?'verified':'recorded',detail:trust?.identity_clear?'Kimlik doğrulaması güncel':'Henüz doğrulanmış değil'},
    {label:'Profesyonel Profil',status:(trust?.profile_quality_score||0)>=70?'verified':'recorded',detail:(professional.skills?.length||0)+' yetkinlik · '+(professional.experience_years??'—')+' yıl deneyim'},
    {label:'Yetkinlik Tasdikleri',status:(trust?.capability_endorsements||0)>0?'verified':'recorded',detail:(trust?.capability_endorsements||0)+' kayıt'},
    {label:'Nitelikli Referanslar',status:(trust?.qualified_endorsement_count||0)>0?'verified':'recorded',detail:(trust?.qualified_endorsement_count||0)+' nitelikli referans'},
    {label:'Tamamlanan Work Kaydı',status:(trust?.accepted_work_records||0)>0?'verified':'recorded',detail:(trust?.accepted_work_records||0)+' kayıt'}
  ]:[]

  const dimensions=professional?[
    {label:'Kimlik',value:trust?.identity_score},
    {label:'Yetkinlik',value:trust?.capability_endorsement_score},
    {label:'Görev Geçmişi',value:trust?.work_history_score},
    {label:'İtibar Ağı',value:trust?.reputation_network_score},
    {label:'Profil Niteliği',value:trust?.profile_quality_score}
  ]:[]

  return <main className="wrap trust-profile-page trust-profile-cinematic public-person-profile">
    <section className="trust-profile-banner public-person-banner">
      <div className="trust-profile-banner-copy">
        <span className="platform-kicker">WEONDU GÜVEN PROFİLİ</span>
        <h1><IdentityName name={displayName} imageUrl={photoUrl} kind="person" className="large"/></h1>
        <div className="weondu-public-identity public-person-identity">
          <span>{identity.weondu_handle}</span>
          <b>WEONDU ID · {identity.weondu_id}</b>
        </div>
        <p>{professional?.headline||'WEONDU kullanıcısı'}</p>
      </div>

    </section>

    <section className="public-person-summary">
      <div className="trust-fact-grid">
        <div><span>Hesap türü</span><b>{kindLabel[profile.account_kind]||'WEONDU hesabı'}</b></div>
        <div><span>Katılım</span><b>{new Intl.DateTimeFormat('tr-TR',{year:'numeric'}).format(new Date(profile.joined_at))}</b></div>
        <div><span>Konum</span><b>{professional?[professional.city,professional.country].filter(Boolean).join(' · ')||'Belirtilmedi':'Belirtilmedi'}</b></div>
        <div><span>Güven seviyesi</span><b>{professional?(trust?.trust_level||'Kanıt birikiyor'):'Profesyonel profil kapalı'}</b></div>
      </div>
    </section>

    {professional?<>
      <section className="trust-profile-grid public-person-trust-grid">
        <VerificationBasis items={verificationItems}/>
        <TrustScorePanel
          score={trust?.overall_score}
          level={trust?.trust_level}
          dimensions={dimensions}
          evidenceCount={trust?.evidence_count}
          lastEvidenceAt={trust?.last_evidence_at}
        />
      </section>

      <div className="trust-profile-principle">
        <span className="trust-principle-shield">✓</span>
        <b>Güven Profili diğer kullanıcılar tarafından görülebilir.</b>
        <span>Kimlik, yetkinlik, Work geçmişi ve nitelikli referanslar birlikte değerlendirilir.</span>
      </div>

      {(professional.summary||professional.skills?.length>0)&&<section className="trust-profile-detail">
        <div className="section-heading"><span>PROFESYONEL ÖZET</span><h2>Deneyim ve Yetkinlikler</h2></div>
        {professional.summary&&<p>{professional.summary}</p>}
        {!!professional.skills?.length&&<div className="discover-smarttags">{professional.skills.map((x:string)=><span key={x}>#{x}</span>)}</div>}
      </section>}

      <EndorsementNetwork
        targetType="professional"
        targetId={id}
        endorsements={(endorsementRows||[]) as any[]}
        canEndorse={canEndorse}
        endorsementMedia={endorsementMedia}
      />
    </>:<section className="trust-profile-detail public-person-trust-empty">
      <div className="section-heading"><span>GÜVEN PROFİLİ</span><h2>Profesyonel güven verisi henüz açık değil</h2></div>
      <p className="muted">Bu kullanıcı için görünür profesyonel profil ve güven verisi henüz oluşmamış olabilir. WEONDU kimliği ve kalıcı ID bilgisi yukarıda görünür olmaya devam eder.</p>
    </section>}

    <PublicProfileDocuments ownerKind="person" ownerId={id}/>
  </main>
}
