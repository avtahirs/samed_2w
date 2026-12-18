import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {
  adminUpsertCategoryVerification,
  adminUpsertCompanyComplianceCheck,
  adminUpsertCompanyMemberAuthority,
  adminUpsertUserIdentityCheck
} from '@/app/actions/core'
import {requirePlatformAdminAny} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const checkLabel:Record<string,string>={
  kyb_registration:'Şirket / KYB',
  sanctions_screening:'Yaptırım Taraması',
  beneficial_owner:'Nihai Faydalı Sahip',
  signatory_authority:'Temsil / İmza',
  tax_registry:'Vergi / Sicil',
  adverse_media:'Olumsuz Haber',
  bank_account:'Banka Hesabı',
  other:'Diğer'
}

export default async function ApprovalCenter(){
  const {supabase,can}=await requirePlatformAdminAny(['approvals.view','compliance.view'])
  const canApprovalView=can('approvals.view')
  const canApprovalManage=can('approvals.manage')
  const canComplianceView=can('compliance.view')
  const canComplianceManage=can('compliance.manage')
  const [
    {data:identities},{data:compliance},
    {data:authorities},{data:categories},{data:cases}
  ]=await Promise.all([
    supabase.from('user_identity_checks').select('*,profiles(full_name,job_title)').in('status',['review','expired']).order('checked_at'),
    supabase.from('company_compliance_checks').select('*,companies(name,city)').in('status',['review','expired']).order('checked_at'),
    supabase.from('company_member_authority_checks').select('*,companies(name),profiles(full_name,job_title)').in('status',['review','expired']).order('checked_at'),
    supabase.from('company_category_verifications').select('*,companies(name,city)').in('status',['pending','expired']).order('updated_at'),
    supabase.from('transaction_cases').select('id,operation_id,case_type,status,requested_resolution,description,created_at,companies:opened_company_id(name)').in('status',['open','waiting_counterparty','under_review']).order('created_at')
  ])

  const total=(canApprovalView?(cases?.length||0):0)+(canComplianceView?(identities?.length||0)+(compliance?.length||0)+(authorities?.length||0)+(categories?.length||0):0)

  return <main className={"wrap admin-approval-center "+((!canApprovalManage&&!canComplianceManage)?"admin-readonly":"")}>
    <RoleNav role="admin"/>

    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU ADMIN · ONAY MERKEZİ</span><h1>Bekleyen Kararları Tek Kuyrukta Yönetin</h1><p>Kimlik, KYB/uyum, temsil-imza yetkisi, kategori doğrulaması ve uyuşmazlık dosyalarını tek merkezden değerlendirin.</p></div>
      <div className="hero-mini-stats"><span><b>{total}</b> Yönetim Bekleyen</span><span><b>{cases?.length||0}</b> Uyuşmazlık</span></div>
    </section>

    {!total&&<div className="okbox">Şu anda yönetim kararı bekleyen kayıt yok.</div>}

    <section className="admin-approval-grid">
      {canComplianceView&&<div className={"card "+(!canComplianceManage?"admin-readonly":"")}>
        <div className="section-heading"><span>KİMLİK</span><h2>Kimlik İncelemeleri · {identities?.length||0}</h2></div>
        {!identities?.length?<p className="muted">Bekleyen kimlik kaydı yok.</p>:<div className="approval-list">{identities.map((x:any)=><div className="approval-item" key={x.user_id}>
          <div><b><IdentityNameServer name={x.profiles?.full_name||'Kullanıcı'} entityType="user" entityId={x.user_id} className="compact"/></b><small>{x.source_provider} · {x.status} · {fmtDate(x.checked_at)}</small></div>
          <div className="actions">
            <Link className="btn ghost" href="/admin/uyum-risk">{x.status==='expired'?'Yenile / İncele':'İncele'}</Link>
            {canComplianceManage&&x.status==='review'&&<ActionForm action={adminUpsertUserIdentityCheck}>
              <input type="hidden" name="user_id" value={x.user_id}/><input type="hidden" name="status" value="clear"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/>
              <input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="source_reference" value={x.source_reference||''}/>
              <input type="hidden" name="checked_at" value=""/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn gold">Doğrula</button>
            </ActionForm>}
            {canComplianceManage&&x.status==='review'&&<ActionForm action={adminUpsertUserIdentityCheck} confirmMessage="Kimlik kaydı bloke edilsin mi?">
              <input type="hidden" name="user_id" value={x.user_id}/><input type="hidden" name="status" value="blocked"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/>
              <input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="source_reference" value={x.source_reference||''}/>
              <input type="hidden" name="checked_at" value=""/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn danger">Bloke</button>
            </ActionForm>}
          </div>
        </div>)}</div>}
      </div>}

      {canComplianceView&&<div className={"card "+(!canComplianceManage?"admin-readonly":"")}>
        <div className="section-heading"><span>KYB / UYUM</span><h2>Şirket Kontrolleri · {compliance?.length||0}</h2></div>
        {!compliance?.length?<p className="muted">Bekleyen şirket uyum kaydı yok.</p>:<div className="approval-list">{compliance.map((x:any)=><div className="approval-item" key={x.id}>
          <div><b><IdentityNameServer name={x.companies?.name||'Şirket'} entityType="company" entityId={x.company_id} className="compact"/> · {checkLabel[x.check_type]||x.check_type}</b><small>{x.source_provider} · {x.status} · {fmtDate(x.checked_at)}</small></div>
          <div className="actions">
            <Link className="btn ghost" href="/admin/uyum-risk">{x.status==='expired'?'Yenile / İncele':'İncele'}</Link>
            {canComplianceManage&&x.status==='review'&&<ActionForm action={adminUpsertCompanyComplianceCheck}>
              <input type="hidden" name="check_id" value={x.id}/><input type="hidden" name="company_id" value={x.company_id}/><input type="hidden" name="check_type" value={x.check_type}/><input type="hidden" name="status" value="clear"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/><input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="source_reference" value={x.source_reference||''}/>
              <input type="hidden" name="checked_at" value=""/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn gold">Temiz / Uygun</button>
            </ActionForm>}
            {canComplianceManage&&x.status==='review'&&<ActionForm action={adminUpsertCompanyComplianceCheck} confirmMessage="Şirket kontrolü bloke edilsin mi?">
              <input type="hidden" name="check_id" value={x.id}/><input type="hidden" name="company_id" value={x.company_id}/><input type="hidden" name="check_type" value={x.check_type}/><input type="hidden" name="status" value="blocked"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/><input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="source_reference" value={x.source_reference||''}/>
              <input type="hidden" name="checked_at" value=""/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn danger">Bloke</button>
            </ActionForm>}
          </div>
        </div>)}</div>}
      </div>}

      {canComplianceView&&<div className={"card "+(!canComplianceManage?"admin-readonly":"")}>
        <div className="section-heading"><span>TEMSİL / İMZA</span><h2>Yetki Kontrolleri · {authorities?.length||0}</h2></div>
        {!authorities?.length?<p className="muted">Bekleyen yetki kontrolü yok.</p>:<div className="approval-list">{authorities.map((x:any)=><div className="approval-item" key={x.company_id+':'+x.user_id+':'+x.authority_type}>
          <div><b><IdentityNameServer name={x.profiles?.full_name||'Kullanıcı'} entityType="user" entityId={x.user_id} className="compact"/> · <IdentityNameServer name={x.companies?.name||'Şirket'} entityType="company" entityId={x.company_id} className="compact"/></b><small>{x.authority_type==='property_sign'?'İmza':'Temsil'} · {x.status}</small></div>
          <div className="actions">
            <Link className="btn ghost" href="/admin/uyum-risk">{x.status==='expired'?'Yenile / İncele':'İncele'}</Link>
            {canComplianceManage&&x.status==='review'&&<ActionForm action={adminUpsertCompanyMemberAuthority}>
              <input type="hidden" name="company_id" value={x.company_id}/><input type="hidden" name="user_id" value={x.user_id}/><input type="hidden" name="authority_type" value={x.authority_type}/><input type="hidden" name="status" value="clear"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/><input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="source_reference" value={x.source_reference||''}/>
              <input type="hidden" name="checked_at" value=""/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn gold">Yetkiyi Doğrula</button>
            </ActionForm>}
            {canComplianceManage&&x.status==='review'&&<ActionForm action={adminUpsertCompanyMemberAuthority} confirmMessage="Bu yetki bloke edilsin mi?">
              <input type="hidden" name="company_id" value={x.company_id}/><input type="hidden" name="user_id" value={x.user_id}/><input type="hidden" name="authority_type" value={x.authority_type}/><input type="hidden" name="status" value="blocked"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/><input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="source_reference" value={x.source_reference||''}/>
              <input type="hidden" name="checked_at" value=""/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn danger">Bloke</button>
            </ActionForm>}
          </div>
        </div>)}</div>}
      </div>}

      {canComplianceView&&<div className={"card "+(!canComplianceManage?"admin-readonly":"")}>
        <div className="section-heading"><span>KABİLİYET</span><h2>Kategori Doğrulamaları · {categories?.length||0}</h2></div>
        {!categories?.length?<p className="muted">Bekleyen kategori doğrulaması yok.</p>:<div className="approval-list">{categories.map((x:any)=><div className="approval-item" key={x.id}>
          <div><b><IdentityNameServer name={x.companies?.name||'Şirket'} entityType="company" entityId={x.company_id} className="compact"/> · {x.category_name}</b><small>{x.source_provider} · {x.status}</small></div>
          <div className="actions">
            <Link className="btn ghost" href="/admin/dogrulama">{x.status==='expired'?'Yenile / İncele':'İncele'}</Link>
            {canComplianceManage&&x.status==='pending'&&<ActionForm action={adminUpsertCategoryVerification}>
              <input type="hidden" name="company_id" value={x.company_id}/><input type="hidden" name="category" value={x.category_name}/><input type="hidden" name="status" value="verified"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/><input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn gold">Doğrula</button>
            </ActionForm>}
            {canComplianceManage&&x.status==='pending'&&<ActionForm action={adminUpsertCategoryVerification} confirmMessage="Kategori doğrulaması başarısız olarak kaydedilsin mi?">
              <input type="hidden" name="company_id" value={x.company_id}/><input type="hidden" name="category" value={x.category_name}/><input type="hidden" name="status" value="failed"/>
              <input type="hidden" name="source_mode" value={x.source_mode}/><input type="hidden" name="source_provider" value={x.source_provider}/><input type="hidden" name="evidence_summary" value={x.evidence_summary||''}/><input type="hidden" name="expires_at" value={x.expires_at||''}/>
              <button className="btn danger">Başarısız</button>
            </ActionForm>}
          </div>
        </div>)}</div>}
      </div>}

      {canApprovalView&&<div className={"card "+(!canApprovalManage?"admin-readonly":"")}>
        <div className="section-heading"><span>UYUŞMAZLIK</span><h2>Açık Dosyalar · {cases?.length||0}</h2></div>
        {!cases?.length?<p className="muted">Açık uyuşmazlık dosyası yok.</p>:<div className="approval-list">{cases.map((x:any)=><div className="approval-item" key={x.id}>
          <div><b><IdentityNameServer name={x.companies?.name||'Şirket'} entityType="company" entityId={x.opened_company_id} className="compact"/> · {x.case_type}</b><small>{x.status} · {fmtDate(x.created_at)}</small><p>{x.requested_resolution}</p></div>
          <div className="actions"><Link className="btn gold" href="/admin/cases">{canApprovalManage?'Dosyayı İncele / Karar Ver':'Dosyayı İncele'}</Link></div>
        </div>)}</div>}
      </div>}
    </section>
  </main>
}
