import ActionForm from '@/components/ActionForm'
import Link from 'next/link'
import {
  adminApplyCampaignToTarget,
  adminGrantCustomerCredits,
  adminSavePlatformCampaign,
  adminSetPlatformCampaignStatus
} from '@/app/actions/core'
import {requirePlatformOwner} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const statusLabel:Record<string,string>={
  draft:'Taslak',scheduled:'Planlandı',active:'Aktif',paused:'Duraklatıldı',ended:'Bitti'
}
const benefitLabel:Record<string,string>={
  subscription_discount_percent:'Abonelik İndirimi',
  subscription_fixed_price:'Sabit Paket Fiyatı',
  free_period_days:'Ücretsiz Süre',
  credit_grant:'Credit Hediyesi',
  credit_bonus_percent:'Credit Bonusu',
  action_credit_discount_percent:'İşlem Credit İndirimi'
}
const purposeLabel:Record<string,string>={
  incentive:'Teşvik',reward:'Ödüllendirme',compensation:'Hata / Hizmet Telafisi',campaign:'Kampanya',other:'Diğer'
}

export default async function CampaignIncentiveCenter(){
  const {supabase}=await requirePlatformOwner()
  const [
    {data:campaigns},
    {data:redemptions},
    {data:grants},
    {data:targets},
    {data:catalog}
  ]=await Promise.all([
    supabase.from('platform_campaigns').select('*').order('created_at',{ascending:false}),
    supabase.from('platform_campaign_redemptions').select('*').order('created_at',{ascending:false}).limit(250),
    supabase.from('platform_credit_grants').select('*').order('created_at',{ascending:false}).limit(100),
    supabase.rpc('admin_campaign_target_directory'),
    supabase.from('billing_action_catalog').select('action_code,label').eq('is_active',true).order('sort_order')
  ])

  const targetRows=(targets||[]) as any[]
  const people=targetRows.filter((x:any)=>x.target_kind==='person')
  const companies=targetRows.filter((x:any)=>x.target_kind==='company')
  const campaignRows=(campaigns||[]) as any[]
  const redemptionRows=(redemptions||[]) as any[]
  const grantRows=(grants||[]) as any[]
  const previewPairs=await Promise.all(campaignRows.map(async(c:any)=>{
    const {data}=await supabase.rpc('admin_campaign_preview',{p_campaign:c.id})
    return [c.id,(data as any[])?.[0]||null] as const
  }))
  const previewByCampaign=new Map(previewPairs)
  const activeCount=campaignRows.filter((x:any)=>x.status==='active').length
  const totalCampaignCredits=redemptionRows.reduce((s:number,x:any)=>s+Number(x.credits_granted||0),0)
  const manualCredits=grantRows.filter((x:any)=>x.purpose!=='campaign').reduce((s:number,x:any)=>s+Number(x.credits||0),0)

  const targetName=(kind:string,id:string|null)=>{
    if(!id)return '—'
    const row=targetRows.find((x:any)=>x.target_kind===kind&&x.target_id===id)
    return row?.label||id
  }

  return <main className="wrap admin-campaign-page">
    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">PLATFORM SAHİBİ · KAMPANYALAR & TEŞVİKLER</span>
        <h1>Kampanya, İndirim ve Credit Yönetimi</h1>
        <p>Abonelik indirimi, ücretsiz dönem, Credit hediyesi ve bonusu, işlem indirimi, kupon/referral kampanyaları ile bireysel müşteri veya şirkete doğrudan teşvik, ödül ve telafi Credit’i verin.</p>
      </div>
      <div className="hero-action-cluster">
        <Link className="btn ghost" href="/admin/platform-sahibi">Platform Sahibi Merkezi</Link>
      </div>
    </section>

    <section className="admin-report-kpis">
      <div><span>Aktif Kampanya</span><b>{activeCount}</b></div>
      <div><span>Toplam Kampanya</span><b>{campaignRows.length}</b></div>
      <div><span>Kampanya Credit</span><b>{totalCampaignCredits.toLocaleString('tr-TR')}</b></div>
      <div><span>Manuel Teşvik / Ödül Credit</span><b>{manualCredits.toLocaleString('tr-TR')}</b></div>
    </section>

    <section className="grid2" style={{marginTop:14}}>
      <article className="card admin-credit-grant-card">
        <div className="section-heading"><span>DOĞRUDAN CREDIT</span><h2>Müşteriye veya şirkete Credit ver</h2></div>
        <p className="muted">Teşvik, ödüllendirme, hata/hizmet telafisi veya özel durumlar için kullanın. Her işlem Credit defterine ve audit kaydına yazılır.</p>
        <ActionForm className="form" action={adminGrantCustomerCredits} confirmMessage="Seçilen müşteri/şirket cüzdanına Credit eklenecek. Devam edilsin mi?">
          <label>Alıcı
            <select name="target" required defaultValue="">
              <option value="" disabled>Alıcı seçin</option>
              <optgroup label="Kişiler">
                {people.map((x:any)=><option key={'p'+x.target_id} value={'person:'+x.target_id}>{x.label}{x.company_name?' · '+x.company_name:''}</option>)}
              </optgroup>
              <optgroup label="Şirketler">
                {companies.map((x:any)=><option key={'c'+x.target_id} value={'company:'+x.target_id}>{x.label}{x.city?' · '+x.city:''}</option>)}
              </optgroup>
            </select>
          </label>
          <div className="grid2">
            <label>Credit miktarı<input name="credits" type="number" min="1" max="10000000" step="1" required placeholder="Örn. 500"/></label>
            <label>Amaç
              <select name="purpose" defaultValue="incentive">
                <option value="incentive">Teşvik</option>
                <option value="reward">Ödüllendirme</option>
                <option value="compensation">Hata / Hizmet Telafisi</option>
                <option value="campaign">Kampanya</option>
                <option value="other">Diğer</option>
              </select>
            </label>
          </div>
          <label>Gerekçe<textarea name="reason" minLength={3} maxLength={1000} required placeholder="Neden Credit verildiğini açıkça yazın."/></label>
          <label>İlgili kampanya · isteğe bağlı
            <select name="campaign_id" defaultValue="">
              <option value="">Kampanyaya bağlı değil</option>
              {campaignRows.map((x:any)=><option key={x.id} value={x.id}>{x.name}</option>)}
            </select>
          </label>
          <button className="btn gold">Credit Ver</button>
        </ActionForm>
      </article>

      <article className="card">
        <div className="section-heading"><span>YENİ KAMPANYA</span><h2>Kampanya tanımla</h2></div>
        <ActionForm className="form" action={adminSavePlatformCampaign}>
          <input type="hidden" name="campaign_id" value=""/>
          <label>Kampanya adı<input name="name" minLength={3} maxLength={160} required placeholder="Örn. Bursa Makine Açılış Kampanyası"/></label>
          <label>Kısa açıklama<textarea name="description" maxLength={2000} placeholder="Kampanyanın amacı ve kapsamı"/></label>

          <div className="grid2">
            <label>Durum
              <select name="status" defaultValue="draft">
                <option value="draft">Taslak</option>
                <option value="scheduled">Planlandı</option>
                <option value="active">Aktif</option>
                <option value="paused">Duraklatıldı</option>
                <option value="ended">Bitti</option>
              </select>
            </label>
            <label>Hedef türü
              <select name="audience_kind" defaultValue="company">
                <option value="company">Şirket</option>
                <option value="person">Kişi</option>
              </select>
            </label>
            <label>Hedef kapsamı
              <select name="target_scope" defaultValue="all">
                <option value="all">Tümü</option>
                <option value="individual">Belirli kişi</option>
                <option value="company">Belirli şirket</option>
                <option value="sector">Sektör</option>
                <option value="city">Şehir / Bölge</option>
                <option value="coupon">Kupon kodu</option>
                <option value="referral">Partner / referral kodu</option>
              </select>
            </label>
            <label>Fayda
              <select name="benefit_kind" defaultValue="credit_grant">
                <option value="credit_grant">Credit Hediyesi</option>
                <option value="subscription_discount_percent">Abonelik % İndirimi</option>
                <option value="subscription_fixed_price">Sabit Paket Fiyatı</option>
                <option value="free_period_days">Ücretsiz Süre</option>
                <option value="credit_bonus_percent">Credit Bonusu %</option>
                <option value="action_credit_discount_percent">İşlem Credit İndirimi %</option>
              </select>
            </label>
          </div>

          <div className="grid2">
            <label>Belirli kişi
              <select name="target_user_id" defaultValue=""><option value="">Seçilmedi</option>{people.map((x:any)=><option key={x.target_id} value={x.target_id}>{x.label}</option>)}</select>
            </label>
            <label>Belirli şirket
              <select name="target_company_id" defaultValue=""><option value="">Seçilmedi</option>{companies.map((x:any)=><option key={x.target_id} value={x.target_id}>{x.label}</option>)}</select>
            </label>
            <label>Sektör<input name="target_sector" maxLength={160} placeholder="Örn. Makine"/></label>
            <label>Şehir / Bölge<input name="target_city" maxLength={120} placeholder="Örn. Bursa"/></label>
            <label>Kupon kodu<input name="coupon_code" maxLength={80} placeholder="WEONDU30"/></label>
            <label>Referral / partner kodu<input name="referral_code" maxLength={120} placeholder="ttventures"/></label>
          </div>

          <div className="grid2">
            <label>İndirim %<input name="discount_percent" type="number" min="0.01" max="100" step="0.01"/></label>
            <label>Sabit fiyat<input name="fixed_price" type="number" min="0" step="0.01"/></label>
            <label>Para birimi<input name="currency" defaultValue="USD" maxLength={3}/></label>
            <label>Credit hediyesi<input name="credit_amount" type="number" min="1" step="1"/></label>
            <label>Credit bonusu %<input name="credit_bonus_percent" type="number" min="0.01" max="1000" step="0.01"/></label>
            <label>Ücretsiz gün<input name="free_days" type="number" min="1" max="3660" step="1"/></label>
            <label>İndirim uygulanacak işlem
              <select name="action_code" defaultValue=""><option value="">Seçilmedi</option>{(catalog||[]).map((x:any)=><option key={x.action_code} value={x.action_code}>{x.label}</option>)}</select>
            </label>
          </div>

          <div className="grid2">
            <label>Başlangıç<input name="starts_at" type="datetime-local"/></label>
            <label>Bitiş<input name="ends_at" type="datetime-local"/></label>
            <label>Kişi/şirket başına kullanım<input name="per_target_limit" type="number" min="1" max="100" defaultValue="1"/></label>
            <label>Toplam kullanım sınırı<input name="total_redemption_limit" type="number" min="1" step="1"/></label>
            <label>Toplam Credit bütçesi<input name="credit_budget_limit" type="number" min="1" step="1"/></label>
          </div>
          <label className="checkline"><input name="auto_apply" type="checkbox"/> Uygun hedeflerde otomatik uygulanmaya uygun</label>
          <label>İç not<textarea name="notes" maxLength={3000}/></label>
          <button className="btn navy">Kampanyayı Kaydet</button>
        </ActionForm>
      </article>
    </section>

    <section className="card" style={{marginTop:14}}>
      <div className="section-heading"><span>KAMPANYALAR</span><h2>Aktif, planlanan ve geçmiş kampanyalar</h2></div>
      {!campaignRows.length?<div className="empty-premium"><b>Henüz kampanya yok.</b><span>İlk kampanyayı yukarıdaki formdan oluşturabilirsiniz.</span></div>:
      <div className="campaign-admin-list">
        {campaignRows.map((c:any)=>{
          const rs=redemptionRows.filter((r:any)=>r.campaign_id===c.id)
          const used=rs.reduce((s:number,r:any)=>s+Number(r.credits_granted||0),0)
          const preview=previewByCampaign.get(c.id) as any
          const target=c.target_scope==='individual'?targetName('person',c.target_user_id)
            :c.target_scope==='company'?targetName('company',c.target_company_id)
            :c.target_scope==='sector'?c.target_sector
            :c.target_scope==='city'?c.target_city
            :c.target_scope==='coupon'?'Kupon: '+c.coupon_code
            :c.target_scope==='referral'?'Partner: '+c.referral_code
            :'Tüm uygun hedefler'
          return <article key={c.id} className="campaign-admin-row">
            <div className="campaign-admin-copy">
              <div className="campaign-admin-topline"><span>{statusLabel[c.status]||c.status}</span><em>{c.audience_kind==='company'?'Şirket':'Kişi'}</em></div>
              <h3>{c.name}</h3>
              <p>{benefitLabel[c.benefit_kind]||c.benefit_kind} · {target}</p>
              <small>{c.starts_at?fmtDate(c.starts_at):'Hemen'} → {c.ends_at?fmtDate(c.ends_at):'Süresiz'} · {rs.length} kullanım · {used.toLocaleString('tr-TR')} Credit dağıtıldı</small>
              {preview&&<div className="campaign-preview-strip">
                <span><b>{Number(preview.eligible_count||0).toLocaleString('tr-TR')}</b> uygun hedef</span>
                <span><b>{Number(preview.remaining_redemptions||0).toLocaleString('tr-TR')}</b> kalan kullanım</span>
                {c.benefit_kind==='credit_grant'&&<span><b>{Number(preview.max_credit_exposure||0).toLocaleString('tr-TR')}</b> azami ek Credit</span>}
              </div>}
            </div>
            <div className="campaign-admin-controls">
              <ActionForm className="campaign-status-form" action={adminSetPlatformCampaignStatus}>
                <input type="hidden" name="campaign_id" value={c.id}/>
                <select name="status" defaultValue={c.status}>
                  <option value="draft">Taslak</option><option value="scheduled">Planlandı</option><option value="active">Aktif</option><option value="paused">Duraklat</option><option value="ended">Bitir</option>
                </select>
                <button className="btn ghost">Durumu Kaydet</button>
              </ActionForm>
              <ActionForm className="campaign-apply-form" action={adminApplyCampaignToTarget}>
                <input type="hidden" name="campaign_id" value={c.id}/>
                <select name="target" required defaultValue="">
                  <option value="" disabled>Hedefe uygula…</option>
                  {(c.audience_kind==='person'?people:companies).map((x:any)=><option key={x.target_id} value={c.audience_kind+':'+x.target_id}>{x.label}</option>)}
                </select>
                <input name="note" maxLength={1000} placeholder="İsteğe bağlı not"/>
                <button className="btn gold" disabled={c.status!=='active'}>Uygula</button>
              </ActionForm>
            </div>
          </article>
        })}
      </div>}
    </section>

    <section className="card" style={{marginTop:14}}>
      <div className="section-heading"><span>SON CREDIT HAREKETLERİ</span><h2>Teşvik, ödül ve telafi kayıtları</h2></div>
      <div className="operation-list">
        {grantRows.slice(0,30).map((g:any)=><div className="operation-row" key={g.id}>
          <span className="operation-module">{purposeLabel[g.purpose]||g.purpose}</span>
          <b><IdentityNameServer name={targetName(g.target_kind,g.target_kind==='person'?g.target_user_id:g.target_company_id)} entityType={g.target_kind==='person'?'user':'company'} entityId={g.target_kind==='person'?g.target_user_id:g.target_company_id} className="compact"/> · +{Number(g.credits).toLocaleString('tr-TR')} Credit</b>
          <small>{g.reason}</small>
          <em>{fmtDate(g.created_at)}</em>
        </div>)}
      </div>
    </section>
  </main>
}
