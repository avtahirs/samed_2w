import Link from 'next/link'
import { notFound } from 'next/navigation'
import ActionForm from '@/components/ActionForm'
import DirectFileField from '@/components/DirectFileField'
import RoleNav from '@/components/RoleNav'
import {ConnectRequestForm} from '@/components/ConnectForms'
import { addRoomNote,submitPerformanceCard,uploadRoomDocument,openTransactionCase,respondTransactionCase,configureTransactionMilestone,confirmTransactionMilestone,revokeTransactionMilestone,uploadMilestoneDocument,createInternalApprovalChain,decideInternalApprovalStep,restartInternalApprovalChain,declareExternalPaymentPaid,confirmExternalPaymentReceived,disputeExternalPayment,uploadExternalPaymentEvidence,declareTransactionResult,uploadTransactionResultEvidence } from '@/app/actions/transaction-room'
import {syncTransactionPolicies} from '@/app/actions/company-policies'
import {completeMarketPost,completeRentalRequest,completeTransferListing} from '@/app/actions/core'
import { requireCompanyUser } from '@/lib/auth'
import { fmtDate } from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const moduleLabel:Record<string,string>={market:'Ticaret',service:'Ticaret',rental:'Ticaret',transfer:'Ticaret'}
const moduleHref:Record<string,(id:string)=>string>={
  market:(id)=>'/firsatlar/'+id
}

export default async function TransactionRoom({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const {supabase,user,profile,companyId}=await requireCompanyUser()

  const [{data:summary},{data:room},{data:milestones},{data:milestoneEvents},{data:notes},{data:docs},{data:performance},{data:acceptedTerms},{data:cases},{data:approvalMembers},{data:approvalChains},{data:trustSnapshot},{data:myCompliance},{data:canOperate},{data:canConfirm},{data:canDispute},{data:canApprovalManage},{data:canComplianceView},{data:canPolicyManage},{data:canAuthorityManage},{data:financialAuthority},{data:externalPaymentRows},{data:paymentEvidence},{data:resultRows},{data:resultEvidence}]=await Promise.all([
    supabase.rpc('transaction_room_summary',{p_operation:id}),
    supabase.from('transaction_rooms').select('*').eq('operation_id',id).maybeSingle(),
    supabase.from('transaction_milestones').select('*').eq('operation_id',id).order('sort_order'),
    supabase.from('transaction_milestone_events').select('*').eq('operation_id',id).order('created_at',{ascending:false}),
    supabase.from('transaction_room_notes').select('*').eq('operation_id',id).order('created_at',{ascending:false}),
    supabase.from('transaction_room_documents').select('*').eq('operation_id',id).order('created_at',{ascending:false}),
    supabase.rpc('transaction_performance_status',{p_operation:id}),
    supabase.from('market_accepted_terms').select('*').eq('post_id',id).maybeSingle(),
    supabase.from('transaction_cases')
      .select('*,transaction_case_events(*)')
      .eq('operation_id',id)
      .order('created_at',{ascending:false}),
    supabase.rpc('company_internal_approval_members'),
    supabase.from('transaction_internal_approval_chains')
      .select('*,transaction_internal_approval_steps(*),transaction_internal_approval_events(*)')
      .eq('operation_id',id)
      .order('created_at',{ascending:false}),
    supabase.rpc('transaction_trust_snapshot',{p_operation:id}),
    supabase.rpc('my_company_compliance_summary'),
    supabase.rpc('current_company_has_permission',{p_permission:'transaction.operate'}),
    supabase.rpc('current_company_has_permission',{p_permission:'transaction.confirm'}),
    supabase.rpc('current_company_has_permission',{p_permission:'transaction.dispute'}),
    supabase.rpc('current_company_has_permission',{p_permission:'approval.manage'}),
    supabase.rpc('current_company_has_permission',{p_permission:'compliance.view'}),
    supabase.rpc('current_company_has_permission',{p_permission:'approval.policy_manage'}),
    supabase.rpc('current_company_has_permission',{p_permission:'finance.authority_manage'}),
    supabase.rpc('current_user_financial_authority_for_operation',{p_operation:id}),
    supabase.rpc('external_payment_snapshot',{p_operation:id}),
    supabase.from('transaction_external_payment_evidence').select('*').eq('operation_id',id).order('created_at',{ascending:false}),
    supabase.rpc('transaction_result_snapshot',{p_operation:id}),
    supabase.from('transaction_result_evidence').select('*').eq('operation_id',id).order('created_at',{ascending:false})
  ])
  const s=(summary as any[])?.[0]
  if(!room||!s||!companyId)notFound()
  const isOwner=companyId===room.owner_company_id
  const isApprovalAdmin=!!canApprovalManage
  const sourceHref=moduleHref[s.module_code]?.(id)||'/firsatlar'
  const perf=(performance as any[])?.[0]
  const checklistComplete=(milestones||[]).filter((x:any)=>x.is_required).every((x:any)=>!!x.completed_at)&&!!(milestones||[]).find((x:any)=>x.milestone_code==='completion_ready'&&x.completed_at)
  const trust=(trustSnapshot as any[])?.[0]||null
  const authority=(financialAuthority as any[])?.[0]||null
  const authorityCandidateActions:string[]=authority?.matrix_enabled?[
    !authority.trade_accept?'trade_accept':'',
    !authority.milestone_confirm?'milestone_confirm':'',
    !authority.transaction_complete?'transaction_complete':''
  ].filter(Boolean):[]
  const authorityCandidates=Object.fromEntries(await Promise.all(authorityCandidateActions.map(async(action:string)=>{
    const {data,error}=await supabase.rpc('financial_authority_candidates_for_operation',{p_operation:id,p_action:action})
    if(error)throw error
    return [action,data||[]]
  })))
  const trustFindings=Array.isArray(trust?.findings)?trust.findings:[]
  const {data:policyApplications,error:policyErr}=await supabase.rpc('my_transaction_policy_applications',{p_operation:id})
  if(policyErr)throw policyErr
  const policyGates:string[]=[...new Set<string>((policyApplications||[]).map((p:any)=>String(p.gate_milestone_code||'')).filter(Boolean))]
  const policyGateSnapshots=Object.fromEntries(await Promise.all(policyGates.map(async(gate:string)=>{
    const {data,error}=await supabase.rpc('transaction_policy_gate_snapshot',{p_operation:id,p_company:companyId,p_milestone:gate})
    if(error)throw error
    return [gate,(data as any[])?.[0]||null]
  })))
  const docsWithUrls=await Promise.all((docs||[]).map(async(d:any)=>{
    const {data}=await supabase.storage.from('transaction-room-docs').createSignedUrl(d.storage_path,600)
    return {...d,url:data?.signedUrl||null}
  }))
  const externalPayment=(externalPaymentRows as any[])?.[0]||null
  const paymentEvidenceWithDocs=(paymentEvidence||[]).map((e:any)=>({
    ...e,document:docsWithUrls.find((d:any)=>d.id===e.document_id)||null
  }))
  const resultSnapshot=(resultRows as any[])?.[0]||null
  const resultEvidenceWithDocs=(resultEvidence||[]).map((e:any)=>({
    ...e,document:docsWithUrls.find((d:any)=>d.id===e.document_id)||null
  }))

  return <main className="wrap">
    <RoleNav role={profile.role}/>
    <div className="discover-back"><Link href="/islemler">← İşlem Merkezine dön</Link></div>
    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">WEONDU İŞLEM ODASI LITE</span>
        <h1>{s.subject||'İşlem Odası'}</h1>
        <p>{moduleLabel[s.module_code]||s.module_code} · <IdentityNameServer name={s.owner_company_name} entityType="company" entityId={s.owner_company_id} className="compact"/> ↔ <IdentityNameServer name={s.counterparty_company_name} entityType="company" entityId={s.counterparty_company_id} className="compact"/></p>
      </div>
      <div className="hero-action-cluster"><Link className="btn ghost inverse" href={sourceHref}>Kaynak İşlemi Aç</Link><span className="badge">{s.room_status}</span></div>
    </section>

    {room.status==='open'&&<section className="card connect-transaction-card" style={{marginTop:18}}>
      <div className="section-heading inline"><div><span>WEONDU CONNECT</span><h2>İşlem Bağlantılı Görüşme</h2></div><Link className="btn ghost" href="/connect">Connect Merkezi</Link></div>
      <p className="muted">Bu görüşme doğrudan bu İşlem Odasına bağlanır; bağımsız sohbet veya sosyal mesajlaşma alanı oluşturmaz.</p>
      <details className="connect-inline"><summary>Yeni görüşme zamanı öner</summary><ConnectRequestForm operationId={id}/></details>
    </section>}

    <section className="business-kpis">
      <div className="business-kpi"><span>İşlem Durumu</span><strong style={{fontSize:18}}>{s.operation_status}</strong><small>Ortak işlem çekirdeği</small></div>
      <div className="business-kpi"><span>Tutar</span><strong style={{fontSize:18}}>{s.amount_min!=null?new Intl.NumberFormat('tr-TR').format(Number(s.amount_min))+' '+(s.currency==='TRY'?'TL':s.currency):'—'}</strong><small>Kabul edilen ticari kayıt</small></div>
      <div className="business-kpi"><span>Termin</span><strong style={{fontSize:18}}>{s.lead_time_days!=null?s.lead_time_days+' gün':'—'}</strong><small>İlgili teklif verisi</small></div>
      <div className="business-kpi"><span>Açılış</span><strong style={{fontSize:18}}>{fmtDate(room.opened_at)}</strong><small>İşlem odası</small></div>
    </section>

    <section className="card four-eyes-transaction-note" style={{marginTop:18}}>
      <div className="section-heading inline">
        <div><span>GÖREV AYRILIĞI</span><h2>Dört Göz Kuralı Nasıl Çalışır?</h2></div>
        <Link className="btn ghost" href="/firma#ekip">Ekip & Yetki Matrisini Aç</Link>
      </div>
      <p className="muted">Şirketiniz dört göz kuralını etkinleştirdiyse kritik kararlar tek kişi üzerinde birleşmez. İşlemi başlatan veya kurum içi onay zincirini hazırlayan kişi; şirket ayarlarında seçilen kapsam dahilinde aynı işlemde teklif kabulünü, kurum içi onayı, milestone onayını ya da kapanışı tek başına tamamlayamaz. Gerekli ikinci karar, yetkili başka bir aktif şirket üyesinden gelmelidir.</p>
      <div className="notice"><b>Veritabanı seviyesinde uygulanır.</b> Arayüz yalnız kuralı açıklar; görev ayrılığı denetimi doğrudan işlem kayıtlarında zorunlu tutulur. Geçici vekâlet kullanılsa bile vekil, devreden kişinin mevcut fonksiyonel ve parasal sınırlarını aşamaz.</div>
    </section>

    {authority&&<section className={'card financial-authority-card '+(authority.matrix_enabled?'enabled':'disabled')}>
      <div className="section-heading inline">
        <div><span>PARASAL YETKİ</span><h2>Bu İşlemdeki Karar Sınırınız</h2></div>
        <span className="badge">{authority.matrix_enabled?'MATRİS AKTİF':'MATRİS PASİF'}</span>
      </div>
      <div className="financial-authority-kpis">
        <div><span>Finansal Maruziyet</span><b>{authority.amount!=null?new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(authority.amount))+' '+authority.currency:'Tutar yok'}</b></div>
        <div><span>Teklif Kabulü</span><b>{authority.trade_accept?'Yetkili':'Limit dışı'}</b></div>
        <div><span>Milestone Onayı</span><b>{authority.milestone_confirm?'Yetkili':'Limit dışı'}</b></div>
        <div><span>İşlem Kapanışı</span><b>{authority.transaction_complete?'Yetkili':'Limit dışı'}</b></div>
      </div>
      {authority.matrix_enabled&&(!authority.trade_accept||!authority.milestone_confirm||!authority.transaction_complete)&&<div className="notice"><b>Parasal yetki sınırı:</b> Limit dışındaki kararlar daha yüksek yetkili bir şirket kullanıcısı tarafından verilmelidir.</div>}
      {!!authorityCandidateActions.length&&<div className="authority-escalation-list">{authorityCandidateActions.map((action:string)=>{
        const labels:Record<string,string>={trade_accept:'Teklif kabulü',milestone_confirm:'Milestone onayı',transaction_complete:'İşlem kapanışı'}
        const candidates=authorityCandidates[action]||[]
        return <div key={action}><b>{labels[action]}</b><span>{candidates.length?candidates.slice(0,4).map((x:any)=><IdentityNameServer key={x.user_id} name={x.full_name||x.user_id} entityType="user" entityId={x.user_id} className="compact"/>):'Bu tutar için tanımlı yetkili bulunamadı'}</span></div>
      })}</div>}
      {!!canAuthorityManage&&<div style={{marginTop:10}}><Link className="btn ghost" href="/firma#yetki-limitleri">Yetki Limitlerini Aç</Link></div>}
    </section>}

    {trust&&<section className={'card trust-gate-card '+trust.gate_status}>
      <div className="section-heading inline">
        <div><span>İŞLEM ÖNCESİ GÜVEN KAPISI</span><h2>Risk / Uyum / Doğrulama</h2></div>
        <span className="badge">{trust.gate_status==='blocked'?'BLOKE':trust.gate_status==='review'?'İNCELEME UYARISI':'AÇIK'}</span>
      </div>
      <div className="trust-gate-kpis">
        <div><span>Risk Seviyesi</span><b>{trust.risk_level==='high'?'Yüksek':trust.risk_level==='medium'?'Orta':'Düşük'}</b></div>
        <div><span>Risk Puanı</span><b>{trust.risk_score}/100</b></div>
        <div><span>Yüksek Tutar</span><b>{trust.high_value?'Evet':'Hayır'}</b></div>
        <div><span>Kapı Durumu</span><b>{trust.gate_status==='blocked'?'İşlem durduruldu':trust.gate_status==='review'?'İşlem açık · inceleme önerilir':'İşlem açık'}</b></div>
      </div>
      {trust.gate_status==='blocked'&&<div className="alert danger"><b>İşlem ilerleyemez.</b> Bloke nedeni çözülmeden yeni milestone onayı verilemez ve işlem kapatılamaz.</div>}
      {trust.gate_status==='review'&&<div className="notice"><b>İnceleme uyarısı:</b> Bu kayıtlar işlemi otomatik durdurmaz; fakat şirketinizin incelemesi önerilir.</div>}
      {!trustFindings.length&&<div className="okbox">Aktif bloke veya inceleme bulgusu yok.</div>}
      {!!trustFindings.length&&<div className="trust-findings">{trustFindings.map((x:any,i:number)=><div className={'trust-finding '+(x.severity||'review')} key={i}>
        <span>{x.side==='owner'?<IdentityNameServer name={s.owner_company_name} entityType="company" entityId={s.owner_company_id} className="compact"/>:x.side==='counterparty'?<IdentityNameServer name={s.counterparty_company_name} entityType="company" entityId={s.counterparty_company_id} className="compact"/>:'İşlem'}</span>
        <b>{x.label}</b>
        <em>{x.severity==='block'?'Bloke':x.severity==='review'?'İnceleme':'Bilgi'}</em>
      </div>)}</div>}
      {!!canComplianceView&&<details className="trust-my-compliance">
        <summary>Şirketimin uyum kayıtlarını göster</summary>
        {!myCompliance?.length&&<p className="muted">Şirketiniz için henüz uyum kontrol kaydı yok.</p>}
        <div className="operation-list">{(myCompliance||[]).map((x:any,i:number)=><div className="operation-row" key={x.check_type+'-'+i}>
          <span className="operation-module">{x.status}</span>
          <b>{String(x.check_type).replaceAll('_',' ')}</b>
          <small>{x.source_provider}{x.expires_at?' · Geçerlilik: '+fmtDate(x.expires_at):''}</small>
          <em>{fmtDate(x.checked_at)}</em>
        </div>)}</div>
      </details>}
    </section>}

    {s.module_code==='market'&&acceptedTerms&&<section className="card accepted-terms-card">
      <div className="section-heading inline"><div><span>KABUL EDİLEN TİCARİ KOŞULLAR</span><h2>İşleme Taşınan Kayıt</h2></div><span className="badge">{acceptedTerms.source_phase==='bafo'?'BAFO':acceptedTerms.source_phase==='initial'?'İlk Teklif':'İlgi Bildirimi'}</span></div>
      <div className="accepted-terms-grid">
        <div><span>Tutar</span><b>{acceptedTerms.amount!=null?new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(acceptedTerms.amount))+' '+(acceptedTerms.currency==='TRY'?'TL':acceptedTerms.currency):'Görüşme ile'}</b></div>
        <div><span>Termin</span><b>{acceptedTerms.lead_time_days!=null?acceptedTerms.lead_time_days+' gün':'Belirtilmedi'}</b></div>
        <div><span>Kabul Tarihi</span><b>{fmtDate(acceptedTerms.accepted_at)}</b></div>
        <div><span>Koşul Kaynağı</span><b>{acceptedTerms.source_phase==='bafo'?'Son ve En İyi Teklif':acceptedTerms.source_phase==='initial'?'İlk Teklif':'İlgi Bildirimi'}</b></div>
      </div>
      {acceptedTerms.note&&<div className="accepted-terms-note"><b>Kabul edilen not</b><p>{acceptedTerms.note}</p></div>}
      <p className="muted">Bu kayıt teklif kabul anındaki koşulların kilitli özetidir. İşlem Odası'ndaki belgeler ve karşılıklı onaylar bu ticari kayıt üzerinden ilerler.</p>
    </section>}

    {!!policyApplications?.length&&<section className="card transaction-policy-center" style={{marginTop:18}}>
      <div className="section-heading inline">
        <div><span>KURUMSAL İŞLEM POLİTİKALARI</span><h2>Bu İşleme Uygulanan Kurallar</h2></div>
        <div className="hero-action-cluster">
          <span className="badge">{policyApplications.length} politika</span>
          {!!canPolicyManage&&<ActionForm action={syncTransactionPolicies}><input type="hidden" name="operation_id" value={id}/><button className="btn ghost">Politikaları Yeniden Tara</button></ActionForm>}
        </div>
      </div>
      <p className="muted">Aşağıdaki revizyonlar bu işlem için dondurulmuştur. Şirket politikasının sonradan değiştirilmesi veya pasif yapılması mevcut işlem yükümlülüğünü kaldırmaz.</p>
      <div className="policy-application-list">{policyApplications.map((p:any)=>{
        const gate=(milestones||[]).find((m:any)=>m.milestone_code===p.gate_milestone_code)
        const snap=policyGateSnapshots[p.gate_milestone_code]
        const blockers=Array.isArray(snap?.blockers)?snap.blockers:[]
        return <article className={'policy-application-card '+(snap?.ready?'ready':'blocked')} key={p.application_id}>
          <div className="section-heading inline">
            <div><span>REVİZYON {p.policy_revision} · ÖNCELİK {p.policy_priority}</span><h3>{p.policy_name}</h3></div>
            <span className="badge">{snap?.ready?'HAZIR':'KONTROL BEKLİYOR'}</span>
          </div>
          <div className="policy-facts">
            <span><b>Kapı:</b> {gate?.title||p.gate_milestone_code}</span>
            {p.require_manager&&<span>Yönetici onayı</span>}
            {p.require_budget&&<span>Bütçe onayı</span>}
            {p.require_legal&&<span>Hukuk/Uyum onayı</span>}
            {p.require_final&&<span>Nihai onay</span>}
            {p.require_trust_clear&&<span>Güven kapısı tamamen açık</span>}
            {p.require_shared_document&&<span>Ortak belge zorunlu</span>}
            {(p.required_compliance_checks||[]).map((x:string)=><span key={x}>{x.replaceAll('_',' ')}</span>)}
          </div>
          {p.document_instruction&&<p><b>Belge talimatı:</b> {p.document_instruction}</p>}
          {!!blockers.length&&<div className="policy-blockers">{blockers.map((b:any,i:number)=><div key={i}><b>{b.label}</b>{b.status&&<span>{b.status}</span>}</div>)}</div>}
          {!blockers.length&&<div className="okbox">Bu politika için mevcut kapı şartları tamamlandı.</div>}
        </article>
      })}</div>
    </section>}

    <section className="card internal-approval-center" style={{marginTop:18}}>
      <div className="section-heading inline">
        <div><span>KURUMSAL İÇ KONTROL</span><h2>İç Onay Zinciri</h2></div>
        <Link className="btn ghost" href="/islemler/onay-bekleyenler">Onay Bekleyenler</Link>
      </div>
      <p className="muted">Şirketinizin kritik kararlarını dış taraf onayından önce kendi içinde sıralı olarak yönetin. Bu alan yalnız şirket üyelerinize görünür; karşı taraf kurum içi kararları ve yorumları göremez.</p>

      {!(approvalChains||[]).length&&<div className="empty-premium"><b>Bu işlem için henüz kurum içi onay zinciri yok.</b><span>Gerekliyse bir milestone'a bağlayarak oluşturabilirsiniz.</span></div>}

      {(approvalChains||[]).map((chain:any)=>{
        const steps=[...(chain.transaction_internal_approval_steps||[])].sort((a:any,b:any)=>a.sort_order-b.sort_order)
        const events=[...(chain.transaction_internal_approval_events||[])].sort((a:any,b:any)=>new Date(b.created_at).getTime()-new Date(a.created_at).getTime())
        const gate=(milestones||[]).find((m:any)=>m.milestone_code===chain.gate_milestone_code)
        const minePending=steps.find((x:any)=>x.status==='pending')
        return <article className={'internal-approval-chain '+chain.status} key={chain.id}>
          <div className="section-heading inline">
            <div><span>{chain.status==='approved'?'ONAYLANDI':chain.status==='rejected'?'REDDEDİLDİ':'ONAYDA'} · Revizyon {chain.revision}</span><h3>{chain.title}</h3></div>
            <span className="badge">{gate?.title||chain.gate_milestone_code}</span>
          </div>
          {chain.note&&<p>{chain.note}</p>}
          <div className="internal-approval-steps">{steps.map((st:any,i:number)=>{
            const member=(approvalMembers||[]).find((m:any)=>m.user_id===st.approver_user_id)
            const isCurrent=minePending?.id===st.id
            return <div className={'internal-approval-step '+st.status+(isCurrent?' current':'')} key={st.id}>
              <span>{String(i+1).padStart(2,'0')}</span>
              <div><b>{st.title}</b><small><IdentityNameServer name={member?.full_name||'Şirket üyesi'} entityType="user" entityId={member?.user_id} className="compact"/>{member?.job_title?' · '+member.job_title:''}</small>{st.decision_comment&&<em>{st.decision_comment}</em>}</div>
              <strong>{st.status==='approved'?'✓ Onaylandı':st.status==='rejected'?'✕ Reddedildi':isCurrent?'Sırada':'Bekliyor'}</strong>
            </div>
          })}</div>

          {chain.status==='pending'&&minePending?.approver_user_id===user.id&&<ActionForm className="form internal-approval-decision" action={decideInternalApprovalStep}>
            <input type="hidden" name="operation_id" value={id}/><input type="hidden" name="chain_id" value={chain.id}/>
            <label>Karar notu<textarea name="comment" maxLength={3000} placeholder="Onay için isteğe bağlı; ret halinde gerekçe zorunludur."/></label>
            <div className="approval-decision-buttons">
              <button className="btn navy" name="decision" value="approve">Onayla</button>
              <button className="btn danger" name="decision" value="reject">Reddet</button>
            </div>
          </ActionForm>}

          {chain.status==='rejected'&&isApprovalAdmin&&<ActionForm className="form internal-approval-restart" action={restartInternalApprovalChain}>
            <input type="hidden" name="operation_id" value={id}/><input type="hidden" name="chain_id" value={chain.id}/>
            <label>Yeniden değerlendirme notu<textarea name="note" maxLength={3000} placeholder="Revize edilen hususu veya yeniden değerlendirme gerekçesini yazın."/></label>
            <button className="btn secondary">Onay Zincirini Yeniden Başlat</button>
          </ActionForm>}

          {!!events.length&&<details className="internal-approval-history"><summary>İç onay işlem geçmişi</summary>
            <div className="operation-list">{events.slice(0,30).map((e:any)=><div className="operation-row" key={e.id}><span className="operation-module">{e.event_type}</span><b>{e.body||'İşlem'}</b><small>Revizyon {chain.revision}</small><em>{fmtDate(e.created_at)}</em></div>)}</div>
          </details>}
        </article>
      })}

      {room.status==='open'&&isApprovalAdmin&&<details className="internal-approval-create">
        <summary>Yeni kurum içi onay zinciri oluştur</summary>
        <ActionForm className="form" action={createInternalApprovalChain}>
          <input type="hidden" name="operation_id" value={id}/>
          <label>Bağlanacak dış işlem aşaması<select name="gate_milestone_code" required defaultValue="">
            <option value="" disabled>Aşama seçin</option>
            {(milestones||[]).filter((m:any)=>m.milestone_code!=='offer_accepted'&&!m.completed_at).map((m:any)=><option key={m.milestone_code} value={m.milestone_code}>{m.title}</option>)}
          </select></label>
          <label>Onay zinciri adı<input name="title" required maxLength={180} placeholder="Örn. 250.000 USD Satın Alma İç Onayı"/></label>
          <label>Açıklama<textarea name="note" maxLength={3000} placeholder="Bütçe, hukuk, yetki veya şirket içi karar notu"/></label>
          <div className="internal-approval-builder">
            <div className="approval-builder-row"><label><input type="checkbox" name="require_manager"/> Yönetici onayı</label><select name="manager_user_id" defaultValue=""><option value="">Yetkili seçin</option>{(approvalMembers||[]).filter((m:any)=>m.permissions?.includes('approval.manager')).map((m:any)=><option key={'m'+m.user_id} value={m.user_id}>{m.full_name||m.user_id}{m.job_title?' · '+m.job_title:''}</option>)}</select></div>
            <div className="approval-builder-row"><label><input type="checkbox" name="require_budget"/> Bütçe sahibi</label><select name="budget_owner_user_id" defaultValue=""><option value="">Yetkili seçin</option>{(approvalMembers||[]).filter((m:any)=>m.permissions?.includes('approval.budget')).map((m:any)=><option key={'b'+m.user_id} value={m.user_id}>{m.full_name||m.user_id}{m.job_title?' · '+m.job_title:''}</option>)}</select></div>
            <div className="approval-builder-row"><label><input type="checkbox" name="require_legal"/> Hukuk / uyum</label><select name="legal_user_id" defaultValue=""><option value="">Yetkili seçin</option>{(approvalMembers||[]).filter((m:any)=>m.permissions?.includes('approval.legal')).map((m:any)=><option key={'l'+m.user_id} value={m.user_id}>{m.full_name||m.user_id}{m.job_title?' · '+m.job_title:''}</option>)}</select></div>
            <div className="approval-builder-row"><label><input type="checkbox" name="require_final"/> Nihai şirket onayı</label><select name="final_user_id" defaultValue=""><option value="">Yetkili seçin</option>{(approvalMembers||[]).filter((m:any)=>m.permissions?.includes('approval.final')).map((m:any)=><option key={'f'+m.user_id} value={m.user_id}>{m.full_name||m.user_id}{m.job_title?' · '+m.job_title:''}</option>)}</select></div>
          </div>
          <button className="btn gold">İç Onay Zincirini Oluştur</button>
        </ActionForm>
      </details>}
    </section>

    <section className="card transaction-milestone-engine" style={{marginTop:18}}>
      <div className="section-heading inline">
        <div><span>İŞLEM YÜRÜTME MOTORU</span><h2>Milestone / Teslim / Onay Akışı</h2></div>
        <span className="badge">{(milestones||[]).filter((m:any)=>m.completed_at).length}/{(milestones||[]).length} tamamlandı</span>
      </div>
      <p className="muted">Aşamalar sırayla ilerler. Sorumlu taraf ilk onayı verir; karşı taraf kabul eder. Belge zorunlu aşamalar ortak kanıt olmadan onaylanamaz. Önceki bir aşama geri alınırsa sonraki onaylar otomatik sıfırlanır.</p>

      <div className="milestone-timeline">{(milestones||[]).map((m:any,index:number)=>{
        const mine=isOwner?m.owner_confirmed_at:m.counterparty_confirmed_at
        const other=isOwner?m.counterparty_confirmed_at:m.owner_confirmed_at
        const previous=(milestones||[]).slice(0,index).filter((x:any)=>x.is_required)
        const previousComplete=previous.every((x:any)=>!!x.completed_at)
        const responsibleName=m.responsible_company_id===room.owner_company_id?s.owner_company_name:m.responsible_company_id===room.counterparty_company_id?s.counterparty_company_name:null
        const responsibleId=m.responsible_company_id||null
        const linkedDocs=docsWithUrls.filter((d:any)=>d.milestone_code===m.milestone_code)
        const status=m.completed_at?'completed':mine&&other?'completed':mine?'waiting_other':previousComplete?'ready':'locked'
        return <article className={'milestone-card '+status} key={m.milestone_code}>
          <div className="milestone-index">{String(index+1).padStart(2,'0')}</div>
          <div className="milestone-main">
            <div className="section-heading inline">
              <div><span>{m.is_required?'ZORUNLU':'OPSİYONEL'}{responsibleName&&<> · İlk sorumlu: <IdentityNameServer name={responsibleName} entityType="company" entityId={responsibleId} className="compact"/></>}</span><h3>{m.title}</h3></div>
              <span className="badge">{m.completed_at?'Tamamlandı':!previousComplete?'Önceki aşama bekleniyor':mine?'Karşı taraf bekleniyor':'Onaya hazır'}</span>
            </div>
            {m.acceptance_criteria&&<p>{m.acceptance_criteria}</p>}
            <div className="milestone-meta">
              <span><b>Termin:</b> {m.due_at?fmtDate(m.due_at):'Belirlenmedi'}</span>
              <span><b>Belge:</b> {m.document_required?'Zorunlu':'İsteğe bağlı'}</span>
              <span><b>Ortak belge:</b> {linkedDocs.length}</span>
              <span><b><IdentityNameServer name={s.owner_company_name} entityType="company" entityId={s.owner_company_id} className="compact"/>:</b> {m.owner_confirmed_at?'✓ '+fmtDate(m.owner_confirmed_at):'Bekliyor'}</span>
              <span><b><IdentityNameServer name={s.counterparty_company_name} entityType="company" entityId={s.counterparty_company_id} className="compact"/>:</b> {m.counterparty_confirmed_at?'✓ '+fmtDate(m.counterparty_confirmed_at):'Bekliyor'}</span>
            </div>

            {!!canConfirm&&m.milestone_code!=='offer_accepted'&&!m.completed_at&&!mine&&<div className="milestone-actions">
              <ActionForm action={confirmTransactionMilestone}>
                <input type="hidden" name="operation_id" value={id}/><input type="hidden" name="milestone_code" value={m.milestone_code}/>
                <button className="btn navy" disabled={!previousComplete||((!mine&&!other)&&!!m.responsible_company_id&&m.responsible_company_id!==companyId)}>Aşamayı Onayla</button>
              </ActionForm>
            </div>}
            {!!canConfirm&&m.milestone_code!=='offer_accepted'&&mine&&room.status==='open'&&<ActionForm action={revokeTransactionMilestone}>
              <input type="hidden" name="operation_id" value={id}/><input type="hidden" name="milestone_code" value={m.milestone_code}/>
              <button className="btn ghost">Onayımı Geri Al</button>
            </ActionForm>}

            {!!canOperate&&m.milestone_code!=='offer_accepted'&&!m.owner_confirmed_at&&!m.counterparty_confirmed_at&&room.status==='open'&&<details className="milestone-config">
              <summary>Aşama koşullarını düzenle</summary>
              <ActionForm className="form" action={configureTransactionMilestone}>
                <input type="hidden" name="operation_id" value={id}/><input type="hidden" name="milestone_code" value={m.milestone_code}/>
                <div className="grid2">
                  <label>Termin<input name="due_at" type="datetime-local" defaultValue={m.due_at?new Date(m.due_at).toISOString().slice(0,16):''}/></label>
                  <label style={{display:'flex',gap:8,alignItems:'center'}}><input style={{width:'auto'}} name="document_required" type="checkbox" defaultChecked={m.document_required}/> Ortak belge zorunlu</label>
                  {m.optional_allowed&&<label style={{display:'flex',gap:8,alignItems:'center'}}><input style={{width:'auto'}} name="is_required" type="checkbox" defaultChecked={m.is_required}/> Bu işlem için zorunlu</label>}
                  {!m.optional_allowed&&<input type="hidden" name="is_required" value="on"/>}
                </div>
                <label>Kabul kriteri<textarea name="acceptance_criteria" maxLength={3000} defaultValue={m.acceptance_criteria||''}/></label>
                <button className="btn tertiary">Koşulları Kaydet</button>
              </ActionForm>
            </details>}

            {!!canOperate&&room.status==='open'&&m.milestone_code!=='offer_accepted'&&<details className="milestone-evidence">
              <summary>Aşamaya belge ekle</summary>
              <ActionForm className="form" action={uploadMilestoneDocument}>
                <input type="hidden" name="operation_id" value={id}/><input type="hidden" name="milestone_code" value={m.milestone_code}/>
                <label>Belge adı<input name="title" required placeholder="Test raporu, teslim tutanağı, sevk belgesi..."/></label>
                <input type="hidden" name="layer" value="shared"/>
                <DirectFileField bucket="transaction-room-docs" prefix={id} folderField="layer" suffix={String(companyId)} maxBytes={20*1024*1024} allowedMime={['application/pdf','image/jpeg','image/png','image/webp','video/mp4']} label="Ortak Kanıt"/>
                <button className="btn secondary">Aşamaya Bağla</button>
              </ActionForm>
            </details>}

            {!!linkedDocs.length&&<div className="milestone-docs">{linkedDocs.map((d:any)=><span key={d.id}>{d.url?<a href={d.url} target="_blank" rel="noopener noreferrer">{d.title}</a>:d.title}</span>)}</div>}
          </div>
        </article>
      })}</div>

      {!!milestoneEvents?.length&&<details className="milestone-history">
        <summary>Milestone işlem geçmişi</summary>
        <div className="operation-list">{milestoneEvents.slice(0,40).map((e:any)=><div className="operation-row" key={e.id}><span className="operation-module">{e.event_type}</span><b>{(milestones||[]).find((m:any)=>m.milestone_code===e.milestone_code)?.title||e.milestone_code}</b><small>{e.body||'—'}</small><em>{fmtDate(e.created_at)}</em></div>)}</div>
      </details>}
    </section>

    {externalPayment&&<section className={'card external-payment-card '+externalPayment.status} style={{marginTop:18}}>
      <div className="section-heading inline">
        <div><span>HARİCÎ ÖDEME DURUMU</span><h2>Ödeme Beyanı ve Karşı Taraf Teyidi</h2></div>
        <span className="badge">{externalPayment.status==='pending'?'BEKLENİYOR':externalPayment.status==='declared_paid'?'ÖDENDİ BEYANI':externalPayment.status==='confirmed'?'ALINDI TEYİTLİ':'UYUŞMAZLIK'}</span>
      </div>
      <div className="external-payment-kpis">
        <div><span>Ödeyen Taraf</span><b><IdentityNameServer name={externalPayment.payer_company_name} entityType="company" entityId={externalPayment.payer_company_id} className="compact"/></b></div>
        <div><span>Alıcı Taraf</span><b><IdentityNameServer name={externalPayment.payee_company_name} entityType="company" entityId={externalPayment.payee_company_id} className="compact"/></b></div>
        <div><span>Beklenen Tutar</span><b>{externalPayment.expected_amount!=null?new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(externalPayment.expected_amount))+' '+(externalPayment.currency==='TRY'?'TL':externalPayment.currency):'İşlemde sabit değil'}</b></div>
        <div><span>Kanıt</span><b>{externalPayment.evidence_count||0} dosya</b></div>
      </div>
      <div className="notice"><b>WEONDU ödeme hizmeti değildir.</b> Para WEONDU tarafından tahsil edilmez, tutulmaz veya aktarılmaz; bu bölüm yalnız tarafların haricî ödeme beyanını, karşı taraf teyidini ve yüklenen kanıtları kayıt altına alır.</div>

      {externalPayment.status==='declared_paid'&&<div className="external-payment-facts">
        <p><b>Ödeme tarihi:</b> {externalPayment.paid_on||'—'}</p>
        <p><b>Referans:</b> {externalPayment.payment_reference||'Belirtilmedi'}</p>
        {externalPayment.declaration_note&&<p><b>Beyan notu:</b> {externalPayment.declaration_note}</p>}
      </div>}
      {externalPayment.status==='confirmed'&&<div className="okbox"><b>Karşı taraf alındı teyidi verdi.</b>{externalPayment.confirmation_note?' '+externalPayment.confirmation_note:''}</div>}
      {externalPayment.status==='disputed'&&<div className="alert danger"><b>Ödeme durumu uyuşmazlıkta.</b> {externalPayment.dispute_note||''}</div>}

      {room.status==='open'&&externalPayment.can_declare_paid&&<ActionForm className="form external-payment-action" action={declareExternalPaymentPaid}>
        <input type="hidden" name="operation_id" value={id}/>
        <div className="grid2">
          <label>Ödeme tarihi<input type="date" name="paid_on" required/></label>
          <label>Banka / işlem referansı<input name="payment_reference" maxLength={180} placeholder="İsteğe bağlı"/></label>
        </div>
        <label>Beyan notu<textarea name="declaration_note" maxLength={2000} placeholder="Ödemenin hangi kanalla ve hangi koşulda yapıldığına dair kısa açıklama"/></label>
        <button className="btn gold">Ödendi Beyanı Ver</button>
      </ActionForm>}

      {room.status==='open'&&externalPayment.can_confirm_received&&<ActionForm className="form external-payment-action" action={confirmExternalPaymentReceived}>
        <input type="hidden" name="operation_id" value={id}/>
        <label>Teyit notu<textarea name="confirmation_note" maxLength={2000} placeholder="İsteğe bağlı"/></label>
        <button className="btn gold">Ödeme Alındı Olarak Teyit Et</button>
      </ActionForm>}

      {room.status==='open'&&externalPayment.can_dispute&&externalPayment.status!=='confirmed'&&<details className="external-payment-dispute"><summary>Ödeme durumuna itiraz et</summary>
        <ActionForm className="form" action={disputeExternalPayment}>
          <input type="hidden" name="operation_id" value={id}/>
          <label>Uyuşmazlık açıklaması<textarea name="dispute_note" minLength={10} maxLength={2000} required placeholder="Beyan ile banka/ödeme kayıtları arasındaki uyuşmazlığı açıklayın."/></label>
          <button className="btn danger">Ödeme Durumunu Uyuşmazlık Olarak İşaretle</button>
        </ActionForm>
      </details>}

      {externalPayment.can_add_evidence&&<details className="external-payment-evidence-upload"><summary>Ödeme kanıtı ekle</summary>
        <ActionForm className="form" action={uploadExternalPaymentEvidence}>
          <input type="hidden" name="operation_id" value={id}/>
          <div className="grid2">
            <label>Kanıt türü<select name="evidence_type" defaultValue="payment_receipt"><option value="payment_receipt">Ödeme dekontu</option><option value="bank_confirmation">Banka teyidi</option><option value="invoice">Fatura</option><option value="other">Diğer belge</option></select></label>
            <label>Belge başlığı<input name="title" maxLength={180} required placeholder="Örn. 03.10.2026 ödeme dekontu"/></label>
          </div>
          <DirectFileField bucket="transaction-room-docs" prefix={id} folderField="layer" suffix={companyId} maxBytes={10*1024*1024} allowedMime={['application/pdf','image/jpeg','image/png','image/webp']} label="Ödeme kanıtı"/>
          <input type="hidden" name="layer" value="shared"/>
          <button className="btn navy">Kanıtı Kaydet</button>
        </ActionForm>
      </details>}

      {!!paymentEvidenceWithDocs.length&&<div className="external-payment-evidence-list">
        <b>Paylaşılan ödeme kanıtları</b>
        {paymentEvidenceWithDocs.map((e:any)=><div className="operation-row" key={e.id}>
          <span className="operation-module">{e.evidence_type==='payment_receipt'?'DEKONT':e.evidence_type==='bank_confirmation'?'BANKA':e.evidence_type==='invoice'?'FATURA':'KANIT'}</span>
          <b>{e.document?.title||'Ödeme kanıtı'}</b>
          <small>{fmtDate(e.created_at)}</small>
          <em>{e.document?.url?<a href={e.document.url} target="_blank" rel="noreferrer">Aç →</a>:'Dosya'}</em>
        </div>)}
      </div>}
    </section>}

    {['market','rental','transfer'].includes(s.module_code)&&room.status==='open'&&<section className="card transaction-close-card">
      <div>
        <div className="eyebrow">İŞLEM KAPANIŞI</div>
        <h3>{checklistComplete?'Karşılıklı kontrol listesi tamamlandı.':'İşlem henüz kapanışa hazır değil.'}</h3>
        <p className="muted">{checklistComplete?'İşlem sahibi kapanışı tamamlayabilir. Kapanıştan sonra Performans Kartı Lite açılır.':'Zorunlu milestone aşamalarının sırayla, gerekli kanıtlarla ve iki taraflı onayla tamamlanması gerekir.'}</p>
      </div>
      {s.module_code==='market'&&isOwner&&!!canConfirm&&s.operation_status==='matched'&&checklistComplete&&<ActionForm action={completeMarketPost} retryOnReconnect><input type="hidden" name="post_id" value={id}/><button className="btn gold">İşlemi Tamamla</button></ActionForm>}
      {s.module_code==='rental'&&isOwner&&!!canConfirm&&s.operation_status==='returned'&&checklistComplete&&<ActionForm action={completeRentalRequest}><input type="hidden" name="request_id" value={id}/><button className="btn gold">İşlemi Kapat</button></ActionForm>}
      {s.module_code==='transfer'&&isOwner&&!!canConfirm&&s.operation_status==='offer_accepted'&&checklistComplete&&<ActionForm action={completeTransferListing}><input type="hidden" name="listing_id" value={id}/><button className="btn gold">İşlemi Kapat</button></ActionForm>}
      {!isOwner&&checklistComplete&&<span className="badge">İşlem sahibinin kapanışı bekleniyor</span>}
    </section>}

    {resultSnapshot&&<section className={'card transaction-result-card '+resultSnapshot.evidence_level} style={{marginTop:18}}>
      <div className="section-heading inline">
        <div><span>KANIT DÜZEYLİ SONUÇ</span><h2>İşlem Sonucu Güven Seviyesi</h2></div>
        <span className="badge">{resultSnapshot.evidence_level_label}</span>
      </div>
      <div className="result-level-track">
        <span className={['declared','mutual','documented'].includes(resultSnapshot.evidence_level)?'done':''}>1 · Beyan</span>
        <span className={['mutual','documented'].includes(resultSnapshot.evidence_level)?'done':''}>2 · Karşılıklı Teyit</span>
        <span className={resultSnapshot.evidence_level==='documented'?'done':''}>3 · Belge Destekli</span>
      </div>
      {resultSnapshot.evidence_level==='disputed'&&<div className="alert danger"><b>Sonuç beyanları uyuşmuyor.</b> Tarafların sonuç kodları farklı; bu kayıt karşılıklı teyit sayılmaz.</div>}
      <div className="result-declarations-grid">
        <div><span>Sizin Beyanınız</span><b>{resultSnapshot.my_result_code||'Henüz yok'}</b><small>{resultSnapshot.my_result_date||''}</small><p>{resultSnapshot.my_summary||''}</p></div>
        <div><span>Karşı Taraf Beyanı</span><b>{resultSnapshot.counterparty_result_code||'Henüz yok'}</b><small>{resultSnapshot.counterparty_result_date||''}</small><p>{resultSnapshot.counterparty_summary||''}</p></div>
      </div>

      {resultSnapshot.can_declare&&<ActionForm className="form result-declaration-form" action={declareTransactionResult}>
        <input type="hidden" name="operation_id" value={id}/>
        <div className="grid2">
          <label>Sonuç<select name="result_code" defaultValue={resultSnapshot.my_result_code||'completed'}>
            <option value="completed">Tamamlandı</option>
            <option value="partial">Kısmen tamamlandı</option>
            <option value="not_completed">Tamamlanmadı</option>
            <option value="cancelled_by_agreement">Karşılıklı mutabakatla sona erdi</option>
          </select></label>
          <label>Sonuç tarihi<input type="date" name="result_date" required defaultValue={resultSnapshot.my_result_date||''}/></label>
        </div>
        <label>Sonuç özeti<textarea name="summary" maxLength={3000} defaultValue={resultSnapshot.my_summary||''} placeholder="Teslim, hizmet çıktısı veya işlem sonucunu kısa ve somut şekilde özetleyin."/></label>
        <button className="btn navy">Sonuç Beyanını Kaydet</button>
      </ActionForm>}

      {resultSnapshot.can_add_evidence&&<details className="result-evidence-upload"><summary>Sonuç kanıtı ekle</summary>
        <ActionForm className="form" action={uploadTransactionResultEvidence}>
          <input type="hidden" name="operation_id" value={id}/>
          <div className="grid2">
            <label>Kanıt türü<select name="evidence_type" defaultValue="completion_document">
              <option value="delivery_receipt">Teslim belgesi</option>
              <option value="acceptance_certificate">Kabul tutanağı</option>
              <option value="inspection_report">İnceleme / kontrol raporu</option>
              <option value="completion_document">Tamamlama belgesi</option>
              <option value="photo_video">Fotoğraf / video</option>
              <option value="other">Diğer kanıt</option>
            </select></label>
            <label>Belge başlığı<input name="title" required maxLength={180}/></label>
          </div>
          <DirectFileField bucket="transaction-room-docs" prefix={id} folderField="layer" suffix={companyId} maxBytes={20*1024*1024} allowedMime={['application/pdf','image/jpeg','image/png','image/webp','video/mp4']} label="Sonuç kanıtı"/>
          <input type="hidden" name="layer" value="shared"/>
          <button className="btn navy">Kanıtı Kaydet</button>
        </ActionForm>
      </details>}

      {!!resultEvidenceWithDocs.length&&<div className="result-evidence-list">
        <b>Sonuç kanıtları · {resultEvidenceWithDocs.length}</b>
        {resultEvidenceWithDocs.map((e:any)=><div className="operation-row" key={e.id}>
          <span className="operation-module">{e.evidence_type}</span>
          <b>{e.document?.title||'Sonuç kanıtı'}</b>
          <small>{fmtDate(e.created_at)}</small>
          <em>{e.document?.url?<a href={e.document.url} target="_blank" rel="noreferrer">Aç →</a>:'Dosya'}</em>
        </div>)}
      </div>}
    </section>}

    <section className="card transaction-case-center" style={{marginTop:18}}>
      <div className="section-heading inline"><div><span>GÜVEN VE ÇÖZÜM</span><h2>Uyuşmazlık / Garanti Merkezi</h2></div><span className="badge">{(cases||[]).filter((c:any)=>!['resolved','closed'].includes(c.status)).length} açık dosya</span></div>
      <p className="muted">Kalite, teslimat, miktar, ödeme, teknik uygunluk veya garanti sorunu için kayıt açın. İşlem Odası'ndaki ortak belgeler kanıt havuzu olarak kullanılabilir; tüm yanıtlar değiştirilemez olay iziyle kaydedilir.</p>
      <div className="grid2">
        {!!canDispute&&<ActionForm className="form" action={openTransactionCase}>
          <input type="hidden" name="operation_id" value={id}/>
          <label>Sorun türü<select name="case_type" defaultValue="quality"><option value="quality">Kalite</option><option value="delivery">Teslimat</option><option value="quantity">Miktar</option><option value="payment">Ödeme</option><option value="technical">Teknik uygunluk</option><option value="warranty">Garanti</option><option value="other">Diğer</option></select></label>
          <label>Talep edilen çözüm<input name="requested_resolution" maxLength={1000} required placeholder="Yeniden ifa, değişim, fiyat indirimi, iade, teknik düzeltme..."/></label>
          <label>Açıklama<textarea name="description" minLength={10} maxLength={8000} required placeholder="Sorunu, tarihleri, teslim/kalite farkını ve ilgili İşlem Odası belgelerini somut biçimde açıklayın."/></label>
          <button className="btn danger">Uyuşmazlık / Garanti Dosyası Aç</button>
        </ActionForm>}
        <div>
          {!cases?.length&&<div className="empty-premium"><b>Açık dosya yok.</b><span>İşlem normal akışında devam ediyor.</span></div>}
          {(cases||[]).map((c:any)=><div className="case-card" key={c.id}>
            <div className="section-heading inline"><div><span>{c.case_type}</span><h3>{c.requested_resolution}</h3></div><span className="badge">{c.status}</span></div>
            <p>{c.description}</p>
            <small className="muted">Açılış: {fmtDate(c.created_at)}</small>
            {(c.transaction_case_events||[]).sort((a:any,b:any)=>new Date(a.created_at).getTime()-new Date(b.created_at).getTime()).map((e:any)=><div className="case-event" key={e.id}><b>{e.event_type}</b><span>{e.body}</span><small>{fmtDate(e.created_at)}</small></div>)}
            {!!canDispute&&!['resolved','closed'].includes(c.status)&&<ActionForm className="form case-response" action={respondTransactionCase}>
              <input type="hidden" name="operation_id" value={id}/><input type="hidden" name="case_id" value={c.id}/>
              <label>Yanıt<textarea name="body" maxLength={8000} required placeholder="Açıklama, çözüm önerisi veya karşı görüş"/></label>
              <button className="btn secondary">Dosyaya Yanıt Ekle</button>
            </ActionForm>}
            {c.admin_resolution&&<div className="okbox"><b>Çözüm:</b> {c.admin_resolution}</div>}
          </div>)}
        </div>
      </div>
    </section>

    <section className="grid2" style={{marginTop:18}}>
      <div className="card">
        <div className="section-heading"><span>KAYIT</span><h2>Notlar ve Kararlar</h2></div>
        {!!canOperate&&<ActionForm className="form" action={addRoomNote}>
          <input type="hidden" name="operation_id" value={id}/>
          <div className="grid2">
            <label>Görünürlük<select name="layer" defaultValue="shared"><option value="shared">Ortak — iki taraf görür</option><option value="internal">İç — yalnız şirketim</option></select></label>
            <label>Kayıt türü<select name="entry_type" defaultValue="note"><option value="note">Not</option><option value="decision">Karar</option><option value="milestone">Kilometre Taşı</option></select></label>
          </div>
          <label>Metin<textarea name="body" required placeholder="İşlem notu, karar veya önemli gelişme"/></label>
          <button className="btn gold">Kaydı Ekle</button>
        </ActionForm>}
        {!notes?.length&&<p className="muted">Henüz işlem odası notu yok.</p>}
        {(notes||[]).map((n:any)=><div className="operation-row" key={n.id}><span className="operation-module">{n.layer==='shared'?'ORTAK':'İÇ'}</span><b>{n.entry_type}</b><small>{n.body}</small><em>{fmtDate(n.created_at)}</em></div>)}
      </div>

      <div className="card">
        <div className="section-heading"><span>VERİ ODASI</span><h2>Belgeler</h2></div>
        {!!canOperate&&<ActionForm className="form" action={uploadRoomDocument}>
          <input type="hidden" name="operation_id" value={id}/>
          <label>Belge adı<input name="title" required placeholder="Teklif eki, teknik şartname, teslim belgesi..."/></label>
          <label>Görünürlük<select name="layer" defaultValue="shared"><option value="shared">Ortak — iki taraf görür</option><option value="internal">İç — yalnız şirketim</option></select></label>
          <DirectFileField bucket="transaction-room-docs" prefix={id} folderField="layer" suffix={String(companyId)} maxBytes={20*1024*1024} allowedMime={['application/pdf','image/jpeg','image/png','image/webp','video/mp4']} label="Dosya"/>
          <button className="btn navy">Belgeyi Kaydet</button>
        </ActionForm>}
        {!docsWithUrls.length&&<p className="muted">Henüz belge yüklenmedi.</p>}
        {docsWithUrls.map((d:any)=><div className="operation-row" key={d.id}><span className="operation-module">{d.layer==='shared'?'ORTAK':'İÇ'}</span><b>{d.title}</b><small>{d.mime_type} · {Math.ceil(Number(d.file_size)/1024)} KB</small><em>{d.url?<a href={d.url} target="_blank" rel="noopener noreferrer">Aç →</a>:fmtDate(d.created_at)}</em></div>)}
      </div>
    </section>

    {room.status==='completed'&&<section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>İŞLEM SONRASI</span><h2>Performans Kartı Lite</h2></div>
      <p className="muted">Değerlendirme yalnız tamamlanan işleme dayanır. Puanlar 1–5 arasındadır. Karşı tarafın kartı, siz kendi kartınızı gönderdikten sonra görünür olur; 14 gün sonra tek taraflı bekleme kilidi kalkar.</p>
      {!perf?.my_card_id?<ActionForm className="form" action={submitPerformanceCard}>
        <input type="hidden" name="operation_id" value={id}/>
        <div className="grid2">
          <label>Kalite / iş sonucu<select name="quality_score" defaultValue="5">{[5,4,3,2,1].map(n=><option key={n} value={n}>{n} / 5</option>)}</select></label>
          <label>Termin / teslim<select name="delivery_score" defaultValue="5">{[5,4,3,2,1].map(n=><option key={n} value={n}>{n} / 5</option>)}</select></label>
          <label>İletişim<select name="communication_score" defaultValue="5">{[5,4,3,2,1].map(n=><option key={n} value={n}>{n} / 5</option>)}</select></label>
          <label>Ticari uyum<select name="commercial_score" defaultValue="5">{[5,4,3,2,1].map(n=><option key={n} value={n}>{n} / 5</option>)}</select></label>
          <label>Tekrar çalışır mısınız?<select name="would_work_again" defaultValue="yes"><option value="yes">Evet</option><option value="no">Hayır</option></select></label>
        </div>
        <label>Yorum<textarea name="comment" maxLength={3000} placeholder="Somut işlem deneyimi: kalite, termin, iletişim veya ticari koşullar"/></label>
        <button className="btn gold">Performans Kartını Gönder</button>
      </ActionForm>:<div className="okbox">Performans kartınız gönderildi. Kalite {perf.my_quality}/5 · Termin {perf.my_delivery}/5 · İletişim {perf.my_communication}/5 · Ticari uyum {perf.my_commercial}/5 · Tekrar çalışma: {perf.my_would_work_again?'Evet':'Hayır'}</div>}
      {perf?.counterparty_card_id?<div className="card" style={{marginTop:16}}>
        <div className="eyebrow">Karşı Tarafın Değerlendirmesi</div>
        <p><b>Kalite:</b> {perf.counterparty_quality}/5 · <b>Termin:</b> {perf.counterparty_delivery}/5 · <b>İletişim:</b> {perf.counterparty_communication}/5 · <b>Ticari uyum:</b> {perf.counterparty_commercial}/5</p>
        <p><b>Tekrar çalışır:</b> {perf.counterparty_would_work_again?'Evet':'Hayır'}</p>
        {perf.counterparty_comment&&<p className="muted">{perf.counterparty_comment}</p>}
      </div>:perf?.counterparty_visible?<p className="muted">Karşı taraf henüz performans kartı göndermedi.</p>:perf?.my_card_id?<p className="muted">Karşı tarafın değerlendirmesi henüz yok.</p>:<p className="muted">Karşı tarafın kartı, siz kartınızı gönderdikten sonra görünür olur.</p>}
    </section>}

    <section className="card" style={{marginTop:18}}>
      <div className="eyebrow">İki Katmanlı Veri Odası</div>
      <h3>Ortak alan + kurum içi alan</h3>
      <p className="muted">Ortak kayıtlar iki tarafça görülebilir. İç katmandaki not ve belgeler yalnız ilgili şirket üyelerine açıktır. Bu ayrım veritabanı erişim kurallarıyla uygulanır.</p>
    </section>
  </main>
}
