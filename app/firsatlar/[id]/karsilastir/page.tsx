import Link from 'next/link'
import {notFound} from 'next/navigation'
import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {acceptMarketResponse,cancelMarketBafo,requestMarketBafo} from '@/app/actions/core'
import {requireCompanyUser} from '@/lib/auth'
import IdentityNameServer from '@/components/IdentityNameServer'

function money(v:any,c:string|null){return v==null?'—':new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(v))+' '+(c==='TRY'?'TL':c||'')}
const statusLabel:Record<string,string>={submitted:'Aktif',accepted:'Kabul Edildi',rejected:'Reddedildi',withdrawn:'Geri Çekildi'}
const bafoLabel:Record<string,string>={requested:'BAFO Bekleniyor',submitted:'BAFO Geldi',cancelled:'BAFO İptal'}

export default async function CompareOffers({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const {supabase,profile,companyId}=await requireCompanyUser()
  const {data:post}=await supabase.from('market_posts').select('*').eq('id',id).maybeSingle()
  if(!post||post.company_id!==companyId)notFound()

  const {data:comparison,error}=await supabase.rpc('market_offer_comparison',{p_post:id})
  if(error)throw error
  const rows=(comparison||[]) as any[]

  const active=rows.filter(r=>r.response_status==='submitted').length
  const bafoWaiting=rows.filter(r=>r.bafo_status==='requested').length
  const bafoSubmitted=rows.filter(r=>r.bafo_status==='submitted').length
  const accepted=rows.filter(r=>r.response_status==='accepted').length

  return <main className="wrap offer-compare-page">
    <RoleNav role={profile.role}/>
    <div className="discover-back"><Link href={'/firsatlar/'+id}>← Fırsata dön</Link></div>

    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">WEONDU TEKLİF KARŞILAŞTIRMA</span>
        <h1>{post.title}</h1>
        <p>İlk teklifleri, BAFO turlarını, termin farklarını ve teklif değişimini aynı ekranda görün. WEONDU karar vermez; karşılaştırılabilir ticari veriyi görünür kılar.</p>
      </div>
      <span className="badge">{post.status}</span>
    </section>

    <section className="offer-compare-kpis">
      <div><span>Toplam Yanıt</span><strong>{rows.length}</strong><small>Tüm şirket yanıtları</small></div>
      <div><span>Aktif Teklif</span><strong>{active}</strong><small>Henüz sonuçlanmamış</small></div>
      <div><span>BAFO Süreci</span><strong>{bafoWaiting+bafoSubmitted}</strong><small>{bafoWaiting} bekleniyor · {bafoSubmitted} geldi</small></div>
      <div><span>Kabul</span><strong>{accepted}</strong><small>Kilitlenmiş eşleşme</small></div>
    </section>

    {!rows.length&&<div className="card empty-premium"><b>Henüz teklif yok.</b><span>Teklif geldiğinde ilk tur ve BAFO burada karşılaştırılabilir.</span></div>}

    {!!rows.length&&<section className="offer-compare-grid">
      {rows.map((r:any)=>{
        const initialAmount=r.initial_amount
        const bafoAmount=r.bafo_amount
        const latestAmount=r.latest_amount
        const sameCurrency=r.comparable_change
        const change=r.amount_change_pct
        const leadDelta=r.initial_lead_time_days!=null&&r.bafo_lead_time_days!=null?r.bafo_lead_time_days-r.initial_lead_time_days:null
        return <article className={'offer-compare-card '+(r.response_status==='accepted'?'accepted':'')} key={r.response_id}>
          <header>
            <div><span className="offer-company-kicker">TEKLİF VEREN</span><h2><IdentityNameServer name={r.company_name||'Firma'} entityType="company" entityId={r.company_id}/></h2><small>{r.company_city||''}</small></div>
            <div className="offer-status-stack">
              <span className="badge">{statusLabel[r.response_status]||r.response_status}</span>
              {r.bafo_status&&<span className="badge">{bafoLabel[r.bafo_status]||r.bafo_status}</span>}
            </div>
          </header>

          <div className="offer-rounds">
            <div>
              <span>İlk Teklif</span>
              <strong>{r.response_kind==='offer'?money(initialAmount,r.initial_currency):'İlgi Bildirimi'}</strong>
              <small>{r.initial_lead_time_days!=null?'Termin '+r.initial_lead_time_days+' gün':'Termin belirtilmedi'}</small>
            </div>
            <div className="offer-round-arrow">→</div>
            <div className={bafoAmount!=null?'has-bafo':''}>
              <span>BAFO / Güncel</span>
              <strong>{bafoAmount!=null?money(bafoAmount,r.bafo_currency):money(latestAmount,r.latest_currency)}</strong>
              <small>{r.latest_lead_time_days!=null?'Termin '+r.latest_lead_time_days+' gün':'Termin belirtilmedi'}</small>
            </div>
          </div>

          {r.response_kind==='offer'&&<div className="offer-deltas">
            <div><span>Fiyat değişimi</span><b>{sameCurrency&&change!=null?(change>0?'+':'')+change+'%':'—'}</b><small>{sameCurrency&&r.amount_change!=null?money(r.amount_change,r.latest_currency):r.bafo_amount!=null?'Para birimleri farklı; yüzde hesaplanmadı':'BAFO yok'}</small></div>
            <div><span>Termin değişimi</span><b>{leadDelta==null?'—':(leadDelta>0?'+':'')+leadDelta+' gün'}</b><small>{leadDelta==null?'Karşılaştırılamıyor':leadDelta===0?'Değişmedi':leadDelta<0?'Daha kısa termin':'Daha uzun termin'}</small></div>
          </div>}

          {(r.bafo_note||r.initial_note)&&<div className="offer-note"><b>{r.bafo_note?'BAFO notu':'İlk teklif notu'}</b><p>{r.bafo_note||r.initial_note}</p></div>}

          <footer>
            <div className="offer-deadline">{r.bafo_status==='requested'&&r.bafo_deadline?'BAFO son tarih: '+r.bafo_deadline:r.bafo_status==='submitted'?'BAFO teslim edildi':'İlk tur'}</div>
            <div className="actions">
              {r.response_kind==='offer'&&r.response_status==='submitted'&&post.status==='active'&&!r.bafo_status&&<details>
                <summary className="btn ghost">BAFO İste</summary>
                <div className="card offer-bafo-popover">
                  <ActionForm className="form" action={requestMarketBafo}>
                    <input type="hidden" name="response_id" value={r.response_id}/><input type="hidden" name="post_id" value={post.id}/>
                    <label>Son tarih<input name="deadline" type="date" required/></label>
                    <label>Not<textarea name="note" placeholder="Son ve en iyi teklifinizi iletin."/></label>
                    <button className="btn navy">BAFO Talep Et</button>
                  </ActionForm>
                </div>
              </details>}
              {r.bafo_status==='requested'&&r.response_status==='submitted'&&<ActionForm action={cancelMarketBafo}><input type="hidden" name="response_id" value={r.response_id}/><input type="hidden" name="post_id" value={post.id}/><button className="btn ghost">BAFO İptal</button></ActionForm>}
              {r.response_status==='submitted'&&post.status==='active'&&r.bafo_status!=='requested'&&<ActionForm action={acceptMarketResponse}><input type="hidden" name="response_id" value={r.response_id}/><input type="hidden" name="post_id" value={post.id}/><button className="btn gold">{r.bafo_status==='submitted'?'BAFO’yu Kabul Et':'Teklifi Kabul Et'}</button></ActionForm>}
            </div>
          </footer>
        </article>
      })}
    </section>}

    <section className="card compare-rule-card">
      <div className="eyebrow">KARŞILAŞTIRMA KURALI</div>
      <h3>İlk teklif korunur; BAFO ayrı tur olarak kaydedilir.</h3>
      <p className="muted">Fiyat değişimi yalnız aynı para birimindeki ilk teklif ile BAFO arasında hesaplanır. Farklı para birimleri otomatik çevrilmez. Kabul edildiğinde kullanılan teklif turu ve ticari koşullar ayrıca kilitlenerek İşlem Odası Lite’a taşınır.</p>
    </section>
  </main>
}
