import Link from 'next/link'
import {notFound} from 'next/navigation'
import {createClient} from '@/lib/supabase/server'
import {EndorsementNetwork,TrustScorePanel,VerificationBasis} from '@/components/TrustProfilePanel'
import IdentityName from '@/components/IdentityName'
import {PublicProfileDocuments} from '@/components/ProfileDocuments'

export default async function PublicCompanyProfile({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const supabase=await createClient()
  const [{data},{data:trustRows},{data:endorsementRows},{data:identityRows},{data:mediaRows},{data:{user}}]=await Promise.all([
    supabase.rpc('public_company_profile',{p_company:id}),
    supabase.rpc('public_company_trust_profile',{p_company:id}),
    supabase.rpc('public_trust_endorsements',{p_target_type:'company',p_target:id}),
    supabase.rpc('public_weondu_identity',{p_target_type:'company',p_target:id}),
    supabase.rpc('public_identity_media',{p_target_type:'company',p_target:id}),
    supabase.auth.getUser()
  ])
  const {data:endorsementMediaRows}=await supabase.rpc('public_trust_endorsement_media',{p_target_type:'company',p_target:id})
  const endorsementMedia=Object.fromEntries(((endorsementMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.endorsement_id,
    supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
  ]))
  const company=(data as any[])?.[0]
  const trust=(trustRows as any[])?.[0]
  const identity=(identityRows as any[])?.[0]||null
  const media=(mediaRows as any[])?.[0]||null
  const logoUrl=media?.image_path?supabase.storage.from('profile-media').getPublicUrl(media.image_path).data.publicUrl:null
  if(!company)notFound()

  let canEndorse=false
  if(user){
    const [{data:profile},{data:activeCompany}]=await Promise.all([
      supabase.from('profiles').select('role').eq('id',user.id).maybeSingle(),
      supabase.rpc('current_company_id')
    ])
    canEndorse=profile?.role!=='admin'&&activeCompany!==id
  }

  const verificationItems=[
    {label:'Ticaret Sicili',status:trust?.trade_registry_verified?'verified':'recorded',detail:trust?.trade_registry_verified?'Güncel doğrulama kaydı':'Henüz doğrulanmış kayıt yok'},
    {label:'Vergi Kaydı',status:trust?.tax_registration_verified?'verified':'recorded',detail:trust?.tax_registration_verified?'Güncel doğrulama kaydı':'Henüz doğrulanmış kayıt yok'},
    {label:'Şirket / KYB',status:trust?.kyb_clear?'verified':'recorded',detail:trust?.kyb_clear?'Uyum kontrolü açık':'Kayıt eksik veya incelemede'},
    {label:'Temsil / İmza Yetkisi',status:trust?.signatory_clear?'verified':'recorded',detail:trust?.signatory_clear?'Yetki kontrolü açık':'Kayıt eksik veya incelemede'},
    {label:'Kategori / Kabiliyet',status:(trust?.verified_categories||0)>0?'verified':'recorded',detail:(trust?.verified_categories||0)+' doğrulanmış kategori'},
    {label:'İşlem Geçmişi',status:(trust?.completed_operations||0)>0?'verified':'recorded',detail:(trust?.completed_operations||0)+' tamamlanmış WEONDU işlemi'}
  ]

  const dimensions=[
    {label:'Kimlik & Yetki',value:trust?.identity_authority_score},
    {label:'Belge & Uyum',value:trust?.document_compliance_score},
    {label:'İşlem Geçmişi',value:trust?.transaction_history_score},
    {label:'Teslim Performansı',value:trust?.delivery_performance_score},
    {label:'İtibar Ağı',value:trust?.reputation_network_score}
  ]

  return <main className="wrap trust-profile-page trust-profile-cinematic">
    <section className="trust-profile-banner">
      <div className="trust-profile-banner-copy">
        <span className="platform-kicker">WEONDU TRUST • BUSINESS</span>
        <h1>{trust?.verified_profile?'Doğrulanmış Şirket Profili':'Şirket Güven Profili'}</h1>
        <p>Kimlik, yetki, belge, işlem ve nitelikli referans dayanakları birlikte değerlendirilir.</p>
      </div>
    </section>

    <section className="trust-profile-grid">
      <section className="trust-identity-card">
        <div className="trust-profile-placeholder company">
          {logoUrl
            ?<img className="trust-profile-image company-logo" src={logoUrl} alt={company.name+' logosu'}/>
            :<>
              <div className="trust-building-grid"/>
              <span>{String(company.name||'W').slice(0,2).toUpperCase()}</span>
              <small>WEONDU BUSINESS</small>
            </>}
        </div>
        <div className="trust-identity-title">
          <div><h2><IdentityName name={company.name} imageUrl={logoUrl} kind="company" className="large"/></h2>{trust?.verified_profile&&<span className="verified-mark">✓</span>}</div>
          <p>{[company.sector,company.city,'TÜRKİYE'].filter(Boolean).join(' · ')}</p>
          {identity&&<div className="weondu-public-identity"><span>{identity.weondu_handle}</span><b>WEONDU ID · {identity.weondu_id}</b></div>}
        </div>
        <div className="trust-fact-grid">
          <div><span>Sektör</span><b>{company.sector||'Belirtilmedi'}</b></div>
          <div><span>Konum</span><b>{company.city||'Belirtilmedi'}</b></div>
          <div><span>Tamamlanan işlem</span><b>{trust?.completed_operations||0}</b></div>
          <div><span>Nitelikli referans</span><b>{trust?.qualified_endorsement_count||0}</b></div>
        </div>
        {company.website&&<a className="btn secondary trust-primary-action" href={company.website} rel="noreferrer" target="_blank">Şirket Web Sitesi ↗</a>}
      </section>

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
      <b>Her puanın dayanağı görülebilir.</b>
      <span>Kayıtlar güncellendikçe Güven Grafiği değişir; referanslar resmî doğrulamanın yerine geçmez.</span>
    </div>

    <PublicProfileDocuments ownerKind="company" ownerId={id}/>

    <EndorsementNetwork
      targetType="company"
      targetId={id}
      endorsements={(endorsementRows||[]) as any[]}
      canEndorse={canEndorse}
      endorsementMedia={endorsementMedia}
    />
  </main>
}
