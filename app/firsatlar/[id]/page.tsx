import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import MediaGallery from '@/components/MediaGallery'
import {ConnectRequestForm} from '@/components/ConnectForms'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import {
  acceptMarketResponse,
  createMarketJointOffer,
  decideMarketJointOffer,
  publishMarketJointOffer,
  saveMarketJointOffer,
  submitMarketBafo,
  submitMarketJointOfferForApproval,
  submitMarketResponse,
  withdrawMarketPost,
  withdrawMarketResponse
} from '@/app/actions/core'
import { createClient } from '@/lib/supabase/server'
import { fmtDate } from '@/lib/utils'
import { notFound } from 'next/navigation'
import IdentityNameServer from '@/components/IdentityNameServer'
import IdentityName from '@/components/IdentityName'

const kindLabel:Record<string,string>={goods_demand:'Ürün Talebi',goods_supply:'Ürün Sunumu',service_demand:'Hizmet Talebi',service_supply:'Hizmet Sunumu'}
const kindAction:Record<string,string>={goods_demand:'Teklif Ver',goods_supply:'Satın Alma İlgisi Bildir',service_demand:'Hizmet Teklifi Ver',service_supply:'Hizmetle İlgilen'}
const presentationTypeLabel:Record<string,string>={product:'Ürün',service:'Hizmet',distributorship:'Bayilik / Distribütörlük',investment:'Yatırım',technology:'Teknoloji / Patent',property:'Gayrimenkul',logistics:'Lojistik',procurement:'Satın Alma Talebi',other:'Diğer'}
const commercialModelLabel:Record<string,string>={quote:'Teklif Al',fixed_price:'Sabit Fiyat',starting_from:'Başlangıç Fiyatı',negotiable:'Pazarlığa Açık',contact:'Görüşerek'}

function amount(v:any,c:string){return v==null?'—':new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(v))+' '+(c==='TRY'?'TL':c)}

function JointOfferPanel({postId,phase,snapshot,canPrepare}:{postId:string,phase:'initial'|'bafo',snapshot:any,canPrepare:boolean}){
  const title=phase==='bafo'?'Kurumsal Ortak BAFO':'Kurumsal Ortak Teklif'
  if(!snapshot){
    if(!canPrepare)return null
    return <section className="card joint-offer-panel" style={{marginTop:16}}>
      <div className="section-heading"><span>ORTAK TEKLİF</span><h2>{title}</h2></div>
      <p className="muted">Teklifi şirket içinde birlikte hazırlayın; hazırlama, onay ve yayın adımlarını farklı yetkilere bağlayın.</p>
      <ActionForm action={createMarketJointOffer}>
        <input type="hidden" name="post_id" value={postId}/>
        <input type="hidden" name="phase" value={phase}/>
        <button className="btn navy">{phase==='bafo'?'Ortak BAFO Taslağı Aç':'Ortak Teklif Taslağı Aç'}</button>
      </ActionForm>
    </section>
  }

  const contributors=Array.isArray(snapshot.contributors)?snapshot.contributors:[]
  const approvals=Array.isArray(snapshot.approvals)?snapshot.approvals:[]
  const editable=snapshot.can_prepare&&(snapshot.status==='draft'||snapshot.status==='rejected')
  const awaiting=snapshot.status==='pending_approval'
  const approved=snapshot.status==='approved'

  return <section className="card joint-offer-panel" style={{marginTop:16}}>
    <div className="section-heading inline">
      <div><span>ORTAK TEKLİF · REVİZYON {snapshot.revision}</span><h2>{title}</h2></div>
      <StatusBadge status={snapshot.status}/>
    </div>
    <div className="joint-offer-steps">
      <span className={['draft','rejected'].includes(snapshot.status)?'active':''}>1 · Hazırla</span>
      <span className={awaiting?'active':''}>2 · Onay</span>
      <span className={approved?'active':''}>3 · Yayın</span>
      <span className={snapshot.status==='published'?'active':''}>4 · Gönderildi</span>
    </div>
    {snapshot.requires_separate_approver&&<div className="notice"><b>Ayrı onaylayıcı gerekli.</b> Bu revizyonu son düzenleyen kişi aynı revizyonu onaylayamaz.</div>}

    {editable&&<ActionForm className="form joint-offer-form" action={saveMarketJointOffer}>
      <input type="hidden" name="draft_id" value={snapshot.draft_id}/>
      <input type="hidden" name="post_id" value={postId}/>
      <div className="grid2">
        <label>Teklif tutarı<input name="amount" type="number" min="0.01" step="0.01" required defaultValue={snapshot.amount||''}/></label>
        <label>Para birimi<select name="currency" defaultValue={snapshot.currency||'TRY'}><option value="TRY">TL</option><option value="USD">USD</option><option value="EUR">EUR</option></select></label>
        <label>Termin (gün)<input name="lead_time_days" type="number" min="0" max="3650" defaultValue={snapshot.lead_time_days??''}/></label>
      </div>
      <label>Ortak teklif notu<textarea name="note" defaultValue={snapshot.note||''} placeholder="Teknik uygunluk, teslim, kapasite, ticari koşullar ve şirket içi değerlendirme"/></label>
      <button className="btn navy">Taslağı Kaydet</button>
    </ActionForm>}

    {snapshot.can_prepare&&snapshot.status==='draft'&&snapshot.amount!=null&&<ActionForm action={submitMarketJointOfferForApproval}>
      <input type="hidden" name="draft_id" value={snapshot.draft_id}/>
      <input type="hidden" name="post_id" value={postId}/>
      <button className="btn gold">Şirket Onayına Gönder</button>
    </ActionForm>}

    {awaiting&&snapshot.can_approve&&<div className="joint-offer-decision">
      <p className="muted">Teklif şirket onayı bekliyor. Onaylayan kullanıcı ve karar zamanı audit kaydına yazılır.</p>
      <div className="grid2">
        <ActionForm className="form" action={decideMarketJointOffer}>
          <input type="hidden" name="draft_id" value={snapshot.draft_id}/><input type="hidden" name="post_id" value={postId}/><input type="hidden" name="decision" value="approve"/>
          <label>Onay notu<textarea name="note" maxLength={2000} placeholder="İsteğe bağlı"/></label>
          <button className="btn gold">Teklifi Onayla</button>
        </ActionForm>
        <ActionForm className="form" action={decideMarketJointOffer}>
          <input type="hidden" name="draft_id" value={snapshot.draft_id}/><input type="hidden" name="post_id" value={postId}/><input type="hidden" name="decision" value="reject"/>
          <label>İade / red notu<textarea name="note" maxLength={2000} placeholder="Düzeltilmesi gereken hususlar"/></label>
          <button className="btn danger">Düzeltmeye Gönder</button>
        </ActionForm>
      </div>
    </div>}

    {approved&&snapshot.can_publish&&<ActionForm action={publishMarketJointOffer}>
      <input type="hidden" name="draft_id" value={snapshot.draft_id}/>
      <input type="hidden" name="post_id" value={postId}/>
      <button className="btn gold">{phase==='bafo'?'Onaylı BAFO’yu Gönder':'Onaylı Teklifi Gönder'}</button>
    </ActionForm>}

    {snapshot.status==='published'&&<div className="okbox">Ortak teklif şirket onayından geçerek karşı tarafa gönderildi.</div>}
    {snapshot.status==='rejected'&&<div className="warningbox">Teklif düzeltmeye gönderildi; hazırlama yetkisi olan bir kullanıcı yeni revizyon kaydedebilir.</div>}

    {!!contributors.length&&<details className="joint-offer-history"><summary>Katkı geçmişi ({contributors.length})</summary><div className="operation-list">
      {contributors.slice(0,12).map((x:any,i:number)=><div className="operation-row" key={i}><b><IdentityNameServer name={x.full_name||'Şirket kullanıcısı'} entityType="user" entityId={x.user_id} className="compact"/></b><small>Revizyon {x.revision} · {fmtDate(x.contributed_at)}</small></div>)}
    </div></details>}
    {!!approvals.length&&<details className="joint-offer-history"><summary>Onay geçmişi ({approvals.length})</summary><div className="operation-list">
      {approvals.slice(0,12).map((x:any,i:number)=><div className="operation-row" key={i}><b><IdentityNameServer name={x.full_name||'Yetkili'} entityType="user" entityId={x.user_id} className="compact"/> · {x.decision==='approved'?'Onayladı':'Düzeltmeye Gönderdi'}</b><small>Revizyon {x.revision} · {fmtDate(x.decided_at)}{x.note?' · '+x.note:''}</small></div>)}
    </div></details>}
  </section>
}

export default async function OpportunityDetail({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  let post:any=null, profile:any=null, companyId:string|null=null
  if(user){
    const [{data:p},{data:m}]=await Promise.all([
      supabase.from('profiles').select('role').eq('id',user.id).maybeSingle(),
      supabase.from('company_members').select('company_id').eq('user_id',user.id).maybeSingle()
    ])
    profile=p; companyId=m?.company_id||null
    const {data}=await supabase.from('market_posts').select('*').eq('id',id).maybeSingle()
    post=data
  } else {
    const {data}=await supabase.rpc('public_market_post_detail',{p_id:id})
    post=(data as any[])?.[0]||null
  }
  if(!post)notFound()
  const {data:relatedContent}=await supabase.rpc('public_related_content',{p_market:id,p_job:null,p_limit:6})
  const relatedIds=(relatedContent||[]).map((x:any)=>x.id)
  const {data:relatedMediaRows}=relatedIds.length
    ?await supabase.rpc('public_content_author_media',{p_posts:relatedIds})
    :{data:[] as any[]}
  const relatedMedia=new Map<string,{url:string,kind:string}>(((relatedMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.post_id,
    {url:supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl,kind:x.author_kind}
  ]))
  const owner=!!companyId&&companyId===post.company_id
  let opportunityMedia:any[]=Array.isArray(post.media)?post.media:[]
  if(user&&post.status==='active'){
    const {data:publicRows}=await supabase.rpc('public_market_post_detail',{p_id:id})
    const publicPost=(publicRows as any[])?.[0]
    if(Array.isArray(publicPost?.media))opportunityMedia=publicPost.media
  }
  if(user&&owner&&!opportunityMedia.length){
    const {data:ownedMedia}=await supabase.from('market_post_media').select('storage_path,media_type,sort_order').eq('post_id',id).order('sort_order')
    opportunityMedia=(ownedMedia||[]).map((m:any)=>({path:m.storage_path,type:m.media_type,order:m.sort_order}))
  }
  if(!opportunityMedia.length&&post.cover_media_path)opportunityMedia=[{path:post.cover_media_path,type:post.cover_media_type,order:0}]
  let responses:any[]=[]
  let mine:any=null
  let capability:any=null
  let verification:any=null
  let categoryVerification:any=null
  let tradeSnapshot:any=null
  let jointInitial:any=null
  let jointBafo:any=null
  let canJointPrepare=false
  let propertyTradeGate:any=null
  let propertyConnectGate:any=null
  if(user&&!owner){ const [{data:cap},{data:ver},{data:catVer},{data:trade}]=await Promise.all([
    supabase.rpc('market_post_capability_snapshot_v2',{p_post:id}),
    supabase.rpc('market_post_verification_snapshot',{p_post:id}),
    supabase.rpc('market_post_category_verification_snapshot',{p_post:id}),
    supabase.rpc('market_post_trade_snapshot',{p_post:id})
  ]); capability=(cap as any[])?.[0]||null; verification=(ver as any[])?.[0]||null; categoryVerification=(catVer as any[])?.[0]||null; tradeSnapshot=(trade as any[])?.[0]||null }
  if(user&&owner){
    const {data}=await supabase.from('market_responses').select('*,companies(id,name,city),market_bafo_requests(deadline,note,status,requested_at,responded_at),market_offer_revisions(round_no,phase,amount,currency,lead_time_days,note,submitted_at)').eq('post_id',id).order('created_at',{ascending:false})
    responses=data||[]
  } else if(user&&companyId){
    const [{data},{data:prepare},{data:initialRows},{data:bafoRows}]=await Promise.all([
      supabase.from('market_responses').select('*,market_bafo_requests(deadline,note,status,requested_at,responded_at),market_offer_revisions(round_no,phase,amount,currency,lead_time_days,note,submitted_at)').eq('post_id',id).eq('company_id',companyId).maybeSingle(),
      supabase.rpc('current_company_has_permission',{p_permission:'trade.offer_prepare'}),
      supabase.rpc('market_joint_offer_snapshot',{p_post:id,p_phase:'initial'}),
      supabase.rpc('market_joint_offer_snapshot',{p_post:id,p_phase:'bafo'})
    ])
    mine=data
    canJointPrepare=!!prepare
    jointInitial=(initialRows as any[])?.[0]||null
    jointBafo=(bafoRows as any[])?.[0]||null
  }

  if(user&&companyId&&post.presentation_type==='property'){
    const tradeAction=owner?'accept':'respond'
    const [{data:tradeGateRows},{data:connectGateRows}]=await Promise.all([
      supabase.rpc('property_trade_gate_snapshot',{p_action:tradeAction}),
      supabase.rpc('property_trade_gate_snapshot',{p_action:'connect'})
    ])
    propertyTradeGate=(tradeGateRows as any[])?.[0]||null
    propertyConnectGate=(connectGateRows as any[])?.[0]||null
  }

  return <main className="wrap discover-detail">
    {user&&profile?.role==='admin'?<RoleNav role="admin"/>:user&&profile?.role!=='professional'?<RoleNav role={profile.role}/>:null}
    <div className="discover-back"><Link href="/kesfet">← Keşfet'e dön</Link></div>
    <div className="pagehead">
      <div><div className="eyebrow">WEONDU Fırsatlar</div><h1>{post.title}</h1><p className="muted">{kindLabel[post.kind]||post.kind} · {post.category} · {post.city}</p></div>
      <StatusBadge status={post.status||'active'}/>
    </div>

    <MediaGallery bucket="opportunity-media" items={opportunityMedia} className="opportunity-media-gallery"/>

    <div className="grid2">
      <section className="card">
        <h3>Fırsat Bilgileri</h3>
        <p><b>Tür:</b> {kindLabel[post.kind]||post.kind}</p>
        <p><b>Kategori:</b> {post.category}</p>
        <p><b>Konum:</b> {post.city}{post.country?' · '+post.country:''}</p>
        <p><b>Sunum türü:</b> {presentationTypeLabel[String(post.presentation_type||'')]||'—'}</p>
        <p><b>Ticari model:</b> {commercialModelLabel[String(post.commercial_model||'')]||'—'}</p>
        <p><b>Fiyat:</b> {post.price!=null?new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(post.price))+' '+(post.currency==='TRY'?'TL':post.currency):'Teklif / görüşme ile'}</p>
        <p><b>Miktar:</b> {post.quantity!=null?post.quantity+' '+(post.unit||''):'Belirtilmedi'}</p>
        {post.quality_score!=null&&<p><b>Talep kalite puanı:</b> {post.quality_score}/100</p>}
        {post.technical_requirements&&<p><b>Teknik kapsam:</b> {post.technical_requirements}</p>}
        {(post.budget_min!=null||post.budget_max!=null)&&<p><b>Bütçe:</b> {post.budget_min!=null?amount(post.budget_min,post.currency):'—'} – {post.budget_max!=null?amount(post.budget_max,post.currency):'—'}</p>}
        <p><b>Minimum sipariş:</b> {post.minimum_order!=null?post.minimum_order+' '+(post.minimum_order_unit||''):'Belirtilmedi'}</p>
        <p><b>Termin:</b> {post.lead_time_days!=null?post.lead_time_days+' gün':'Belirtilmedi'}</p>
        <p><b>Hedef pazar:</b> {post.target_markets?.length?post.target_markets.join(' · '):'Belirtilmedi'}</p>
        {!!post.smart_tags?.length&&<div className="smarttag-detail"><b>SmartTag Lite:</b><div>{post.smart_tags.map((tag:string)=><span key={tag}>#{tag}</span>)}</div></div>}
        {post.hs_code&&<p><b>HS / GTİP:</b> {post.hs_code}</p>}
        {post.origin_country&&<p><b>Menşe:</b> {post.origin_country}</p>}
        {post.export_markets?.length>0&&<p><b>Beyan edilen ihracat pazarları:</b> {post.export_markets.join(' · ')}</p>}
        <p><b>Teslim / hizmet tarihi:</b> {post.delivery_date||'Belirtilmedi'}</p>
        <p><b>Teklif son tarihi:</b> {post.offer_deadline||'Belirtilmedi'}</p>
        <p><b>Yayın:</b> {fmtDate(post.published_at)}</p>
      </section>
      <section className="card">
        <div className="eyebrow">Gizlilik</div>
        <h3>Önce fırsat, sonra yetkili temas.</h3>
        <p className="muted">Keşfet görünümünde firma adı, telefon ve tam adres paylaşılmaz. Ticari yanıt ve eşleşme WEONDU hesabı içinde ilerler.</p>
        {!user&&<Link className="btn gold" href="/auth/login">Giriş Yap ve İlgilen</Link>}
      </section>
    </div>

    {post.presentation_type==='property'&&user&&<section className={'card property-detail-gate '+(propertyTradeGate?.allowed?'ready':'blocked')} style={{marginTop:16}}>
      <div className="section-heading"><span>TİCARİ GAYRİMENKUL GÜVEN KAPISI</span><h2>Kimlik ve Yetki Kontrolü</h2></div>
      <div className="property-gate-grid">
        <span className={propertyTradeGate?.identity_status==='clear'?'ok':''}>Kimlik</span>
        <span className={propertyTradeGate?.membership_ok?'ok':''}>Şirket Üyeliği</span>
        <span className={propertyTradeGate?.kyb_status==='clear'?'ok':''}>Şirket / KYB</span>
        <span className={propertyTradeGate?.company_signatory_status==='clear'?'ok':''}>Şirket İmza Yapısı</span>
        <span className={propertyTradeGate?.representation_status==='clear'?'ok':''}>Temsil Yetkisi</span>
        {owner&&<span className={propertyTradeGate?.signature_status==='clear'?'ok':''}>İmza Yetkisi</span>}
      </div>
      {propertyTradeGate?.allowed
        ?<div className="okbox">{owner?'Teklif kabulü için':'Yanıt / teklif için'} zorunlu doğrulamalar tamam.</div>
        :<div className="warningbox"><b>İşlem yetkisi kapalı.</b> {(propertyTradeGate?.blockers||[]).join(' · ')}</div>}
    </section>}

    <section className="card" style={{marginTop:16}}>
      <h3>Açıklama</h3><p style={{whiteSpace:'pre-wrap'}}>{post.description}</p>
      {post.verification_note&&<><div className="eyebrow" style={{marginTop:18}}>DOĞRULAMA / BELGE NOTU</div><p style={{whiteSpace:'pre-wrap'}}>{post.verification_note}</p></>}
    </section>
    {!!relatedContent?.length&&<section className="card related-content-section">
      <div className="section-heading"><span>AKIŞTAN FIRSATA</span><h2>Bu fırsatla bağlantılı içerikler</h2></div>
      <div className="related-content-grid">{relatedContent.map((x:any)=><Link key={x.id} href={'/akis?focus='+x.id} className="related-content-card">
        <span>{x.content_kind}</span><h3>{x.title}</h3><p>{x.body_excerpt}</p><small><IdentityName name={x.author_name} imageUrl={relatedMedia.get(x.id)?.url} kind={relatedMedia.get(x.id)?.kind==='company'?'company':'person'} className="compact"/></small>
      </Link>)}</div>
    </section>}

    {user&&!owner&&tradeSnapshot&&<section className="card trade-signal-card" style={{marginTop:16}}>
      <div className="section-heading"><span>DIŞ TİCARET VERİ KATMANI</span><h2>Doğrulanmış Ticaret Sinyalleri</h2></div>
      <div className="trade-signal-kpis">
        <div><span>HS / GTİP</span><b>{tradeSnapshot.hs_code||'—'}</b></div>
        <div><span>Doğrulanmış sinyal</span><b>{tradeSnapshot.verified_signal_count||0}</b></div>
        <div><span>En güçlü sinyal</span><b>{tradeSnapshot.strongest_signal?'%'+tradeSnapshot.strongest_signal:'—'}</b></div>
        <div><span>Son 24 ay ihracat</span><b>{tradeSnapshot.recent_export_signal?'Var':'—'}</b></div>
      </div>
      {!!tradeSnapshot.verified_partner_countries?.length&&<p><b>Doğrulanmış partner pazarları:</b> {tradeSnapshot.verified_partner_countries.join(' · ')}</p>}
      <p className="muted">Beyan edilen menşe ve ihracat pazarları ile dış kaynaktan doğrulanan ticaret sinyalleri ayrı tutulur. Burada yalnız aktif ve doğrulanmış sinyaller özetlenir.</p>
    </section>}

    {user&&!owner&&capability&&<section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>KABİLİYET PASAPORTU 2.0</span><h2>Fırsat Sahibinin Kabiliyet Sinyalleri</h2></div>
      {capability.summary&&<p>{capability.summary}</p>}
      <p><b>Kabiliyet:</b> {capability.capabilities?.length?capability.capabilities.join(' · '):'Belirtilmedi'}</p>
      <p><b>Ürün / hizmet:</b> {capability.products_services?.length?capability.products_services.join(' · '):'Belirtilmedi'}</p>
      <p><b>Hizmet bölgesi:</b> {capability.service_regions?.length?capability.service_regions.join(' · '):'Belirtilmedi'}</p>
      <p><b>Sertifika / standart:</b> {capability.certifications?.length?capability.certifications.join(' · '):'Belirtilmedi'}</p>
      <p><b>Makine parkı:</b> {capability.machines?.length?capability.machines.map((m:any)=>m.name+' × '+m.count).join(' · '):'Belirtilmedi'}</p>
      <p><b>Proses:</b> {capability.processes?.length?capability.processes.join(' · '):'Belirtilmedi'}</p>
      <p><b>Tolerans / teknik sınır:</b> {capability.tolerances?.length?capability.tolerances.join(' · '):'Belirtilmedi'}</p>
      <p><b>Kapasite:</b> {capability.capacity_value?capability.capacity_value+' '+(capability.capacity_unit||'')+' / '+(capability.capacity_period||'dönem'):'Belirtilmedi'}</p>
      <p><b>Vardiya / hizmet yarıçapı:</b> {capability.shift_count||'—'} / {capability.service_radius_km?capability.service_radius_km+' km':'—'}</p>
      <div className="actions"><span className="badge">{capability.provider_verified?'Şirket doğrulandı':'Doğrulama yok'}</span><span className="badge">{capability.approved_documents||0} onaylı belge</span><span className="badge">{capability.completed_operations||0} tamamlanan işlem</span></div>
      <p className="muted">Firma kimliği ve hassas iletişim bilgileri Keşfet aşamasında açılmaz. Kabiliyet beyanları ile WEONDU tarafından doğrulanmış sinyaller ayrı gösterilir.</p>
      {categoryVerification&&<div className="category-verification-banner"><b>✓ {categoryVerification.category_name} kategorisi doğrulandı</b><span>{categoryVerification.evidence_summary||'Kategori yetkinliği WEONDU tarafından doğrulanmıştır.'}</span><small>{categoryVerification.expires_at?'Geçerlilik: '+fmtDate(categoryVerification.expires_at):'Süresiz kayıt'}</small></div>}
      {verification&&<div style={{marginTop:12}}><div className="eyebrow">DOĞRULAMA VERİ KATMANI</div><div className="actions">
        {verification.trade_registry_verified&&<span className="badge">Ticaret kaydı doğrulandı</span>}
        {verification.tax_registration_verified&&<span className="badge">Vergi kaydı doğrulandı</span>}
        {verification.domain_verified&&<span className="badge">Alan adı doğrulandı</span>}
        {verification.contact_verified&&<span className="badge">İletişim doğrulandı</span>}
        {verification.provider_verified&&<span className="badge">Şirket doğrulandı</span>}
        <span className="badge">{verification.approved_documents||0} onaylı belge</span>
        {verification.external_verified_checks>0&&<span className="badge">{verification.external_verified_checks} API doğrulaması</span>}
      </div><p className="muted">Yalnız WEONDU sisteminde gerçekten doğrulanmış kontroller gösterilir; eksik doğrulama varmış gibi sunulmaz.</p></div>}
    </section>}

    {user&&owner&&<section className="card" style={{marginTop:16}}>
      <div className="pagehead"><h3>Gelen Teklifler / İlgiler</h3><Link className="btn navy" href={"/firsatlar/"+post.id+"/karsilastir"}>Teklifleri Karşılaştır</Link></div>
      {!responses.length&&<p className="muted">Henüz yanıt gelmedi.</p>}
      <div className="grid2">{responses.map((r:any)=><div className="card" key={r.id}>
        <b><IdentityNameServer name={r.companies?.name||'Firma'} entityType="company" entityId={r.companies?.id||r.company_id} className="compact"/></b> · {r.companies?.city||''}
        <p><b>{r.response_kind==='offer'?amount(r.amount,r.currency):'İlgileniyorum'}</b></p>
        {r.lead_time_days!=null&&<p><b>Termin:</b> {r.lead_time_days} gün</p>}
        {r.note&&<p className="muted">{r.note}</p>}
        <StatusBadge status={r.status}/>
        {r.status==='submitted'&&post.status==='active'&&(post.presentation_type!=='property'||propertyTradeGate?.allowed)&&<ActionForm action={acceptMarketResponse} retryOnReconnect><input type="hidden" name="response_id" value={r.id}/><input type="hidden" name="post_id" value={post.id}/><button className="btn gold">Yanıtı Kabul Et</button></ActionForm>}
        {['submitted','accepted'].includes(r.status)&&(post.presentation_type!=='property'||propertyConnectGate?.allowed)&&<details className="connect-inline"><summary>Connect görüşmesi planla</summary><ConnectRequestForm marketResponseId={r.id}/></details>}
      </div>)}</div>
      <div className="actions" style={{marginTop:16}}>
        {post.status==='active'&&['goods_demand','service_demand'].includes(post.kind)&&<Link className="btn gold" href={'/firsatlar/tedarik/yeni?source='+post.id}>Tedarik Projesine Dönüştür</Link>}
        {post.status==='active'&&<ActionForm action={withdrawMarketPost} confirmMessage="Bu fırsat kaydını geri çekmek istediğinizden emin misiniz?"><input type="hidden" name="post_id" value={post.id}/><button className="btn danger">Kaydı Geri Çek</button></ActionForm>}
        {post.status==='matched'&&<Link className="btn navy" href={'/islemler/'+post.id}>İşlem Odasına Git</Link>}
      </div>
    </section>}

    {user&&!owner&&profile?.role!=='admin'&&post.status==='active'&&(()=>{
      if(post.presentation_type==='property'&&!propertyTradeGate?.allowed)return <section className="card property-action-blocked" style={{marginTop:16}}><div className="warningbox"><b>Ticari gayrimenkul yanıtı verilemez.</b> {(propertyTradeGate?.blockers||[]).join(' · ')}</div></section>
      const bafo=Array.isArray(mine?.market_bafo_requests)?mine?.market_bafo_requests?.[0]:mine?.market_bafo_requests
      if(bafo?.status==='requested') return <>
        <JointOfferPanel postId={post.id} phase="bafo" snapshot={jointBafo} canPrepare={canJointPrepare}/>
        {!jointBafo&&<section className="card" style={{marginTop:16}}>
        <div className="eyebrow">BAFO — SON VE EN İYİ TEKLİF</div>
        <h3>Nihai teklifiniz istendi</h3>
        <p className="muted">Son tarih: <b>{bafo.deadline}</b>{bafo.note?' · '+bafo.note:''}</p>
        <ActionForm className="form" action={submitMarketBafo}>
          <input type="hidden" name="response_id" value={mine.id}/><input type="hidden" name="post_id" value={post.id}/>
          <div className="grid2">
            <label>Nihai tutar<input name="amount" type="number" min="0.01" step="0.01" required defaultValue={mine.amount||''}/></label>
            <label>Para birimi<select name="currency" defaultValue={mine.currency||'TRY'}><option value="TRY">TL</option><option value="USD">USD</option><option value="EUR">EUR</option></select></label>
            <label>Nihai termin (gün)<input name="lead_time_days" type="number" min="0" max="3650" defaultValue={mine.lead_time_days||''}/></label>
          </div>
          <label>BAFO notu<textarea name="note" defaultValue={mine.note||''} placeholder="Son ve en iyi ticari koşullarınız"/></label>
          <button className="btn gold">BAFO Gönder</button>
        </ActionForm>
      </section>}
      </>
      if(bafo?.status==='submitted') return <><JointOfferPanel postId={post.id} phase="bafo" snapshot={jointBafo} canPrepare={false}/><section className="card" style={{marginTop:16}}><div className="okbox">BAFO gönderildi. İlk teklifiniz ve nihai teklifiniz ayrı kayıt olarak korunuyor.</div></section></>
      return <>
      <JointOfferPanel postId={post.id} phase="initial" snapshot={jointInitial} canPrepare={canJointPrepare}/>
      {!jointInitial&&<section className="card" style={{marginTop:16}}>
      <h3>{kindAction[post.kind]||'Yanıt Ver'}</h3>
      <ActionForm className="form" action={submitMarketResponse} retryOnReconnect>
        <input type="hidden" name="post_id" value={post.id}/>
        <div className="grid2">
          <label>Yanıt türü<select name="response_kind" defaultValue={mine?.response_kind||'offer'}><option value="offer">Fiyat teklifi</option><option value="interest">İlgileniyorum / görüşmek istiyorum</option></select></label>
          <label>Teklif tutarı<input name="amount" type="number" min="0.01" step="0.01" defaultValue={mine?.amount||''} placeholder="İlgi bildiriminde boş bırakın"/></label>
          <label>Para birimi<select name="currency" defaultValue={mine?.currency||'TRY'}><option value="TRY">TL</option><option value="USD">USD</option><option value="EUR">EUR</option></select></label>
          <label>Termin (gün)<input name="lead_time_days" type="number" min="0" max="3650" defaultValue={mine?.lead_time_days||''}/></label>
        </div>
        <label>Not<textarea name="note" defaultValue={mine?.note||''} placeholder="Teknik uygunluk, teslim, kapasite veya görüşme notu"/></label>
        <button className="btn gold">{mine?'Yanıtı Güncelle':'Gönder'}</button>
      </ActionForm>
      {mine?.status==='submitted'&&<ActionForm action={withdrawMarketResponse} confirmMessage="Bu yanıtı geri çekmek istediğinizden emin misiniz?"><input type="hidden" name="response_id" value={mine.id}/><input type="hidden" name="post_id" value={post.id}/><button className="btn danger">Yanıtımı Geri Çek</button></ActionForm>}
      {mine&&['submitted','accepted'].includes(mine.status)&&<details className="connect-inline"><summary>Connect görüşmesi planla</summary><ConnectRequestForm marketResponseId={mine.id}/></details>}
    </section>}
    </>})()}
  </main>
}
