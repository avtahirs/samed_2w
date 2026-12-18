import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {decideInternalApprovalStep} from '@/app/actions/transaction-room'
import {requireCompanyUser} from '@/lib/auth'
import {fmtDate,shortId} from '@/lib/utils'

const moduleLabel:Record<string,string>={market:'Ticaret',service:'Ticaret',rental:'Ticaret',transfer:'Ticaret'}

export default async function PendingInternalApprovals(){
  const {supabase,profile}=await requireCompanyUser()

  const {data:rows,error}=await supabase.rpc('my_pending_internal_approvals')
  if(error)throw error

  return <main className="wrap">
    <RoleNav role={profile.role}/>
    <div className="discover-back"><Link href="/islemler">← İşlem Merkezine dön</Link></div>

    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">KURUMSAL KARAR KUYRUĞU</span>
        <h1>Onay Bekleyenler</h1>
        <p>Yalnız sizin sıranıza gelmiş kurum içi kararlar burada gösterilir. Önceki onay tamamlanmadan sonraki onay sahibi kuyruğa düşmez.</p>
      </div>
      <div className="hero-mini-stats"><span><b>{rows?.length||0}</b> Karar Bekliyor</span></div>
    </section>

    <section className="card">
      <div className="section-heading"><span>BENİM SIRAM</span><h2>Bekleyen Kurum İçi Onaylar</h2></div>
      {!rows?.length&&<div className="empty-premium"><b>Bekleyen kurum içi onayınız yok.</b><span>Yeni bir karar sırası size geldiğinde burada görünecek.</span></div>}
      <div className="approval-inbox">{(rows||[]).map((r:any)=><article className="approval-inbox-row" key={r.step_id}>
        <div className="approval-inbox-meta">
          <span>{moduleLabel[r.module_code]||r.module_code}</span>
          <b>{r.chain_title}</b>
          <small>{r.step_title} · Bağlı aşama: {r.gate_milestone_title}</small>
          <em>İşlem {shortId(r.operation_id)} · Revizyon {r.revision} · {fmtDate(r.created_at)}</em>
        </div>
        <div className="approval-inbox-actions">
          <Link className="btn secondary" href={'/islemler/'+r.operation_id}>İşlem Odasını Aç</Link>
          <ActionForm className="approval-inline-decision" action={decideInternalApprovalStep}>
            <input type="hidden" name="operation_id" value={r.operation_id}/>
            <input type="hidden" name="chain_id" value={r.chain_id}/>
            <input name="comment" maxLength={3000} placeholder="Karar notu / ret gerekçesi"/>
            <button className="btn navy" name="decision" value="approve">Onayla</button>
            <button className="btn danger" name="decision" value="reject">Reddet</button>
          </ActionForm>
        </div>
      </article>)}</div>
    </section>
  </main>
}
