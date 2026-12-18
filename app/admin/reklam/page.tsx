import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {
  adminReviewAdvertisingCampaign,adminUpdateAdvertisingSettings,
  adminUpdateAdvertisingProduct,adminRecordPersonalCreditPurchase,adminRecordAdvertisingPayment
} from '@/app/actions/advertising'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'

const n=(v:any)=>Number(v||0)
const productLabel:Record<string,string>={boost:'Öne Çıkar',targeted:'Hedefli Tanıtım',sponsorship:'Sponsorluk'}
const statusLabel:Record<string,string>={
  draft:'Taslak',pending_review:'İnceleme Bekliyor',active:'Aktif',paused:'Duraklatıldı',
  completed:'Tamamlandı',rejected:'Reddedildi',cancelled:'İptal'
}

export default async function AdvertisingAdmin(){
  const {supabase,can,isOwner}=await requirePlatformAdmin('advertising.view')
  const canManage=can('advertising.manage')
  const [
    {data:dayRows},{data:monthRows},{data:dayFinance},{data:monthFinance},{data:settings},{data:products},
    {data:pending},{data:campaigns},{data:users}
  ]=await Promise.all([
    supabase.rpc('admin_advertising_snapshot',{p_period:'day'}),
    supabase.rpc('admin_advertising_snapshot',{p_period:'month'}),
    supabase.rpc('admin_advertising_financial_snapshot',{p_period:'day'}),
    supabase.rpc('admin_advertising_financial_snapshot',{p_period:'month'}),
    supabase.from('advertising_settings').select('*').eq('id',1).maybeSingle(),
    supabase.from('advertising_products').select('*').order('sort_order'),
    supabase.from('ad_campaigns').select('*').eq('status','pending_review').order('created_at'),
    supabase.from('ad_campaigns').select('*').order('created_at',{ascending:false}).limit(200),
    supabase.from('profiles').select('id,full_name,role').eq('is_active',true).order('full_name').limit(500)
  ])
  const day=(dayRows as any[])?.[0]||{}
  const month=(monthRows as any[])?.[0]||{}
  const financialDay=(dayFinance as any)||{}
  const financialMonth=(monthFinance as any)||{}
  const productFinance=(financialMonth.products||{}) as Record<string,any>
  const revenueLine=(rows:any[])=>rows?.length?rows.map((x:any)=>x.currency+' '+Number(x.amount||0).toLocaleString('en-US',{maximumFractionDigits:2})).join(' · '):'0'
  const eligibleCampaigns=(campaigns||[]).filter((x:any)=>!['rejected','cancelled'].includes(x.status))

  return <main className="wrap admin-command-center">
    <RoleNav role="admin"/>
    <section className="platform-hero">
      <div><span className="platform-kicker">WEONDU ADMIN · REKLAM & SPONSORLUK</span><h1>Gelir ile ticari faydayı birlikte yönetin.</h1><p>Öne Çıkar, Hedefli Tanıtım ve Sponsorluk kampanyalarını; Credit tüketimi, görünürlük ve işleme dönüşüm zinciriyle izleyin.</p><div className="hero-action-cluster"><Link className="btn secondary inverse" href="/admin/reklam/export">CSV Raporunu İndir</Link></div></div>
      <div className="hero-mini-stats"><span><b>{month.active_campaigns||0}</b> Aktif Kampanya</span><span><b>{month.spent_credits||0}</b> Aylık Harcanan Credit</span></div>
    </section>

    <section className="admin-report-period-grid">
      <article className="card admin-report-period">
        <div className="section-heading"><span>BUGÜN</span><h2>Reklam Özeti</h2></div>
        <div className="admin-report-kpis">
          <div><span>Yeni kampanya</span><b>{day.campaigns_created||0}</b></div>
          <div><span>Reklamveren</span><b>{day.advertisers||0}</b></div>
          <div><span>Gösterim</span><b>{day.impressions||0}</b></div>
          <div><span>Nitelikli tıklama</span><b>{day.qualified_clicks||0}</b></div>
          <div><span>Connect</span><b>{day.connects||0}</b></div>
          <div><span>Teklif</span><b>{day.offers||0}</b></div>
          <div><span>Başvuru</span><b>{day.applications||0}</b></div>
          <div><span>İşlem</span><b>{day.transactions||0}</b></div>
        </div>
      </article>
      <article className="card admin-report-period">
        <div className="section-heading"><span>BU AY</span><h2>Ticari Dönüşüm</h2></div>
        <div className="admin-report-kpis">
          <div><span>Kampanya</span><b>{month.campaigns_created||0}</b></div>
          <div><span>Bütçe</span><b>{month.budget_credits||0}</b></div>
          <div><span>Rezerv</span><b>{month.charged_credits||0}</b></div>
          <div><span>Harcanan</span><b>{month.spent_credits||0}</b></div>
          <div><span>İade</span><b>{month.refunded_credits||0}</b></div>
          <div><span>Connect</span><b>{month.connects||0}</b></div>
          <div><span>Kabul</span><b>{month.accepts||0}</b></div>
          <div><span>İşlem</span><b>{month.transactions||0}</b></div>
        </div>
      </article>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>GELİR MİMARİSİ</span><h2>Öne Çıkar · Hedefli Tanıtım · Sponsorluk</h2></div>
      <div className="admin-report-kpis">
        {(['boost','targeted','sponsorship'] as const).map(code=>{const x=productFinance[code]||{};return <div key={code}>
          <span>{productLabel[code]}</span>
          <b>{revenueLine(x.direct_revenue||[])}</b>
          <small>{n(x.nominal_effective_credits)} nominal Credit · yaklaşık USD {n(x.nominal_value_usd).toLocaleString('en-US',{maximumFractionDigits:2})}</small>
        </div>})}
        <div><span>Doğrudan reklam geliri</span><b>{revenueLine(financialMonth.direct_revenue_by_currency||[])}</b><small>Gerçekleşmiş tahsilat</small></div>
        <div><span>Credit satış geliri</span><b>{revenueLine(financialMonth.credit_purchase_revenue_by_currency||[])}</b><small>Tekrar gelir sayılmaz</small></div>
        <div><span>Motor modu</span><b>{financialMonth.mode==='commercial'?'Ticari':'Ücretsiz / Preview'}</b><small>Bugün doğrudan gelir: {revenueLine(financialDay.direct_revenue_by_currency||[])}</small></div>
      </div>
      <p className="muted" style={{marginBottom:0}}>{financialMonth.accounting_note||'Credit satın alma geliri bir kez kaydedilir; kampanya tüketimi ikinci kez nakit gelir sayılmaz.'}</p>
    </section>

    {!!(pending||[]).length&&<section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>ONAY</span><h2>İnceleme Bekleyen Kampanyalar</h2></div>
      <div className="operation-list">{(pending||[]).map((c:any)=><div className="operation-row" key={c.id}>
        <span className="operation-module">{productLabel[c.product_code]||c.product_code}</span>
        <div><b>{c.name}</b><small>{c.owner_kind==='company'?'Şirket':'Kişi'} · {c.subject_type} · {c.budget_credits} Credit · {c.placements.join(', ')}</small></div>
        <em>{fmtDate(c.created_at)}</em>
        {canManage&&<div className="actions">
          <ActionForm action={adminReviewAdvertisingCampaign}><input type="hidden" name="campaign_id" value={c.id}/><input type="hidden" name="decision" value="approve"/><input type="hidden" name="note" value="Yönetim incelemesiyle onaylandı."/><button className="btn gold">Onayla</button></ActionForm>
          <ActionForm action={adminReviewAdvertisingCampaign} confirmMessage="Kampanya reddedilecek. Devam edilsin mi?"><input type="hidden" name="campaign_id" value={c.id}/><input type="hidden" name="decision" value="reject"/><input type="hidden" name="note" value="Yönetim incelemesinde uygun bulunmadı."/><button className="btn ghost">Reddet</button></ActionForm>
        </div>}
      </div>)}</div>
    </section>}

    {isOwner&&<section className="grid2" style={{marginTop:16}}>
      <div className="card">
        <div className="section-heading"><span>MOTOR</span><h2>Dağıtım ve Ticari Kurallar</h2></div>
        <ActionForm className="form" action={adminUpdateAdvertisingSettings}>
          <div className="grid2">
            <label>Mod<select name="mode" defaultValue={settings?.mode||'commercial'}><option value="commercial">Ticari</option><option value="preview">Önizleme / ölçüm</option></select></label>
            <label>Sponsorlu pay üst sınırı · %<input name="sponsored_share" type="number" min="1" max="30" defaultValue={settings?.sponsored_share_percent||15}/></label>
            <label>Kişi başı günlük gösterim sınırı<input name="frequency_cap" type="number" min="1" max="20" defaultValue={settings?.frequency_cap_daily||3}/></label>
            <label>Admin onay sınırı · Credit<input name="review_threshold" type="number" min="1" max="10000000" defaultValue={settings?.review_budget_threshold_credits||1000}/></label>
            <label>Kalite alt sınırı · 0–100<input name="quality_floor" type="number" min="0" max="100" defaultValue={settings?.quality_floor||55}/></label>
            <label>Atıf penceresi · gün<input name="attribution_days" type="number" min="1" max="90" defaultValue={settings?.attribution_days||30}/></label>
            <label>Reklamveren başına aktif kampanya<input name="max_active" type="number" min="1" max="100" defaultValue={settings?.max_active_campaigns_per_owner||20}/></label>
          </div>
          <button className="btn navy">Reklam Motorunu Kaydet</button>
        </ActionForm>
      </div>
      <div className="card">
        <div className="section-heading"><span>KİŞİSEL CREDIT</span><h2>Work Reklam Credit Satışı</h2></div>
        <ActionForm className="form" action={adminRecordPersonalCreditPurchase}>
          <label>Kullanıcı<select name="user_id" required defaultValue=""><option value="" disabled>Kullanıcı seçin</option>{(users||[]).filter((x:any)=>x.role!=='admin').map((x:any)=><option value={x.id} key={x.id}>{x.full_name} · {x.role}</option>)}</select></label>
          <label>Credit<input name="credits" type="number" min="1" max="10000000" required/></label>
          <div className="grid2"><label>Tutar<input name="amount" type="number" min="0.01" step="0.01" required/></label><label>Para birimi<input name="currency" defaultValue="USD" maxLength={3}/></label></div>
          <label>Not<textarea name="note" maxLength={1000} placeholder="Work reklam Credit satışı"/></label>
          <button className="btn gold">Credit ve Geliri Kaydet</button>
        </ActionForm>
      </div>
    </section>}

    {canManage&&settings?.mode==='commercial'&&!!eligibleCampaigns.length&&<section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>DOĞRUDAN TAHSİLAT</span><h2>Reklam / Sponsorluk Geliri Kaydet</h2></div>
      <ActionForm className="form" action={adminRecordAdvertisingPayment}>
        <label>Kampanya<select name="campaign_id" required defaultValue=""><option value="" disabled>Kampanya seçin</option>{eligibleCampaigns.map((x:any)=><option value={x.id} key={x.id}>{productLabel[x.product_code]||x.product_code} · {x.name}</option>)}</select></label>
        <div className="grid2"><label>Tutar<input name="amount" type="number" min="0.01" step="0.01" required/></label><label>Para birimi<input name="currency" defaultValue="USD" maxLength={3} required/></label></div>
        <label>Açıklama<textarea name="note" maxLength={1000} placeholder="Doğrudan kampanya / sponsorluk tahsilatı"/></label>
        <button className="btn gold">Geliri Kaydet</button>
      </ActionForm>
    </section>}

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>ÜRÜNLER</span><h2>Üçlü Gelir Modeli</h2></div>
      <div className="admin-credit-editor-list">{(products||[]).map((p:any)=><ActionForm className="admin-credit-editor-row" action={adminUpdateAdvertisingProduct} key={p.code}>
        <input type="hidden" name="code" value={p.code}/>
        <div className="admin-credit-editor-copy"><b>{p.name}</b><small>{p.description}</small><em>{p.billing_model}</em></div>
        <label>Birim Credit<input name="base_credits" type="number" min="1" max="1000000" defaultValue={p.base_credits} disabled={!isOwner}/></label>
        <label>Min bütçe<input name="min_budget" type="number" min="1" max="10000000" defaultValue={p.min_budget_credits} disabled={!isOwner}/></label>
        <label>Maks bütçe<input name="max_budget" type="number" min="1" max="10000000" defaultValue={p.max_budget_credits} disabled={!isOwner}/></label>
        <label>Min gün<input name="min_days" type="number" min="1" max="365" defaultValue={p.min_days} disabled={!isOwner}/></label>
        <label>Maks gün<input name="max_days" type="number" min="1" max="365" defaultValue={p.max_days} disabled={!isOwner}/></label>
        {isOwner&&<><label className="checkline"><input name="requires_review" type="checkbox" defaultChecked={p.requires_review}/> Onay</label><label className="checkline"><input name="is_active" type="checkbox" defaultChecked={p.is_active}/> Aktif</label><button className="btn ghost">Güncelle</button></>}
      </ActionForm>)}</div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>KAMPANYA DEFTERİ</span><h2>Son Kampanyalar</h2></div>
      <div className="operation-list">{(campaigns||[]).map((c:any)=><div className="operation-row" key={c.id}>
        <span className="operation-module">{productLabel[c.product_code]||c.product_code}</span>
        <div><b>{c.name}</b><small>{c.owner_kind==='company'?'Şirket':'Kişi'} · {statusLabel[c.status]||c.status} · {c.objective} · {c.placements.join(', ')}</small></div>
        <small>Bütçe {n(c.budget_credits)} · Harcanan {n(c.spent_credits)} · İade {n(c.refunded_credits)} Credit</small>
        <em>{fmtDate(c.created_at)}</em>
      </div>)}</div>
    </section>
  </main>
}
