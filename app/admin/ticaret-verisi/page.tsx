import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import {adminUpsertCompanyTradeSignal,adminUpsertTradeDataSource} from '@/app/actions/core'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {fmtDate} from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function TradeDataAdmin(){
  const {supabase,can}=await requirePlatformAdmin('trade.view')
  const canManage=can('trade.manage')
  const [{data:companies},{data:sources},{data:signals}]=await Promise.all([
    supabase.from('companies').select('id,name,city,sector').eq('is_active',true).order('name'),
    supabase.from('trade_data_sources').select('*').order('name'),
    supabase.from('company_trade_signals')
      .select('*,companies(id,name,city,sector),trade_data_sources(name)')
      .order('observed_at',{ascending:false}).limit(250)
  ])

  return <main className={"wrap "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU DIŞ TİCARET VERİ KATMANI</span><h1>HS / GTİP ve Ticaret Sinyalleri</h1><p>Kullanıcı beyanını dış kaynak doğrulamasından ayırın. Lisanslı API, kamu kaydı, partner veya WEONDU manuel doğrulamasından gelen sinyalleri sağlayıcı, dönem, ülke ve güven düzeyiyle kaydedin.</p></div>
      <div className="hero-mini-stats"><span><b>{sources?.filter((x:any)=>x.status==='active').length||0}</b> Aktif Kaynak</span><span><b>{signals?.filter((x:any)=>x.status==='verified').length||0}</b> Doğrulanmış Sinyal</span></div>
    </section>

    <section className="grid2">
      <div className="card">
        <div className="section-heading"><span>VERİ SAĞLAYICISI</span><h2>Kaynak Tanımla</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpsertTradeDataSource}>
          <label>Kod<input name="code" required placeholder="tradeatlas_api"/></label>
          <label>Ad<input name="name" required placeholder="Lisanslı Ticaret Verisi Sağlayıcısı"/></label>
          <div className="grid2">
            <label>Kaynak tipi<select name="source_type" defaultValue="licensed_api"><option value="licensed_api">Lisanslı API</option><option value="public_registry">Kamu kaydı</option><option value="partner">Partner</option><option value="manual">Manuel</option></select></label>
            <label>Durum<select name="status" defaultValue="planned"><option value="planned">Planlandı</option><option value="active">Aktif</option><option value="paused">Duraklatıldı</option><option value="retired">Emekli</option></select></label>
          </div>
          <label>Not<textarea name="notes" maxLength={2000} placeholder="Lisans, kapsam, veri alanları, API sözleşmesi veya kullanım notu"/></label>
          <button className="btn gold">Kaynağı Kaydet</button>
        </ActionForm>}
      </div>

      <div className="card">
        <div className="section-heading"><span>DOĞRULANMIŞ SİNYAL</span><h2>Firma Ticaret Sinyali</h2></div>
        {canManage&&<ActionForm className="form" action={adminUpsertCompanyTradeSignal}>
          <label>Firma<select name="company_id" required defaultValue=""><option value="" disabled>Firma seçin</option>{(companies||[]).map((c:any)=><option key={c.id} value={c.id}>{c.name} · {c.city||'—'} · {c.sector||'—'}</option>)}</select></label>
          <div className="grid2">
            <label>Kaynak<select name="source_code" required defaultValue="weondu_manual">{(sources||[]).filter((s:any)=>['active','planned'].includes(s.status)).map((s:any)=><option key={s.code} value={s.code}>{s.name}</option>)}</select></label>
            <label>HS / GTİP<input name="hs_code" inputMode="numeric" placeholder="842139"/></label>
            <label>Yön<select name="direction" defaultValue="export"><option value="export">İhracat</option><option value="import">İthalat</option><option value="both">Her ikisi</option></select></label>
            <label>Partner ülke<input name="partner_country" placeholder="Almanya"/></label>
            <label>Sinyal türü<select name="signal_type" defaultValue="shipment_activity"><option value="shipment_activity">Sevkiyat faaliyeti</option><option value="market_presence">Pazar mevcudiyeti</option><option value="buyer_supplier_relation">Alıcı / tedarikçi ilişkisi</option><option value="customs_record">Gümrük kaydı</option><option value="registry_record">Resmî kayıt</option><option value="other">Diğer</option></select></label>
            <label>Güç (1–100)<input name="signal_strength" type="number" min="1" max="100" defaultValue="70"/></label>
            <label>Dönem başlangıcı<input name="period_start" type="date"/></label>
            <label>Dönem bitişi<input name="period_end" type="date"/></label>
            <label>Gözlem tarihi<input name="observed_at" type="datetime-local"/></label>
            <label>Geçerlilik sonu<input name="expires_at" type="datetime-local"/></label>
            <label>Durum<select name="status" defaultValue="verified"><option value="verified">Doğrulandı</option><option value="pending">Bekliyor</option><option value="expired">Süresi doldu</option><option value="rejected">Reddedildi</option></select></label>
          </div>
          <label>Kanıt özeti<textarea name="evidence_summary" required minLength={5} maxLength={2000} placeholder="Bu sinyalin hangi dış kayıt veya doğrulamayla desteklendiğini yazın."/></label>
          <label>Kaynak referansı<input name="source_reference" maxLength={500} placeholder="Harici kayıt kimliği / referans / URL tanımı"/></label>
          <button className="btn gold">Sinyali Kaydet</button>
        </ActionForm>}
      </div>
    </section>

    <section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>SİNYAL ENVANTERİ</span><h2>Doğrulanmış Dış Ticaret Kayıtları</h2></div>
      {!signals?.length&&<p className="muted">Henüz dış ticaret sinyali yok.</p>}
      <div className="operation-list">{(signals||[]).map((s:any)=><div className="operation-row" key={s.id}>
        <span className="operation-module">{s.direction}</span>
        <b><IdentityNameServer name={s.companies?.name||'Şirket'} entityType="company" entityId={s.companies?.id||s.company_id} className="compact"/> · {s.hs_code?'HS '+s.hs_code:'Genel ticaret sinyali'}</b>
        <small>{s.trade_data_sources?.name||s.source_code}{s.partner_country?' · '+s.partner_country:''} · Güç %{s.signal_strength}</small>
        <em>{s.status} · {fmtDate(s.observed_at)}</em>
      </div>)}</div>
    </section>
  </main>
}
