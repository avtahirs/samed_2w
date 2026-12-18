import ActionForm from '@/components/ActionForm'
import {createTrustEndorsement,revokeTrustEndorsement} from '@/app/actions/trust'
import IdentityName from '@/components/IdentityName'

type Dimension={label:string,value:number|null|undefined}

const kindLabel:Record<string,string>={
  recommendation:'Öneri',
  capability:'Yetkinlik Tasdiki',
  relationship:'İş İlişkisi Teyidi'
}
const relationLabel:Record<string,string>={
  customer:'Müşteri',supplier:'Tedarikçi',partner:'İş Ortağı',employer:'İşveren',
  colleague:'Çalışma Arkadaşı',advisor:'Danışman',other:'Diğer'
}

function levelLabel(level?:string|null){
  if(level==='high')return 'Yüksek Güven'
  if(level==='established')return 'Yerleşik Güven'
  if(level==='developing')return 'Gelişen Güven'
  if(level==='limited')return 'Sınırlı Kanıt'
  return 'Kanıt Birikiyor'
}

export function VerificationBasis({items}:{items:{label:string,status:string,detail?:string}[]}){
  return <section className="trust-basis-panel trust-dark-panel">
    <div className="trust-panel-heading"><span>DOĞRULAMA DAYANAKLARI</span><small>Kayıt, belge ve işlem temelli kanıtlar</small></div>
    <div className="trust-basis-list">
      {items.map((item,index)=><div className="trust-basis-row" key={item.label}>
        <span className={'trust-basis-icon '+(item.status==='verified'?'verified':'recorded')}>{item.status==='verified'?'✓':index+1}</span>
        <div><b>{item.label}</b>{item.detail&&<small>{item.detail}</small>}</div>
        <em className={item.status==='verified'?'verified':'recorded'}>{item.status==='verified'?'DOĞRULANDI':'KAYITLI'}</em>
      </div>)}
    </div>
    <div className="trust-panel-source">Dayanaklar: resmî kayıt · belge · işlem kaydı · nitelikli teyit</div>
  </section>
}

export function TrustScorePanel({
  score,level,dimensions,evidenceCount,lastEvidenceAt
}:{
  score:number|null|undefined
  level:string|null|undefined
  dimensions:Dimension[]
  evidenceCount?:number|null
  lastEvidenceAt?:string|null
}){
  const shown=score==null?'—':String(score)
  const pct=score==null?0:Math.max(0,Math.min(100,score))
  return <section className="trust-score-panel trust-dark-panel">
    <div className="trust-panel-heading"><span>GÜVEN GRAFİĞİ</span><small>Her sonuç kendi dayanağıyla birlikte değerlendirilir</small></div>
    <div className="trust-radar" style={{'--trust-score':pct} as React.CSSProperties}>
      <div className="trust-radar-orbit orbit-one"/>
      <div className="trust-radar-orbit orbit-two"/>
      <div className="trust-radar-spokes"/>
      <div className="trust-score-core">
        <strong>{shown}</strong>{score!=null&&<span>/ 100</span>}
        <small>{levelLabel(level)}</small>
      </div>
      {dimensions.slice(0,5).map((d,index)=><div className={'trust-radar-node node-'+(index+1)} key={d.label}>
        <i>{d.value==null?'—':d.value}</i>
        <span>{d.label}</span>
      </div>)}
    </div>
    <div className="trust-evidence-foot">
      <span><b>{evidenceCount??0}</b> görünür dayanak</span>
      <span>{lastEvidenceAt?'Güncelleme '+new Intl.DateTimeFormat('tr-TR',{dateStyle:'medium'}).format(new Date(lastEvidenceAt)):'Yeterli güncel kanıt henüz oluşmadı'}</span>
    </div>
  </section>
}

export function EndorsementNetwork({
  targetType,targetId,endorsements,canEndorse,endorsementMedia={}
}:{
  targetType:'company'|'professional'
  targetId:string
  endorsements:any[]
  canEndorse:boolean
  endorsementMedia?:Record<string,string>
}){
  return <section className="trust-network-section">
    <div className="section-heading">
      <span>İTİBAR & GÜVEN AĞI</span>
      <h2>Nitelikli Referanslar ve Tasdikler</h2>
    </div>
    <p className="trust-network-explainer">
      Referanslar tek başına doğrulanmış statüsü oluşturmaz. WEONDU; referans verenin doğrulama, işlem ve performans geçmişini ağırlıklandırır; karşılıklı referansların etkisini sınırlar.
    </p>

    {canEndorse&&<details className="trust-endorsement-composer">
      <summary>Öneri / Tasdik Ekle</summary>
      <ActionForm className="form trust-endorsement-form" action={createTrustEndorsement}>
        <input type="hidden" name="target_type" value={targetType}/>
        <input type="hidden" name="target_id" value={targetId}/>
        <div className="grid2">
          <label>Katkı türü
            <select name="kind" defaultValue="recommendation">
              <option value="recommendation">Öneri / Referans</option>
              <option value="capability">Yetkinlik Tasdiki</option>
              <option value="relationship">İş İlişkisi Teyidi</option>
            </select>
          </label>
          <label>İlişki
            <select name="relationship_type" defaultValue={targetType==='company'?'customer':'colleague'}>
              <option value="customer">Müşteri</option>
              <option value="supplier">Tedarikçi</option>
              <option value="partner">İş Ortağı</option>
              <option value="employer">İşveren</option>
              <option value="colleague">Çalışma Arkadaşı</option>
              <option value="advisor">Danışman</option>
              <option value="other">Diğer</option>
            </select>
          </label>
        </div>
        <label>Yetkinlik / kabiliyet <input name="capability" maxLength={100} placeholder="Yalnız Yetkinlik Tasdiki seçildiğinde doldurun"/></label>
        <label>Kısa açıklama <textarea name="note" maxLength={700} placeholder="Doğrudan deneyiminizi ve neyi teyit ettiğinizi somut biçimde yazın."/></label>
        <small className="muted">Bu katkı profil üzerinde görünür olur ve güven ağı hesaplamasında sınırlı, ağırlıklı bir sinyal olarak kullanılır.</small>
        <button className="btn gold">Kaydet</button>
      </ActionForm>
    </details>}

    {!endorsements.length&&<div className="trust-network-empty">Henüz görünür referans veya tasdik yok.</div>}
    {!!endorsements.length&&<div className="trust-network-grid">
      {endorsements.map((e:any)=><article className="trust-endorsement-card" key={e.id}>
        <header>
          <div><span>{kindLabel[e.endorsement_kind]||e.endorsement_kind}</span><b>{e.capability||relationLabel[e.relationship_type]||'Referans'}</b></div>
          <em>Ağırlık {e.trust_weight}/4</em>
        </header>
        {e.note&&<p>{e.note}</p>}
        <footer>
          <div><strong><IdentityName name={e.endorser_name} imageUrl={endorsementMedia[e.id]} kind={e.endorser_kind==='company_rep'?'company':'person'} className="compact"/></strong><small>{e.basis_label}</small></div>
          {e.can_revoke&&<ActionForm action={revokeTrustEndorsement}>
            <input type="hidden" name="endorsement_id" value={e.id}/>
            <input type="hidden" name="target_type" value={targetType}/>
            <input type="hidden" name="target_id" value={targetId}/>
            <button className="trust-revoke">Geri çek</button>
          </ActionForm>}
        </footer>
      </article>)}
    </div>}
  </section>
}
