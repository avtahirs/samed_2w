import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import StatusBadge from '@/components/StatusBadge'
import {requireCompanyUser} from '@/lib/auth'
import {fmtDate} from '@/lib/utils'
import {
  updateAccountSettings,updateCapabilityPassport
} from '@/app/actions/core'
import {updateMyWeonduHandle,updateIdentityImage} from '@/app/actions/identity'
import IdentityImagePicker from '@/components/IdentityImagePicker'
import IdentityNameServer from '@/components/IdentityNameServer'
import {ProfileDocumentManager} from '@/components/ProfileDocuments'
import {
  inviteExistingCompanyMember,setCompanyMemberRoles,setCompanyMemberAdmin,
  removeCompanyMember,cancelCompanyMemberInvite
} from '@/app/actions/company-team'
import {saveCompanyTransactionPolicy,setCompanyTransactionPolicyActive} from '@/app/actions/company-policies'
import {saveFinancialAuthority,removeFinancialAuthority,setFinancialAuthorityMatrixEnabled} from '@/app/actions/company-authority'
import {createCompanyDelegation,revokeCompanyDelegation,setCompanyFourEyes} from '@/app/actions/company-governance'

async function safeData<T>(request:PromiseLike<{data:T|null,error:any}>,fallback:T):Promise<T>{
  try{
    const result=await request
    return result.error||result.data==null?fallback:result.data
  }catch{
    return fallback
  }
}

function csv(v:any){return Array.isArray(v)?v.join(', '):''}
function machinesText(v:any){
  return Array.isArray(v)?v.map((m:any)=>[m?.name,m?.count||1,m?.note||''].filter((x:any)=>x!==''&&x!=null).join(' | ')).join('\n'):''
}

const roleLabel:Record<string,string>={
  manager:'Yönetici',procurement:'Satın Alma',budget_owner:'Bütçe Sahibi',
  legal_compliance:'Hukuk / Uyum',finance:'Finans',operations:'Operasyon',final_authority:'Nihai Yetkili'
}
const permLabel:Record<string,string>={
  'company.members_manage':'Ekip ve Yetki Yönetimi','company.settings_manage':'Şirket Ayarları',
  'trade.create':'Talep / Sunum Oluştur','trade.respond':'Teklif / Yanıt Ver','trade.accept':'Teklif Kabul Et',
  'transaction.view':'İşlem Odasını Gör','transaction.operate':'İşlem Operasyonu','transaction.confirm':'Dış Aşama Onayı',
  'transaction.dispute':'Uyuşmazlık Yönetimi','approval.manage':'İç Onay Zinciri Yönetimi',
  'approval.manager':'Yönetici Onayı','approval.budget':'Bütçe Onayı','approval.legal':'Hukuk / Uyum Onayı',
  'approval.final':'Nihai Şirket Onayı','approval.policy_manage':'İşlem Politikalarını Yönet',
  'compliance.view':'Uyum Kayıtlarını Gör','finance.view':'Finansal Koşulları Gör',
  'finance.authority_manage':'Parasal Yetki Matrisini Yönet',
  'company.delegation_manage':'Vekâlet ve Dört Göz Yönetimi',
  'billing.view':'Ücretlendirme ve Credit Gör','billing.manage':'Ücretlendirme Yönet'
}
const moduleLabel:Record<string,string>={all:'Tüm İşlemler',market:'Ticaret'}
const gateLabel:Record<string,string>={before_execution:'İlk icra aşamasından önce',before_completion:'Kapanıştan önce'}
const complianceOptions=[
  ['kyb_registration','KYB / şirket sicili'],['sanctions_screening','Yaptırım taraması'],
  ['beneficial_owner','Nihai faydalı sahip'],['signatory_authority','Temsil / imza yetkisi'],
  ['tax_registry','Vergi kaydı'],['adverse_media','Olumsuz medya taraması'],['bank_account','Banka hesabı doğrulaması']
]
const actionLabel:Record<string,string>={
  trade_accept:'Teklif / Ticari Kabul',approval_manager:'Yönetici İç Onayı',approval_budget:'Bütçe İç Onayı',
  approval_legal:'Hukuk / Uyum İç Onayı',approval_final:'Nihai Şirket İç Onayı',
  milestone_confirm:'Milestone / Dış Aşama Onayı',transaction_complete:'İşlem Kapanışı'
}
const periodLabel:Record<string,string>={day:'gün',week:'hafta',month:'ay',year:'yıl'}
const delegablePermissions=[
  ['trade.create','Talep / Sunum Oluştur'],['trade.respond','Teklif / Yanıt Ver'],['trade.accept','Teklif Kabul Et'],
  ['transaction.view','İşlem Odasını Gör'],['transaction.operate','İşlem Operasyonu'],
  ['transaction.confirm','Dış Aşama Onayı'],['transaction.dispute','Uyuşmazlık Yönetimi'],
  ['approval.manager','Yönetici Onayı'],['approval.budget','Bütçe Onayı'],
  ['approval.legal','Hukuk / Uyum Onayı'],['approval.final','Nihai Şirket Onayı'],
  ['compliance.view','Uyum Kayıtlarını Gör'],['finance.view','Finansal Koşulları Gör']
] as const

function PersonSelect({name,members,permission,selected}:{name:string,members:any[],permission:string,selected?:string|null}){
  const eligible=members.filter((m:any)=>m.permissions?.includes(permission))
  return <select name={name} defaultValue={selected||''}>
    <option value="">Yetkili seçin</option>
    {eligible.map((m:any)=><option key={m.user_id} value={m.user_id}>{m.full_name||m.user_id}{m.job_title?' · '+m.job_title:''}</option>)}
  </select>
}

function PolicyForm({members,policy}:{members:any[],policy?:any}){
  const checks=policy?.required_compliance_checks||[]
  return <ActionForm className="form policy-editor" action={saveCompanyTransactionPolicy}>
    {policy?.id&&<input type="hidden" name="policy_id" value={policy.id}/>}
    <div className="grid2">
      <label>Politika adı<input name="name" required maxLength={160} defaultValue={policy?.name||''} placeholder="Örn. 100.000 USD üzeri satın alma"/></label>
      <label>Öncelik<input name="priority" type="number" min="1" max="1000" defaultValue={policy?.priority||100}/></label>
      <label>İşlem türü<select name="module_code" defaultValue={policy?.module_code==='all'?'all':'market'}>{Object.entries(moduleLabel).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
      <label>Kontrol kapısı<select name="gate_mode" defaultValue={policy?.gate_mode||'before_execution'}>{Object.entries(gateLabel).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
      <label>Asgari tutar<input name="amount_min" type="number" min="0" step="0.01" defaultValue={policy?.amount_min??''}/></label>
      <label>Para birimi<select name="amount_currency" defaultValue={policy?.amount_currency||''}><option value="">Tutar koşulu yok</option>{['TRY','USD','EUR','GBP'].map(x=><option key={x}>{x}</option>)}</select></label>
      <label>GTİP / HS öneki<input name="hs_prefix" inputMode="numeric" maxLength={12} defaultValue={policy?.hs_prefix||''}/></label>
      <label>Ülke koşulu<input name="country_match" maxLength={100} defaultValue={policy?.country_match||''}/></label>
    </div>
    <label>Açıklama<textarea name="description" maxLength={2000} defaultValue={policy?.description||''}/></label>
    <div className="policy-condition-grid">
      <label className="role-check"><input type="checkbox" name="high_value_only" defaultChecked={!!policy?.high_value_only}/><span><b>Yalnız yüksek tutarlı işlem</b><small>WEONDU yüksek tutar sınıfını kullanır.</small></span></label>
      <label className="role-check"><input type="checkbox" name="new_counterparty_only" defaultChecked={!!policy?.new_counterparty_only}/><span><b>Yalnız yeni karşı taraf</b><small>Daha önce tamamlanmış ortak işlem yoksa eşleşir.</small></span></label>
      <label className="role-check"><input type="checkbox" name="require_trust_clear" defaultChecked={!!policy?.require_trust_clear}/><span><b>Güven kapısı tamamen açık</b><small>İnceleme durumu yeterli sayılmaz.</small></span></label>
      <label className="role-check"><input type="checkbox" name="require_shared_document" defaultChecked={!!policy?.require_shared_document}/><span><b>Ortak kanıt belgesi</b><small>Bağlı milestone belge olmadan geçemez.</small></span></label>
    </div>
    <div className="card policy-subcard">
      <div className="section-heading"><span>KURUM İÇİ ONAY</span><h3>Zorunlu Onay Kademeleri</h3></div>
      <div className="policy-approval-grid">
        <div><label><input type="checkbox" name="require_manager" defaultChecked={!!policy?.require_manager}/> Yönetici</label><PersonSelect name="manager_user_id" members={members} permission="approval.manager" selected={policy?.manager_user_id}/></div>
        <div><label><input type="checkbox" name="require_budget" defaultChecked={!!policy?.require_budget}/> Bütçe Sahibi</label><PersonSelect name="budget_user_id" members={members} permission="approval.budget" selected={policy?.budget_user_id}/></div>
        <div><label><input type="checkbox" name="require_legal" defaultChecked={!!policy?.require_legal}/> Hukuk / Uyum</label><PersonSelect name="legal_user_id" members={members} permission="approval.legal" selected={policy?.legal_user_id}/></div>
        <div><label><input type="checkbox" name="require_final" defaultChecked={!!policy?.require_final}/> Nihai Yetkili</label><PersonSelect name="final_user_id" members={members} permission="approval.final" selected={policy?.final_user_id}/></div>
      </div>
    </div>
    <div className="card policy-subcard">
      <div className="section-heading"><span>UYUM</span><h3>Zorunlu Karşı Taraf Kontrolleri</h3></div>
      <div className="policy-check-list">{complianceOptions.map(([v,l])=><label key={v}><input type="checkbox" name="compliance_checks" value={v} defaultChecked={checks.includes(v)}/> {l}</label>)}</div>
    </div>
    <label>Belge talimatı<textarea name="document_instruction" maxLength={1000} defaultValue={policy?.document_instruction||''}/></label>
    <input type="hidden" name="is_active" value="on"/>
    <button className="btn gold">{policy?'Yeni Revizyon Olarak Kaydet':'Politikayı Oluştur'}</button>
  </ActionForm>
}

export default async function CompanyCenter(){
  const {supabase,user,profile,companyId,memberRole}=await requireCompanyUser()

  const [{data:company,error:companyErr},{data:identityRows}]=await Promise.all([
    supabase.from('companies')
      .select('name,city,tax_number,address,sector,website,logo_path')
      .eq('id',companyId)
      .maybeSingle(),
    supabase.rpc('current_company_weondu_identity')
  ])
  if(companyErr)throw companyErr
  const identity=(identityRows as any[])?.[0]||null
  const logoPath=(company as any)?.logo_path||null
  const logoUrl=logoPath?supabase.storage.from('profile-media').getPublicUrl(logoPath).data.publicUrl:null
  const isCompanyAdmin=['company_admin','provider_admin'].includes(memberRole||'')

  const [
    canManageTeam,canPolicyManage,canAuthorityManage,canComplianceView,canCompanySettingsManage,canGovernanceManage,canBillingView,
    passport,snapshot,performanceSummary,categoryVerifications
  ]=await Promise.all([
    safeData(supabase.rpc('current_company_has_permission',{p_permission:'company.members_manage'}),false),
    safeData(supabase.rpc('current_company_has_permission',{p_permission:'approval.policy_manage'}),false),
    safeData(supabase.rpc('current_company_has_permission',{p_permission:'finance.authority_manage'}),false),
    safeData(supabase.rpc('current_company_has_permission',{p_permission:'compliance.view'}),false),
    safeData(supabase.rpc('current_company_has_permission',{p_permission:'company.settings_manage'}),false),
    safeData(supabase.rpc('current_company_has_permission',{p_permission:'company.delegation_manage'}),false),
    safeData(supabase.rpc('current_company_has_permission',{p_permission:'billing.view'}),false),
    safeData(supabase.from('company_capability_passports').select('*').eq('company_id',companyId).maybeSingle(),null as any),
    safeData(supabase.rpc('company_capability_snapshot',{p_company:companyId}),[] as any[]),
    safeData(supabase.rpc('company_performance_summary',{p_company:companyId}),[] as any[]),
    safeData(supabase.from('company_category_verifications').select('*').eq('company_id',companyId).order('updated_at',{ascending:false}),[] as any[])
  ])
  const snap=(snapshot as any[])?.[0]
  const perf=(performanceSummary as any[])?.[0]

  let billingSnapshot:any=null
  let billingCatalog:any[]=[]
  let billingUsage:any[]=[]
  let billingLedger:any[]=[]
  if(canBillingView){
    const [billingRows,catalog,usage,ledger]=await Promise.all([
      safeData(supabase.rpc('current_company_billing_snapshot'),[] as any[]),
      safeData(supabase.from('billing_action_catalog').select('action_code,label,module_code,base_credits,included_in_unlimited,description').eq('is_active',true).order('sort_order'),[] as any[]),
      safeData(supabase.from('company_credit_usage_events').select('id,action_code,nominal_credits,charged_credits,billing_mode,plan_code,charge_reason,reference_type,reference_id,created_at').eq('company_id',companyId).order('created_at',{ascending:false}).limit(20),[] as any[]),
      safeData(supabase.from('company_credit_ledger').select('id,delta_credits,balance_after,reason_code,note,created_at').eq('company_id',companyId).order('created_at',{ascending:false}).limit(20),[] as any[])
    ])
    billingSnapshot=(billingRows as any[])?.[0]||null
    billingCatalog=(catalog||[]) as any[]
    billingUsage=(usage||[]) as any[]
    billingLedger=(ledger||[]) as any[]
  }

  let team:any[]=[]; let matrix:any[]=[]; let invites:any[]=[]
  if(canManageTeam){
    const [t,m,i]=await Promise.all([
      safeData(supabase.rpc('company_team_snapshot'),[] as any[]),
      safeData(supabase.rpc('company_role_matrix'),[] as any[]),
      safeData(supabase.from('company_member_invites').select('id,email,status,expires_at,created_at,target_user_id').eq('company_id',companyId).eq('status','pending').order('created_at',{ascending:false}),[] as any[])
    ])
    team=t||[];matrix=m||[];invites=i||[]
  }
  const grouped=Object.entries(roleLabel).map(([code,label])=>({code,label,permissions:matrix.filter((x:any)=>x.role_code===code)}))

  let approvalMembers:any[]=[]; let policies:any[]=[]
  if(canPolicyManage){
    const [m,p]=await Promise.all([
      safeData(supabase.rpc('company_internal_approval_members'),[] as any[]),
      safeData(supabase.from('company_transaction_policies').select('*').eq('company_id',companyId).order('priority',{ascending:false}).order('updated_at',{ascending:false}),[] as any[])
    ])
    approvalMembers=m||[];policies=p||[]
  }

  let authorityRows:any[]=[]; let authoritySettings:any=null
  if(canAuthorityManage){
    const [r,s]=await Promise.all([
      safeData(supabase.rpc('company_financial_authority_snapshot'),[] as any[]),
      safeData(supabase.from('company_financial_authority_settings').select('*').eq('company_id',companyId).maybeSingle(),null as any)
    ])
    authorityRows=r||[];authoritySettings=s
  }
  const authorityMembers=new Map<string,any>()
  for(const row of authorityRows){
    if(!authorityMembers.has(row.user_id))authorityMembers.set(row.user_id,{...row,authorities:[]})
    if(row.action_code)authorityMembers.get(row.user_id).authorities.push(row)
  }
  const coreActions=['trade_accept','milestone_confirm','transaction_complete']
  const uncovered=coreActions.filter(a=>!authorityRows.some((x:any)=>x.action_code===a))

  let governanceMembers:any[]=[];let delegations:any[]=[];let governance:any=null
  if(canGovernanceManage){
    const [m,d,g]=await Promise.all([
      safeData(supabase.rpc('company_governance_members'),[] as any[]),
      safeData(supabase.rpc('company_delegation_snapshot'),[] as any[]),
      safeData(supabase.rpc('company_governance_snapshot'),[] as any[])
    ])
    governanceMembers=m||[]
    delegations=d||[]
    governance=(g as any[])?.[0]||null
  }
  const now=new Date()
  const defaultStart=new Date(now.getTime()+5*60*1000).toISOString().slice(0,16)
  const defaultEnd=new Date(now.getTime()+7*24*60*60*1000).toISOString().slice(0,16)
  const governanceDelegators=isCompanyAdmin?governanceMembers:governanceMembers.filter((m:any)=>m.user_id===user.id)

  let compliance:any[]=[]
  if(canComplianceView){
    compliance=await safeData(supabase.rpc('my_company_compliance_summary'),[] as any[])
  }



  return <main className="wrap company-center-page account-center-page company-account-center">
    <section className="account-center-profile company-account-profile">
      <div className="account-center-profile-main">
        <span className="platform-kicker">ŞİRKET HESABI</span>
        <h1><IdentityNameServer name={company?.name||'Şirketiniz'} entityType="company" entityId={companyId} className="large"/></h1>
        <div className="account-center-profile-facts">
          <div><span>WEONDU ID</span><b>{identity?.weondu_id||'—'}</b></div>
          <div><span>Kısa ad</span><b>{identity?.weondu_handle||'—'}</b></div>
          <div><span>Sektör</span><b>{company?.sector||'—'}</b></div>
          <div><span>Konum</span><b>{company?.city||'—'}</b></div>
          <div><span>Hesaptaki rolünüz</span><b>{['company_admin','provider_admin'].includes(memberRole||'')?'Şirket Yöneticisi':'Şirket Üyesi'}</b></div>
        </div>
      </div>
      <div className="account-center-profile-actions">
        <Link className="btn ghost" href="/dashboard">Kişisel Hesabıma Dön</Link>
        <Link className="btn gold" href={'/sirket/'+companyId}>Dışarıdan Görünen Şirket Profili</Link>
      </div>
    </section>

    <section className="account-section-list company-account-section-list" aria-label="Şirket hesabı bölümleri">
      <details className="account-center-section" id="section-bilgiler">
        <summary><span>01</span><div><b>Şirket Profili & Kimlik</b><small>Logo, şirket bilgileri, WEONDU kimliği ve dışarıdan görünen profil</small></div><em>+</em></summary>
        <div className="account-section-body">
        <div className="grid2 company-profile-management-grid">
          <section className="card company-logo-management">
            <div className="section-heading"><span>ŞİRKET LOGOSU</span><h3>Profil Logosu</h3></div>
            <p className="muted">Logo, şirket adının geçtiği alanlarda ve herkese açık şirket profilinde kullanılır.</p>
            <ActionForm className="form identity-media-form" action={updateIdentityImage}>
              <input type="hidden" name="company_id" value={companyId}/>
              <IdentityImagePicker kind="company" companyId={companyId} currentPath={logoPath} currentUrl={logoUrl}/>
              <button className="btn gold">Şirket Logosunu Kaydet</button>
            </ActionForm>
          </section>
          {identity&&<section className="card company-identity-management">
            <div className="section-heading"><span>WEONDU KİMLİĞİ</span><h3>{identity.weondu_id}</h3></div>
            <p className="muted">Kalıcı WEONDU ID değişmez. Kısa ad arama ve profil paylaşımında kullanılır.</p>
            <ActionForm className="form identity-handle-form" action={updateMyWeonduHandle}>
              <input type="hidden" name="company_id" value={companyId}/>
              <label>Şirket kısa adı
                <div className="weondu-handle-input"><span>W:</span><input name="weondu_handle" minLength={3} maxLength={32} defaultValue={String(identity.weondu_handle||'').replace(/^W:/i,'')} placeholder="sirketadi"/></div>
              </label>
              <button className="btn gold">Kısa Adı Kaydet</button>
            </ActionForm>
          </section>}
        </div>
    <section id="bilgiler" className="company-center-section">
      <div className="section-heading"><span>01 · ŞİRKET BİLGİLERİ</span><h2>Kurumsal Profil ve Yetkili</h2></div>
      <div className="grid2">
        <div className="card">
          <div className="company-summary-grid">
            <div><span>Şirket</span><strong><IdentityNameServer name={company?.name||'—'} entityType="company" entityId={companyId} className="compact"/></strong></div>
            <div><span>Sektör</span><strong>{company?.sector||'—'}</strong></div>
            <div><span>Şehir</span><strong>{company?.city||'—'}</strong></div>
            <div><span>VKN / Vergi No</span><strong>{company?.tax_number||'—'}</strong></div>
            <div><span>Web</span><strong>{company?.website||'—'}</strong></div>
            <div><span>Üyelik</span><strong>{['company_admin','provider_admin'].includes(memberRole||'')?'Şirket Yöneticisi':'Şirket Üyesi'}</strong></div>
            <div className="company-address"><span>Adres</span><strong>{company?.address||'—'}</strong></div>
          </div>
        </div>
        <div className="card">
          <ActionForm className="form" action={updateAccountSettings}>
            <h3>Bilgileri Düzenle</h3>
            <div className="grid2">
              <label>Ad Soyad<input name="full_name" defaultValue={profile.full_name||''} required/></label>
              <label>Görev / Ünvan<input name="job_title" defaultValue={(profile as any).job_title||''}/></label>
              <label>Telefon<input name="phone" defaultValue={profile.phone||''}/></label>
              <label>E-posta<input value={user.email||''} disabled/></label>
              <label>Firma adı<input name="company_name" defaultValue={company?.name||''} required/></label>
              <label>Şehir<input name="city" defaultValue={company?.city||''} required/></label>
              <label>Sektör<input name="sector" defaultValue={company?.sector||''}/></label>
              <label>Web sitesi<input name="website" type="url" defaultValue={company?.website||''}/></label>
              <label>VKN / Vergi No<input name="tax_number" defaultValue={company?.tax_number||''}/></label>
            </div>
            <label>Adres<textarea name="address" defaultValue={company?.address||''}/></label>
            <button className="btn navy">Bilgileri Kaydet</button>
          </ActionForm>
        </div>
      </div>
    </section>
        </div>
      </details>


      <details className="account-center-section" id="section-kabiliyet">
        <summary><span>02</span><div><b>Kabiliyet Pasaportu</b><small>Üretim, hizmet, ürün ve operasyon kabiliyetleri</small></div><em>+</em></summary>
        <div className="account-section-body">
    <section id="kabiliyet" className="company-center-section">
      <div className="section-heading"><span>02 · KABİLİYET PASAPORTU 2.0</span><h2>Şirketin Üretim / Hizmet Kapasitesi</h2></div>
      <section className="business-kpis">
        <div className="business-kpi"><span>Doğrulanmış Kategori</span><strong>{(categoryVerifications||[]).filter((v:any)=>v.status==='verified'&&(!v.expires_at||new Date(v.expires_at)>new Date())).length}</strong><small>Kategori bazlı güven</small></div>
        <div className="business-kpi"><span>Onaylı Belge</span><strong>{snap?.approved_documents||0}</strong><small>Geçerli doğrulama</small></div>
        <div className="business-kpi"><span>Tamamlanan İşlem</span><strong>{snap?.completed_operations||0}</strong><small>İşlem geçmişi</small></div>
        <div className="business-kpi"><span>Performans</span><strong>{perf?.performance_cards?perf.avg_overall+'/5':'—'}</strong><small>{perf?.performance_cards||0} kart</small></div>
      </section>
      <div className="grid2" style={{marginTop:12}}>
        <div className="card">
          <ActionForm className="form" action={updateCapabilityPassport}>
            <label>Kısa tanım<textarea name="summary" defaultValue={passport?.summary||''}/></label>
            <label>Ana kabiliyetler (virgülle)<input name="capabilities" defaultValue={csv(passport?.capabilities)}/></label>
            <label>Ürün / hizmetler (virgülle)<input name="products_services" defaultValue={csv(passport?.products_services)}/></label>
            <label>Hizmet verilen sektörler (virgülle)<input name="sectors" defaultValue={csv(passport?.sectors)}/></label>
            <label>Hizmet bölgeleri (virgülle)<input name="service_regions" defaultValue={csv(passport?.service_regions)}/></label>
            <label>Diller (virgülle)<input name="languages" defaultValue={csv(passport?.languages)}/></label>
            <label>Sertifika / standartlar (virgülle)<input name="certifications" defaultValue={csv(passport?.certifications)}/></label>
            <label>Makine parkı<textarea name="machines_text" defaultValue={machinesText(passport?.machines)} placeholder="Makine | adet | not"/></label>
            <label>Prosesler (virgülle)<input name="processes" defaultValue={csv(passport?.processes)}/></label>
            <label>Tolerans / teknik sınırlar (virgülle)<input name="tolerances" defaultValue={csv(passport?.tolerances)}/></label>
            <div className="grid2">
              <label>Sayısal kapasite<input name="capacity_value" type="number" min="0.001" step="0.001" defaultValue={passport?.capacity_value||''}/></label>
              <label>Kapasite birimi<input name="capacity_unit" defaultValue={passport?.capacity_unit||''}/></label>
              <label>Kapasite dönemi<select name="capacity_period" defaultValue={passport?.capacity_period||''}><option value="">Belirtilmedi</option><option value="day">Gün</option><option value="week">Hafta</option><option value="month">Ay</option><option value="year">Yıl</option></select></label>
              <label>Vardiya sayısı<input name="shift_count" type="number" min="1" max="4" defaultValue={passport?.shift_count||''}/></label>
              <label>Hizmet yarıçapı (km)<input name="service_radius_km" type="number" min="1" max="20000" defaultValue={passport?.service_radius_km||''}/></label>
            </div>
            <label>Minimum sipariş / operasyon<textarea name="minimum_order_note" defaultValue={passport?.minimum_order_note||''}/></label>
            <label>Kapasite notu<textarea name="capacity_note" defaultValue={passport?.capacity_note||''}/></label>
            <label className="inline-check"><input name="export_ready" type="checkbox" defaultChecked={passport?.export_ready}/> İhracata hazır</label>
            <label className="inline-check"><input name="open_to_sourcing" type="checkbox" defaultChecked={passport?.open_to_sourcing!==false}/> Sourcing eşleşmelerine açık</label>
            <button className="btn gold">Kabiliyet Pasaportunu Kaydet</button>
          </ActionForm>
        </div>
        <div className="card">
          <div className="section-heading"><span>ÖNİZLEME</span><h3>Karşı Tarafın Göreceği Yapı</h3></div>
          <p><b>Ana kabiliyetler:</b> {passport?.capabilities?.length?passport.capabilities.join(' · '):'—'}</p>
          <p><b>Ürün / hizmet:</b> {passport?.products_services?.length?passport.products_services.join(' · '):'—'}</p>
          <p><b>Sektörler:</b> {passport?.sectors?.length?passport.sectors.join(' · '):'—'}</p>
          <p><b>Bölgeler:</b> {passport?.service_regions?.length?passport.service_regions.join(' · '):'—'}</p>
          <p><b>Diller:</b> {passport?.languages?.length?passport.languages.join(' · '):'—'}</p>
          <p><b>Sertifikalar:</b> {passport?.certifications?.length?passport.certifications.join(' · '):'—'}</p>
          <p><b>Kapasite:</b> {passport?.capacity_value?passport.capacity_value+' '+(passport.capacity_unit||'')+' / '+(periodLabel[passport.capacity_period]||passport.capacity_period||'dönem'):'—'}</p>
          <p><b>İhracata hazır:</b> {passport?.export_ready?'Evet':'Belirtilmedi'}</p>
        </div>
      </div>
    </section>
        </div>
      </details>


      <details className="account-center-section" id="section-dogrulama">
        <summary><span>03</span><div><b>Doğrulama & Güven</b><small>Şirket doğrulaması, uyum kayıtları ve güven sinyalleri</small></div><em>+</em></summary>
        <div className="account-section-body">
    <section id="dogrulama" className="company-center-section">
      <div className="section-heading"><span>03 · DOĞRULAMA & UYUM</span><h2>Şirket Güven Sinyalleri</h2></div>
      <div className="grid2">
        <div className="card">
          <h3>Kategori Doğrulamaları</h3>
          {!categoryVerifications?.length&&<p className="muted">Henüz kategori doğrulaması yok.</p>}
          {(categoryVerifications||[]).map((v:any)=><div className="operation-row" key={v.id}>
            <span className="operation-module">{v.status}</span><b>{v.category_name}</b>
            <small>{v.evidence_summary||v.source_provider}</small><em>{v.expires_at?'Son: '+fmtDate(v.expires_at):'Süresiz'}</em>
          </div>)}
        </div>
        <div className="card">
          <h3>Uyum Kontrolleri</h3>
          {!canComplianceView&&<p className="muted">Bu kayıtları görme yetkiniz yok.</p>}
          {canComplianceView&&!compliance.length&&<p className="muted">Henüz şirket uyum kaydı yok.</p>}
          {compliance.map((x:any,i:number)=><div className="operation-row" key={x.check_type+'-'+i}>
            <span className="operation-module">{x.status}</span><b>{String(x.check_type).replaceAll('_',' ')}</b>
            <small>{x.source_provider}{x.expires_at?' · Son: '+fmtDate(x.expires_at):''}</small><em>{fmtDate(x.checked_at)}</em>
          </div>)}
        </div>
      </div>

      {(canComplianceView||canCompanySettingsManage)&&<div className="company-profile-documents-block">
        <ProfileDocumentManager ownerKind="company" companyId={companyId} canManage={!!canCompanySettingsManage}/>
      </div>}
    </section>
        </div>
      </details>


      <details className="account-center-section" id="section-ekip">
        <summary><span>04</span><div><b>Ekip & Yetkiler</b><small>Kullanıcılar, roller, izinler, vekâlet ve dört göz kuralı</small></div><em>+</em></summary>
        <div className="account-section-body">
    <section id="ekip" className="company-center-section">
      <div className="section-heading"><span>04 · EKİP & YETKİ MATRİSİ</span><h2>Ekip & Yetki Matrisi</h2></div>
      <p className="muted">Üyelik, fonksiyonel roller, efektif izinler, geçici vekâlet ve dört göz görev ayrılığı bu bölümde birlikte yönetilir. Parasal karar sınırları aynı Şirket Hesabı içindeki Yetki / Harcama Limitleri bölümünde tanımlanır.</p>
      <div id="faturalama-yetkisi" className="card" style={{marginBottom:12}}>
        <div className="section-heading"><span>FATURALAMA YÖNETİMİ</span><h3>Şirket Cüzdanı Yetkisi Nasıl Verilir?</h3></div>
        <ol className="permission-guide">
          <li><b>Şirket Hesabı → Ekip & Yetkiler</b> bölümünde yetki verilecek kullanıcıyı bulun.</li>
          <li>Kullanıcının rol düzenleme alanında <b>Finans</b> rolünü seçin. Bu rol Faturalama Yönetimi yetkisini içerir.</li>
          <li><b>Rolleri Kaydet</b> düğmesine basın.</li>
          <li>Kullanıcı daha sonra Cüzdan ekranına döndüğünde şirket Credit yükleme ve şirket fatura bilgilerini düzenleme alanları açılır.</li>
        </ol>
        <p className="muted">Şirket admini tam yetkilidir. Normal şirket üyelerinde yetkiler atanan fonksiyonel roller üzerinden verilir.</p>
      </div>
      {!canManageTeam&&<div className="card"><p className="muted">Ekip ve rol yönetimini yalnız şirket yetki yöneticileri değiştirebilir.</p></div>}
      {!!canManageTeam&&<>
        <div className="grid2">
          <div className="card">
            <h3>WEONDU Hesabını Davet Et</h3>
            <ActionForm className="form" action={inviteExistingCompanyMember}>
              <label>E-posta<input name="email" type="email" required/></label>
              <button className="btn gold">Davet Gönder</button>
            </ActionForm>
          </div>
          <div className="card">
            <h3>Rol Modeli</h3>
            <p className="muted">Şirket admini tam yetkilidir. Normal üyeler yalnız atanan fonksiyonel rollerin izinlerini kullanır.</p>
            <p><b>Bekleyen davet:</b> {invites.length}</p>
          </div>
        </div>
        {!!invites.length&&<div className="card" style={{marginTop:12}}>{invites.map((i:any)=><div className="operation-row" key={i.id}>
          <span className="operation-module">DAVET</span><b>{i.email}</b><small>Son: {fmtDate(i.expires_at)}</small>
          <em><ActionForm action={cancelCompanyMemberInvite}><input type="hidden" name="invite_id" value={i.id}/><button className="btn ghost">İptal</button></ActionForm></em>
        </div>)}</div>}
        <div className="team-permission-list" style={{marginTop:12}}>{team.map((m:any)=>{
          const isAdmin=['company_admin','provider_admin'].includes(m.member_role)
          const isSelf=m.user_id===user.id
          return <article className={'team-member-card'+(isAdmin?' admin':'')} key={m.user_id}>
            <div className="team-member-head"><div><span>{isAdmin?'ŞİRKET ADMİNİ':'ŞİRKET ÜYESİ'}</span><h3><IdentityNameServer name={m.full_name||m.email||'Üye'} entityType="user" entityId={m.user_id}/></h3><small>{m.job_title||'Görev belirtilmedi'} · {m.email||'—'}</small></div><div className="team-member-badges">{(m.function_roles||[]).map((r:string)=><span className="badge" key={r}>{roleLabel[r]||r}</span>)}</div></div>
            {isAdmin?<div className="admin-permission-note"><b>Tam yetki</b><span>Şirket admini bütün izinleri taşır.</span></div>:<ActionForm className="role-assignment-form" action={setCompanyMemberRoles}>
              <input type="hidden" name="user_id" value={m.user_id}/>
              <div className="role-checkbox-grid">{grouped.map(r=><label key={r.code} className="role-check"><input type="checkbox" name="roles" value={r.code} defaultChecked={(m.function_roles||[]).includes(r.code)}/><span><b>{r.label}</b><small>{r.permissions.map((p:any)=>p.permission_name).join(' · ')}</small></span></label>)}</div>
              <button className="btn navy">Rolleri Kaydet</button>
            </ActionForm>}
            <details className="member-permissions"><summary>Efektif izinleri göster ({m.permissions?.length||0})</summary><div className="permission-chip-list">{(m.permissions||[]).map((p:string)=><span key={p}>{permLabel[p]||p}</span>)}</div></details>
            {!isSelf&&<div className="team-member-admin-actions">
              <ActionForm action={setCompanyMemberAdmin}><input type="hidden" name="user_id" value={m.user_id}/><input type="hidden" name="make_admin" value={isAdmin?'false':'true'}/><button className="btn secondary">{isAdmin?'Admin Yetkisini Kaldır':'Şirket Admini Yap'}</button></ActionForm>
              <details className="member-remove"><summary>Üyeliği sonlandır</summary><ActionForm action={removeCompanyMember}><input type="hidden" name="user_id" value={m.user_id}/><label>Onay için REMOVE yazın<input name="confirm" required/></label><button className="btn danger">Şirketten Çıkar</button></ActionForm></details>
            </div>}
          </article>
        })}</div>
      </>}

      <div className="governance-zone">
        <div className="section-heading"><span>VEKÂLET & DÖRT GÖZ</span><h3>Geçici Yetki Devri ve Görev Ayrılığı</h3></div>
        {!canGovernanceManage&&<div className="card"><p className="muted">Vekâlet ve dört göz kurallarını yalnız kurumsal yönetişim yetkisine sahip kullanıcılar değiştirebilir.</p></div>}
        {!!canGovernanceManage&&<>
          <div className="grid2 governance-grid">
            <div className="card">
              <div className="section-heading"><span>GEÇİCİ VEKÂLET</span><h3>Zaman Sınırlı Yetki Devri</h3></div>
              <p className="muted">Vekil yalnız devreden kişinin doğrudan sahip olduğu izin ve parasal sınırlar içinde hareket eder. Devreden kişinin yetkisi düşerse vekilin efektif yetkisi de otomatik daralır.</p>
              <ActionForm className="form" action={createCompanyDelegation}>
                <div className="grid2">
                  <label>Yetkiyi devreden<select name="delegator_user_id" required defaultValue="">
                    <option value="" disabled>Kullanıcı seçin</option>
                    {governanceDelegators.map((m:any)=><option key={m.user_id} value={m.user_id}>{m.full_name||m.user_id}{m.job_title?' · '+m.job_title:''}</option>)}
                  </select></label>
                  <label>Vekil<select name="delegate_user_id" required defaultValue="">
                    <option value="" disabled>Kullanıcı seçin</option>
                    {governanceMembers.map((m:any)=><option key={m.user_id} value={m.user_id}>{m.full_name||m.user_id}{m.job_title?' · '+m.job_title:''}</option>)}
                  </select></label>
                  <label>Başlangıç<input name="starts_at" type="datetime-local" required defaultValue={defaultStart}/></label>
                  <label>Bitiş<input name="ends_at" type="datetime-local" required defaultValue={defaultEnd}/></label>
                </div>
                <label>Gerekçe<textarea name="reason" required minLength={5} maxLength={1000} placeholder="Örn. Satın alma yöneticisinin yıllık izin süresince teklif kabul ve bütçe onayı vekâleti."/></label>
                <div className="delegation-permission-box">
                  <b>Devredilecek fonksiyonel izinler</b>
                  <div className="policy-check-list">{delegablePermissions.map(([code,label])=><label key={code}><input type="checkbox" name="permissions" value={code}/> {label}</label>)}</div>
                </div>
                <div className="delegation-financial-box">
                  <b>Parasal vekâlet — isteğe bağlı, en fazla 3 sınır</b>
                  {[1,2,3].map(i=><div className="delegation-financial-row" key={i}>
                    <select name={'financial_action_'+i} defaultValue=""><option value="">Parasal yetki yok</option>{Object.entries(actionLabel).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select>
                    <select name={'financial_currency_'+i} defaultValue="USD">{['TRY','USD','EUR','GBP'].map(c=><option key={c}>{c}</option>)}</select>
                    <input name={'financial_amount_'+i} type="number" min="0.01" step="0.01" placeholder="Limit"/>
                    <label className="inline-check"><input name={'financial_unlimited_'+i} type="checkbox"/> Sınırsız</label>
                  </div>)}
                </div>
                <button className="btn gold">Geçici Vekâlet Oluştur</button>
              </ActionForm>
            </div>

            <div className="card four-eyes-card">
              <div className="section-heading"><span>GÖREV AYRILIĞI</span><h3>Dört Göz Kuralı</h3></div>
              <p className="muted">Etkin olduğunda işlemi başlatan veya kurum içi zinciri hazırlayan kişi seçilen kritik kararı aynı işlemde tek başına veremez. En az iki aktif şirket üyesi gerekir.</p>
              {isCompanyAdmin?<ActionForm className="form" action={setCompanyFourEyes}>
                <label className="role-check"><input type="checkbox" name="enabled" defaultChecked={!!governance?.four_eyes_enabled}/><span><b>Dört göz kuralını etkinleştir</b><small>Başlatan / hazırlayan ile kritik kararı veren kişi ayrılır.</small></span></label>
                <div className="policy-check-list">
                  <label><input type="checkbox" name="trade_accept" defaultChecked={governance?.trade_accept!==false}/> Teklif / ticari kabul</label>
                  <label><input type="checkbox" name="internal_approval" defaultChecked={governance?.internal_approval!==false}/> Kurum içi onay</label>
                  <label><input type="checkbox" name="milestone_confirm" defaultChecked={governance?.milestone_confirm!==false}/> Milestone / dış aşama onayı</label>
                  <label><input type="checkbox" name="transaction_complete" defaultChecked={governance?.transaction_complete!==false}/> İşlem kapanışı</label>
                </div>
                <button className="btn navy">Dört Göz Kuralını Kaydet</button>
              </ActionForm>:<div className="notice">Şirket çapındaki dört göz ayarını yalnız şirket admini değiştirebilir.</div>}
              <div className="governance-stat">
                <span>Aktif geçici vekâlet</span><b>{governance?.active_delegations||0}</b>
              </div>
            </div>
          </div>

          <div className="card" style={{marginTop:12}}>
            <div className="section-heading"><span>VEKÂLET KAYITLARI</span><h3>Aktif ve Geçmiş Yetki Devirleri</h3></div>
            {!delegations.length&&<div className="empty-premium compact"><b>Henüz geçici vekâlet yok.</b><span>İlk yetki devrini yukarıdaki formdan oluşturabilirsiniz.</span></div>}
            <div className="delegation-list">{delegations.map((d:any)=>{
              const live=d.status==='active'&&new Date(d.starts_at)<=now&&new Date(d.ends_at)>now
              const future=d.status==='active'&&new Date(d.starts_at)>now
              return <article className={'delegation-card '+(live?'live':future?'future':'closed')} key={d.delegation_id}>
                <div className="section-heading inline"><div><span>{live?'AKTİF':future?'PLANLI':d.status==='revoked'?'İPTAL':'SÜRESİ DOLDU'}</span><h4>{d.delegator_name||d.delegator_user_id} → {d.delegate_name||d.delegate_user_id}</h4></div><span className="badge">{fmtDate(d.starts_at)} — {fmtDate(d.ends_at)}</span></div>
                <p>{d.reason}</p>
                <div className="permission-chip-list">{(d.permission_codes||[]).map((p:string)=><span key={p}>{permLabel[p]||p}</span>)}</div>
                {!!d.financial_authorities?.length&&<div className="policy-facts">{d.financial_authorities.map((a:any,i:number)=><span key={a.action_code+'-'+a.currency+'-'+i}><b>{actionLabel[a.action_code]||a.action_code}:</b> {a.is_unlimited?'Sınırsız':new Intl.NumberFormat('tr-TR').format(Number(a.max_amount))+' '+a.currency}</span>)}</div>}
                {d.status==='active'&&(isCompanyAdmin||d.delegator_user_id===user.id||d.delegate_user_id===user.id)&&<ActionForm action={revokeCompanyDelegation}><input type="hidden" name="delegation_id" value={d.delegation_id}/><button className="btn danger">Vekâleti İptal Et</button></ActionForm>}
              </article>
            })}</div>
          </div>
        </>}
      </div>
    </section>
        </div>
      </details>


      <details className="account-center-section" id="section-politikalar">
        <summary><span>05</span><div><b>İşlem Politikaları</b><small>Şirketin ticari işlemlerde uyguladığı iç kontrol kuralları</small></div><em>+</em></summary>
        <div className="account-section-body">
    <section id="politikalar" className="company-center-section">
      <div className="section-heading"><span>05 · İŞLEM POLİTİKALARI</span><h2>Şirket Nasıl İşlem Yapar?</h2></div>
      {!canPolicyManage&&<div className="card"><p className="muted">İşlem politikalarını yalnız politika yönetme yetkisine sahip kullanıcılar değiştirebilir.</p></div>}
      {!!canPolicyManage&&<>
        <div className="grid2 policy-overview">
          <div className="card"><h3>Koşul → Kontrol → Kapı</h3><p className="muted">Tutar, yeni karşı taraf, GTİP veya ülke koşullarına göre iç onay, uyum, güven ve belge şartlarını otomatik uygulayın. Daha önce işleme uygulanmış revizyonlar korunur.</p></div>
          <div className="card"><h3>Aktif Politikalar</h3><p><b>{policies.filter((p:any)=>p.is_active).length}</b> aktif / {policies.length} toplam</p></div>
        </div>
        <div className="card" style={{marginTop:12}}><details open={!policies.length}><summary>Yeni işlem politikası oluştur</summary><PolicyForm members={approvalMembers}/></details></div>
        <div className="policy-list" style={{marginTop:12}}>{policies.map((p:any)=><article className={'policy-card '+(p.is_active?'active':'inactive')} key={p.id}>
          <div className="section-heading inline"><div><span>{p.is_active?'AKTİF':'PASİF'} · Rev. {p.revision} · Öncelik {p.priority}</span><h3>{p.name}</h3></div><span className="badge">{moduleLabel[p.module_code]} · {gateLabel[p.gate_mode]}</span></div>
          {p.description&&<p>{p.description}</p>}
          <div className="policy-facts">
            {p.amount_min!=null&&<span>≥ {new Intl.NumberFormat('tr-TR').format(Number(p.amount_min))} {p.amount_currency}</span>}
            {p.high_value_only&&<span>Yüksek tutar</span>}{p.new_counterparty_only&&<span>Yeni karşı taraf</span>}
            {p.hs_prefix&&<span>GTİP {p.hs_prefix}*</span>}{p.country_match&&<span>Ülke: {p.country_match}</span>}
            {p.require_manager&&<span>Yönetici</span>}{p.require_budget&&<span>Bütçe</span>}{p.require_legal&&<span>Hukuk/Uyum</span>}{p.require_final&&<span>Nihai onay</span>}
            {p.require_trust_clear&&<span>Güven açık</span>}{p.require_shared_document&&<span>Belge zorunlu</span>}
          </div>
          <div className="policy-card-actions">
            <ActionForm action={setCompanyTransactionPolicyActive}><input type="hidden" name="policy_id" value={p.id}/><input type="hidden" name="active" value={p.is_active?'false':'true'}/><button className="btn secondary">{p.is_active?'Yeni İşlemler İçin Pasif Yap':'Aktif Yap'}</button></ActionForm>
            <details><summary>Düzenle / yeni revizyon</summary><PolicyForm members={approvalMembers} policy={p}/></details>
          </div>
        </article>)}</div>
      </>}
    </section>
        </div>
      </details>


      <details className="account-center-section" id="section-yetki-limitleri">
        <summary><span>06</span><div><b>Yetki / Harcama Limitleri</b><small>Parasal karar ve imza sınırları</small></div><em>+</em></summary>
        <div className="account-section-body">
    <section id="yetki-limitleri" className="company-center-section">
      <div className="section-heading"><span>06 · YETKİ LİMİTLERİ</span><h2>Harcama ve İmza Matrisi</h2></div>
      {!canAuthorityManage&&<div className="card"><p className="muted">Parasal yetki limitlerini yalnız yetki matrisi yöneticileri değiştirebilir.</p></div>}
      {!!canAuthorityManage&&<>
        <div className="grid2 authority-overview">
          <div className="card">
            <h3>Matris Durumu</h3>
            <p className="muted">{authoritySettings?.enabled?'Aktif: finansal kararlar kullanıcı limitine tabidir.':'Pasif: önce limitleri tanımlayın, sonra matrisi etkinleştirin.'}</p>
            {!!uncovered.length&&<div className="alert danger"><b>Temel kapsama eksik:</b> {uncovered.map(x=>actionLabel[x]).join(' · ')}</div>}
            <ActionForm action={setFinancialAuthorityMatrixEnabled}><input type="hidden" name="enabled" value={authoritySettings?.enabled?'false':'true'}/><button className={authoritySettings?.enabled?'btn secondary':'btn gold'} disabled={!authoritySettings?.enabled&&uncovered.length>0}>{authoritySettings?.enabled?'Matrisi Pasif Yap':'Matrisi Etkinleştir'}</button></ActionForm>
          </div>
          <div className="card">
            <h3>Kur Çevrimi Yok · Limit Tanımla</h3>
            <ActionForm className="form authority-editor" action={saveFinancialAuthority}>
              <label>Kullanıcı<select name="user_id" required defaultValue=""><option value="" disabled>Üye seçin</option>{[...authorityMembers.values()].map((m:any)=><option key={m.user_id} value={m.user_id}>{m.full_name||m.user_id}</option>)}</select></label>
              <label>Karar türü<select name="action_code" defaultValue="trade_accept">{Object.entries(actionLabel).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
              <div className="grid2"><label>Para birimi<select name="currency" defaultValue="USD">{['TRY','USD','EUR','GBP'].map(c=><option key={c}>{c}</option>)}</select></label><label>Maksimum<input name="max_amount" type="number" min="0.01" step="0.01"/></label></div>
              <label className="inline-check"><input type="checkbox" name="unlimited"/> Sınırsız</label>
              <button className="btn gold">Yetki Limitini Kaydet</button>
            </ActionForm>
          </div>
        </div>
        <div className="authority-member-list" style={{marginTop:12}}>{[...authorityMembers.values()].map((m:any)=><article className="authority-member-card" key={m.user_id}>
          <div className="team-member-head"><div><span>{['company_admin','provider_admin'].includes(m.member_role)?'ŞİRKET ADMİNİ':'ŞİRKET ÜYESİ'}</span><h3><IdentityNameServer name={m.full_name||m.user_id} entityType="user" entityId={m.user_id}/></h3><small>{m.job_title||'Görev belirtilmedi'}</small></div><span className="badge">{m.authorities.length} limit</span></div>
          {!!m.authorities.length&&<div className="authority-grid">{m.authorities.map((a:any)=><div className="authority-limit-card" key={a.action_code+'-'+a.currency}><div><b>{actionLabel[a.action_code]||a.action_code}</b><span>{a.currency}</span></div><strong>{a.is_unlimited?'Sınırsız':new Intl.NumberFormat('tr-TR').format(Number(a.max_amount))+' '+a.currency}</strong><ActionForm action={removeFinancialAuthority}><input type="hidden" name="user_id" value={m.user_id}/><input type="hidden" name="action_code" value={a.action_code}/><input type="hidden" name="currency" value={a.currency}/><button className="btn ghost">Kaldır</button></ActionForm></div>)}</div>}
        </article>)}</div>
      </>}
    </section>
        </div>
      </details>


      <details className="account-center-section" id="section-ucretlendirme">
        <summary><span>07</span><div><b>Cüzdan & Faturalama</b><small>Plan, Credit, kullanım ve finansal kayıtlar</small></div><em>+</em></summary>
        <div className="account-section-body">
    <section id="ucretlendirme" className="company-center-section">
      <div className="section-heading"><span>07 · ÜCRETLENDİRME & CREDIT</span><h2>Plan, Kullanım ve WEONDU Credit</h2></div>
      {!canBillingView&&<div className="card">
        <p className="muted">Şirket ücretlendirme ve Credit kullanımını yalnız bu yetkiye sahip yöneticiler, finans kullanıcıları ve yetkilendirilmiş roller görebilir.</p>
        <Link className="btn ghost" href="/ucretlendirme">Genel Ücretlendirmeyi Gör</Link>
      </div>}
      {!!canBillingView&&billingSnapshot&&<>
        <div className="billing-summary-grid">
          <div className="card billing-kpi"><span>Dönem</span><strong>{billingSnapshot.billing_mode==='early_access'?'ERKEN ERİŞİM':'TİCARİ'}</strong><small>{billingSnapshot.billing_mode==='early_access'?'Şu anda tahsilat yok':'Aktif ticari ücretlendirme'}</small></div>
          <div className="card billing-kpi"><span>Plan</span><strong>{billingSnapshot.plan_code==='business_access'?'Business Access':billingSnapshot.plan_code==='unlimited_digital'?'Unlimited Digital':'Early Access'}</strong><small>{billingSnapshot.seats} kullanıcı</small></div>
          <div className="card billing-kpi"><span>Credit Bakiyesi</span><strong>{billingSnapshot.balance_credits}</strong><small>1 Credit ≈ ${billingSnapshot.credit_usd}</small></div>
          <div className="card billing-kpi"><span>Son 30 Gün</span><strong>{billingSnapshot.nominal_credits_30d} Credit</strong><small>{billingSnapshot.charged_credits_30d} tahsil edilen · {billingSnapshot.usage_events_30d} olay</small></div>
        </div>

        {billingSnapshot.billing_mode==='early_access'&&<div className="notice billing-early-access">
          <b>Erken erişim açık.</b> Sistem gerçek kullanımın nominal Credit karşılığını ölçüyor; bu dönemde şirket bakiyesinden Credit düşmüyor. Ticari moda geçiş ayrıca ve açıkça etkinleştirilir.
        </div>}

        <div className="grid2 billing-company-grid">
          <div className="card">
            <div className="section-heading"><span>CREDIT KATALOĞU</span><h3>Hangi Aksiyon Kaç Credit?</h3></div>
            <div className="billing-action-list">{billingCatalog.map((x:any)=><div className="billing-action-row" key={x.action_code}>
              <div><b>{x.label}</b><small>{x.description}</small></div>
              <span>{x.base_credits} Credit</span>
            </div>)}</div>
            <Link className="btn ghost" href="/ucretlendirme">Genel Paketleri Gör</Link>
          </div>

          <div className="card">
            <div className="section-heading"><span>SON KULLANIM</span><h3>Credit Kullanım Geçmişi</h3></div>
            {!billingUsage.length?<p className="muted">Henüz ölçülmüş Credit kullanımı yok.</p>:<div className="billing-usage-list">{billingUsage.map((x:any)=><div className="billing-usage-row" key={x.id}>
              <div><b>{billingCatalog.find((a:any)=>a.action_code===x.action_code)?.label||x.action_code}</b><small>{fmtDate(x.created_at)} · {x.reference_type}</small></div>
              <span className={x.charged_credits>0?'charged':'free'}>{x.charged_credits>0?'-'+x.charged_credits:x.nominal_credits+' nominal'}</span>
            </div>)}</div>}
          </div>
        </div>

        {!!billingLedger.length&&<div className="card billing-ledger-card">
          <div className="section-heading"><span>BAKİYE DEFTERİ</span><h3>Credit Hareketleri</h3></div>
          <div className="billing-ledger-list">{billingLedger.map((x:any)=><div className="billing-ledger-row" key={x.id}>
            <b>{x.delta_credits>0?'+':''}{x.delta_credits} Credit</b>
            <span>Bakiye: {x.balance_after}</span>
            <small>{x.note||x.reason_code} · {fmtDate(x.created_at)}</small>
          </div>)}</div>
        </div>}
      </>}
    </section>
        </div>
      </details>


      <details className="account-center-section" id="section-ticaret">
        <summary><span>08</span><div><b>Ticaret</b><small>Talep, sunum, teklif, sourcing ve Connect işlemleri</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-section-actions">
            <Link href="/firsatlar" className="account-section-link"><b>Ticaret Merkezi</b><small>Talep, sunum ve fırsatlarınızı yönetin</small></Link>
            <Link href="/firsatlar/yeni?kind=goods_demand" className="account-section-link"><b>Yeni Talep Aç</b><small>Ürün veya hizmet ihtiyacınızı yayınlayın</small></Link>
            <Link href="/teklifler" className="account-section-link"><b>Teklifler</b><small>Gelen ve verdiğiniz teklifleri takip edin</small></Link>
            <Link href="/connect" className="account-section-link"><b>Connect</b><small>İş bağlantılı görüşmeleri planlayın ve yönetin</small></Link>
          </div>
        </div>
      </details>

      <details className="account-center-section" id="section-islemler">
        <summary><span>09</span><div><b>İşlemler</b><small>Kabul sonrası icra, onay, belge ve kapanış süreçleri</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-section-actions">
            <Link href="/islemler" className="account-section-link"><b>İşlem Odaları</b><small>Aktif ve geçmiş işlemleri açın</small></Link>
            <Link href="/islemler/onay-bekleyenler" className="account-section-link"><b>Onay Bekleyenler</b><small>Yetkinize gelen karar ve onayları görün</small></Link>
          </div>
        </div>
      </details>

      <details className="account-center-section" id="section-work">
        <summary><span>10</span><div><b>WEONDU Work</b><small>Şirket ilanları, adaylar ve işveren işlemleri</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-section-actions">
            <Link href="/work" className="account-section-link"><b>Work Merkezi</b><small>Şirketin işveren alanına geçin</small></Link>
            <Link href="/work/jobs" className="account-section-link"><b>İlanlar</b><small>İlanları ve başvuruları yönetin</small></Link>
          </div>
        </div>
      </details>

    </section>
  </main>
}
