import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {
  adminRecordCreditPurchase,
  adminRecordOtherRevenue,
  adminRecordSubscriptionPayment
} from '@/app/actions/core'
import {requirePlatformOwnerUnlocked} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const n=(v:any)=>Number(v||0)
const money=(v:any)=>new Intl.NumberFormat('en-US',{maximumFractionDigits:2}).format(n(v))

export default async function AdminReports(){
  const {supabase}=await requirePlatformOwnerUnlocked()
  const canManage=true
  const canFinancial=true
  const now=new Date()
  const monthStart=new Date(now.getFullYear(),now.getMonth(),1).toISOString()

  const [
    {data:dayOperational},{data:monthOperational},{data:dayFinancial},{data:monthFinancial},{data:adMonthFinancial},{data:companies},{data:subs},
    {data:ledger},{data:usage},{data:revenue},{data:accounts}
  ]=await Promise.all([
    supabase.rpc('admin_operational_reporting_snapshot',{p_period:'day'}),
    supabase.rpc('admin_operational_reporting_snapshot',{p_period:'month'}),
    canFinancial?supabase.rpc('admin_reporting_snapshot',{p_period:'day'}):Promise.resolve({data:null,error:null} as any),
    canFinancial?supabase.rpc('admin_reporting_snapshot',{p_period:'month'}):Promise.resolve({data:null,error:null} as any),
    canFinancial?supabase.rpc('admin_advertising_financial_snapshot',{p_period:'month'}):Promise.resolve({data:null,error:null} as any),
    supabase.from('companies').select('id,name,city,sector').order('name'),
    supabase.from('billing_subscription_events').select('*').gte('occurred_at',monthStart).order('occurred_at',{ascending:false}).limit(200),
    supabase.from('company_credit_ledger').select('*').gte('created_at',monthStart).order('created_at',{ascending:false}).limit(500),
    supabase.from('company_credit_usage_events').select('*').gte('created_at',monthStart).order('created_at',{ascending:false}).limit(1000),
    supabase.from('platform_revenue_events').select('*').gte('occurred_at',monthStart).order('occurred_at',{ascending:false}).limit(500),
    supabase.from('company_billing_accounts').select('*').order('updated_at',{ascending:false})
  ])

  const day={...((dayOperational as any)||{}),...((dayFinancial as any)||{})}
  const month={...((monthOperational as any)||{}),...((monthFinancial as any)||{})}
  const adMonth=(adMonthFinancial as any)||{}
  const adProducts=(adMonth.products||{}) as Record<string,any>
  const productLabel:Record<string,string>={boost:'Öne Çıkar',targeted:'Hedefli Tanıtım',sponsorship:'Sponsorluk'}
  const revenueLine=(rows:any[])=>rows?.length?rows.map((x:any)=>x.currency+' '+money(x.amount)).join(' · '):'0'
  const companyName=new Map((companies||[]).map((x:any)=>[x.id,x.name]))

  const byCompany=new Map<string,{purchased:number,granted:number,spent:number,nominal:number,revenue:Record<string,number>}>()
  for(const c of companies||[])byCompany.set(c.id,{purchased:0,granted:0,spent:0,nominal:0,revenue:{}})
  for(const x of ledger||[]){
    const row=byCompany.get(x.company_id)
    if(!row)continue
    if(x.reason_code==='purchase'&&x.delta_credits>0)row.purchased+=n(x.delta_credits)
    if(['grant','adjustment'].includes(x.reason_code)&&x.delta_credits>0)row.granted+=n(x.delta_credits)
  }
  for(const x of usage||[]){
    const row=byCompany.get(x.company_id)
    if(!row)continue
    row.spent+=n(x.charged_credits)
    row.nominal+=n(x.nominal_credits)
  }
  for(const x of revenue||[]){
    if(!x.company_id)continue
    const row=byCompany.get(x.company_id)
    if(!row)continue
    row.revenue[x.currency]=(row.revenue[x.currency]||0)+n(x.amount)
  }
  const companyRows=[...byCompany.entries()]
    .map(([id,v])=>({id,name:companyName.get(id)||id,...v,totalRevenue:Object.values(v.revenue).reduce((a,b)=>a+b,0)}))
    .filter(x=>x.purchased||x.granted||x.spent||x.nominal||x.totalRevenue)
    .sort((a,b)=>b.totalRevenue-a.totalRevenue||b.spent-a.spent)

  const accountByCompany=new Map((accounts||[]).map((x:any)=>[x.company_id,x]))
  const activePaid=(accounts||[]).filter((x:any)=>x.status==='active'&&['business_access','unlimited_digital'].includes(x.plan_code))

  return <main className={"wrap admin-reporting-page "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki bilgileri görebilirsiniz; değişiklik ve yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}{!canFinancial&&<div className="notice"><b>Finansal detaylar kapalı.</b> Gelir, abonelik ödemeleri, Credit satın alma ve şirket bazlı finansal kayıtlar için ayrıca finansal rapor yetkisi gerekir.</div>}

    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU YÖNETİM RAPORLARI</span><h1>Günlük, Aylık ve Şirket Bazlı Raporlama</h1><p>Abonelik, Credit, kullanım ve gerçekleşmiş platform gelirlerini tek yerde izleyin. Gelir, aktif plan varsayımından değil kaydedilmiş gerçek gelir olaylarından hesaplanır.</p></div>
      <div className="hero-mini-stats">{canFinancial&&<span><b>{activePaid.length}</b> Aktif Ücretli Abonelik</span>}<span><b>{month.usage_events||0}</b> Aylık Credit Olayı</span></div>
    </section>

    <section className="admin-report-period-grid">
      <article className="card admin-report-period">
        <div className="section-heading"><span>BUGÜN</span><h2>Günlük Yönetim Özeti</h2></div>
        <div className="admin-report-kpis">
          <div><span>Yeni kullanıcı</span><b>{day.new_users||0}</b></div>
          <div><span>Yeni şirket</span><b>{day.new_companies||0}</b></div>
          {canFinancial&&<div><span>Abonelik ödemesi</span><b>{day.subscription_payments||0}</b></div>}
          {canFinancial&&<div><span>Credit satın alındı</span><b>{day.credits_purchased||0}</b></div>}
          <div><span>Credit harcandı</span><b>{day.credits_spent||0}</b></div>
          <div><span>Nominal kullanım</span><b>{day.nominal_credits||0}</b></div>
        </div>
        {canFinancial&&<div className="admin-report-revenue">
          <b>Bugünkü gelir</b>
          {(day.revenue_by_currency||[]).length?(day.revenue_by_currency||[]).map((x:any)=><span key={x.currency}>{x.currency} {money(x.amount)}</span>):<span>Henüz gelir kaydı yok</span>}
        </div>}
      </article>

      <article className="card admin-report-period">
        <div className="section-heading"><span>BU AY</span><h2>Aylık Yönetim Özeti</h2></div>
        <div className="admin-report-kpis">
          <div><span>Yeni kullanıcı</span><b>{month.new_users||0}</b></div>
          <div><span>Yeni şirket</span><b>{month.new_companies||0}</b></div>
          {canFinancial&&<div><span>Abonelik ödemesi</span><b>{month.subscription_payments||0}</b></div>}
          {canFinancial&&<div><span>Credit satın alındı</span><b>{month.credits_purchased||0}</b></div>}
          <div><span>Credit harcandı</span><b>{month.credits_spent||0}</b></div>
          <div><span>Nominal kullanım</span><b>{month.nominal_credits||0}</b></div>
        </div>
        {canFinancial&&<div className="admin-report-revenue">
          <b>Bu ay gelir</b>
          {(month.revenue_by_currency||[]).length?(month.revenue_by_currency||[]).map((x:any)=><span key={x.currency}>{x.currency} {money(x.amount)}</span>):<span>Henüz gelir kaydı yok</span>}
        </div>}
      </article>
    </section>

    {canFinancial&&<section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>REKLAM & SPONSORLUK</span><h2>Bu Ay Gelir ve Kullanım</h2></div>
      <div className="admin-report-kpis">
        {(['boost','targeted','sponsorship'] as const).map(code=>{const x=adProducts[code]||{};return <div key={code}>
          <span>{productLabel[code]}</span>
          <b>{revenueLine(x.direct_revenue||[])}</b>
          <small>{n(x.nominal_effective_credits)} nominal Credit · USD {money(x.nominal_value_usd||0)} karşılığı</small>
        </div>})}
        <div><span>Doğrudan reklam geliri</span><b>{revenueLine(adMonth.direct_revenue_by_currency||[])}</b><small>Gerçek tahsilat</small></div>
        <div><span>Credit satış geliri</span><b>{revenueLine(adMonth.credit_purchase_revenue_by_currency||[])}</b><small>Credit tüketimi burada tekrar gelir sayılmaz</small></div>
        <div><span>Reklam motoru</span><b>{adMonth.mode==='commercial'?'Ticari':'Ücretsiz / Preview'}</b><small>Gelir altyapısı aktif</small></div>
      </div>
      <p className="muted" style={{marginBottom:0}}>{adMonth.accounting_note||'Credit satın alma tahsilatı nakit gelir defterinde bir kez sayılır; kampanya Credit tüketimi ikinci kez gelir sayılmaz.'}</p>
    </section>}

    {canFinancial&&<section className="grid3 admin-revenue-entry-grid">
      <div className="card">
        <div className="section-heading"><span>ABONELİK</span><h2>Abonelik Ödemesi Kaydet</h2></div>
        {canManage&&canFinancial&&<ActionForm className="form" action={adminRecordSubscriptionPayment}>
          <label>Şirket<select name="company_id" required defaultValue=""><option value="" disabled>Şirket seçin</option>{(companies||[]).map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
          <label>Plan<select name="plan_code" defaultValue="business_access"><option value="business_access">Business Access</option><option value="unlimited_digital">Unlimited Digital</option></select></label>
          <div className="grid2"><label>Dönem<select name="period" defaultValue="monthly"><option value="monthly">Aylık</option><option value="yearly">Yıllık</option></select></label><label>Kullanıcı<input name="seats" type="number" min="1" max="10000" defaultValue="3" required/></label></div>
          <div className="grid2"><label>Tutar<input name="amount" type="number" min="0.01" step="0.01" required/></label><label>Para birimi<input name="currency" maxLength={3} defaultValue="USD" required/></label></div>
          <label>Not<textarea name="note" maxLength={1000}/></label>
          <button className="btn gold">Ödemeyi ve Aboneliği Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>CREDIT SATIŞI</span><h2>Credit Satışı Kaydet</h2></div>
        {canManage&&canFinancial&&<ActionForm className="form" action={adminRecordCreditPurchase}>
          <label>Şirket<select name="company_id" required defaultValue=""><option value="" disabled>Şirket seçin</option>{(companies||[]).map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
          <label>Satılan Credit<input name="credits" type="number" min="1" max="10000000" required/></label>
          <div className="grid2"><label>Tutar<input name="amount" type="number" min="0.01" step="0.01" required/></label><label>Para birimi<input name="currency" maxLength={3} defaultValue="USD" required/></label></div>
          <label>Not<textarea name="note" maxLength={1000}/></label>
          <button className="btn navy">Credit ve Geliri Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>DİĞER GELİR</span><h2>Diğer Geliri Kaydet</h2></div>
        {canManage&&canFinancial&&<ActionForm className="form" action={adminRecordOtherRevenue}>
          <label>Şirket<select name="company_id" defaultValue=""><option value="">Şirket belirtilmedi</option>{(companies||[]).map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
          <label>Gelir türü<select name="revenue_type" defaultValue="advertising"><option value="advertising">Reklam</option><option value="service">Hizmet</option><option value="partnership">Partnerlik</option><option value="other">Diğer</option><option value="refund">İade / Gelir Düzeltmesi</option></select></label>
          <div className="grid2"><label>Tutar<input name="amount" type="number" step="0.01" required/></label><label>Para birimi<input name="currency" maxLength={3} defaultValue="USD" required/></label></div>
          <p className="muted">İade kaydında tutarı negatif girin; raporlarda net geliri düşürür.</p><label>Açıklama<textarea name="note" minLength={3} maxLength={1000} required/></label>
          <button className="btn ghost">Geliri Kaydet</button>
        </ActionForm>}
      </div>
    </section>}

    {canFinancial&&<section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>ŞİRKET BAZLI</span><h2>Bu Ay Credit ve Gelir</h2></div>
      {!companyRows.length?<p className="muted">Bu ay şirket bazlı hareket yok.</p>:<div className="admin-report-table">
        <div className="admin-report-table-head"><span>Şirket</span><span>Plan</span><span>Satın Alınan</span><span>Ücretsiz/Düzeltme</span><span>Harcanan</span><span>Nominal</span><span>Gelir</span></div>
        {companyRows.map(x=>{const a=accountByCompany.get(x.id) as any;return <div className="admin-report-table-row" key={x.id}>
          <b><IdentityNameServer name={x.name} entityType="company" entityId={x.id} className="compact"/></b><span>{a?.plan_code||'—'}</span><span>{x.purchased}</span><span>{x.granted}</span><span>{x.spent}</span><span>{x.nominal}</span>
          <span>{Object.keys(x.revenue).length?Object.entries(x.revenue).map(([cur,val])=><i key={cur}>{cur} {money(val)}</i>):'—'}</span>
        </div>})}
      </div>}
    </section>}

    {canFinancial&&<section className="grid2" style={{marginTop:16}}>
      <div className="card">
        <div className="section-heading"><span>ABONELİK HAREKETLERİ</span><h2>Bu Ay Kim Abone Oldu / Plan Değiştirdi?</h2></div>
        <div className="operation-list">{(subs||[]).filter((x:any)=>x.event_type!=='baseline').slice(0,100).map((x:any)=><div className="operation-row" key={x.id}>
          <span className="operation-module">{x.event_type}</span><b><IdentityNameServer name={companyName.get(x.company_id)||x.company_id} entityType="company" entityId={x.company_id} className="compact"/></b><small>{x.plan_code} · {x.status} · {x.seats} kullanıcı</small><em>{fmtDate(x.occurred_at)}</em>
        </div>)}</div>
      </div>
      <div className="card">
        <div className="section-heading"><span>GELİR DEFTERİ</span><h2>Kimden Ne Kazanıldı?</h2></div>
        <div className="operation-list">{(revenue||[]).slice(0,100).map((x:any)=><div className="operation-row" key={x.id}>
          <span className="operation-module">{x.revenue_type}</span><b>{x.company_id?<IdentityNameServer name={companyName.get(x.company_id)||x.company_id} entityType="company" entityId={x.company_id} className="compact"/>:'Platform geneli'}</b><small>{x.description||'Gelir kaydı'}{x.credits?' · '+x.credits+' Credit':''}</small><em>{x.currency} {money(x.amount)} · {fmtDate(x.occurred_at)}</em>
        </div>)}</div>
      </div>
    </section>}
  </main>
}
