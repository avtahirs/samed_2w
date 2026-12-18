import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import { createSavedSearch, deleteSavedSearch, setSavedSearchActive, updateSavedSearchAlertSettings } from '@/app/actions/core'
import { requireCompanyUser } from '@/lib/auth'
import { fmtDate } from '@/lib/utils'

const filterLabel:Record<string,string>={all:'Tümü',demand:'Talepler',supply:'Sunumlar',goods:'Ürün',services:'Hizmet'}
const statusLabel:Record<string,string>={active:'Aktif',paused:'Beklemede',completed:'Tamamlandı'}

export default async function SourcingHome(){
  const {supabase,profile,companyId}=await requireCompanyUser()
  const [{data:projects},{data:searches},{data:alertMatches},{data:canCreateProject}]=await Promise.all([
    companyId?supabase.rpc('my_sourcing_projects'):Promise.resolve({data:[] as any[]}),
    companyId?supabase.from('saved_searches').select('*').eq('company_id',companyId).order('created_at',{ascending:false}):Promise.resolve({data:[] as any[]}),
    companyId?supabase.from('opportunity_alert_matches')
      .select('id,match_score,reasons,created_at,notified_at,digest_delivered_at,saved_searches(name),market_posts(id,title,category,city,kind,status)')
      .eq('company_id',companyId).order('created_at',{ascending:false}).limit(30):Promise.resolve({data:[] as any[]}),
    companyId?supabase.rpc('current_company_has_permission',{p_permission:'trade.sourcing_create'}):Promise.resolve({data:false})
  ])
  return <main className="wrap">
    <RoleNav role={profile.role}/>
    <div className="pagehead">
      <div><div className="eyebrow">WEONDU SOURCING PROJECT</div><h1>Tedarik Projeleri ve Kayıtlı Aramalar</h1><p className="muted">Talebinizi sistematik aramaya dönüştürün; aday sunumları bulun, kısa listeye alın ve süreci izleyin.</p></div>
      {canCreateProject&&<Link className="btn gold" href="/firsatlar/tedarik/yeni">＋ Tedarik Projesi Oluştur</Link>}
    </div>

    <section className="card">
      <h2>Tedarik Projeleri</h2>
      {!projects?.length&&<div className="empty-premium"><b>Henüz tedarik projesi yok.</b><span>Bir talebi veya bağımsız aramayı projeye dönüştürün.</span></div>}
      {!!projects?.length&&<table className="table"><thead><tr><th>Proje</th><th>Aranan</th><th>Şehir</th><th>Durum</th><th>Tarih</th></tr></thead><tbody>
        {projects.map((p:any)=><tr key={p.id}>
          <td><Link href={'/firsatlar/tedarik/'+p.id}><b>{p.name}</b></Link></td>
          <td>{p.target_kind==='goods_supply'?'Ürün / Tedarikçi':'Hizmet Sunan'}{p.category?' · '+p.category:''}</td>
          <td>{p.city||'Tümü'}</td><td><StatusBadge status={p.status}/></td><td><div className="project-access-badges">{p.can_edit&&<span>Düzenleme</span>}{p.can_shortlist&&<span>Kısa Liste</span>}{p.can_decide&&<span>Karar</span>}{p.can_manage_access&&<span>Yetki Yönetimi</span>}</div><small>{fmtDate(p.created_at)}</small></td>
        </tr>)}
      </tbody></table>}
    </section>

    <section className="grid2" style={{marginTop:18}}>
      <div className="card">
        <h2>Aramayı Kaydet</h2>
        <p className="muted">Aramanızı kaydedin; WEONDU yeni Ticaret kayıtlarını otomatik karşılaştırıp açıklanabilir eşleşme alarmı üretsin.</p>
        <ActionForm className="form" action={createSavedSearch}>
          <label>Arama adı<input name="name" required placeholder="Bursa CNC tedarikçileri"/></label>
          <label>Arama kelimesi<input name="query" placeholder="CNC, ambalaj, lojistik..."/></label>
          <label>Kategori<input name="category" placeholder="Örn. CNC İşleme, Endüstriyel Ambalaj"/></label>
          <label>Şehir<input name="city" placeholder="Boşsa tüm şehirler"/></label>
          <label>HS / GTİP kodu<input name="hs_code" inputMode="numeric" placeholder="Örn. 842139"/></label>
          <label>Tür<select name="filter_type" defaultValue="all">
            <option value="all">Tümü</option><option value="demand">Talepler</option><option value="supply">Sunumlar</option>
            <option value="goods">Ürün</option><option value="services">Hizmet</option>
          </select></label>
          <div className="grid2">
            <label>Alarm sıklığı<select name="alert_frequency" defaultValue="instant"><option value="instant">Anında</option><option value="daily">Günlük özet</option><option value="weekly">Haftalık özet</option></select></label>
            <label>Minimum eşleşme puanı<input name="min_match_score" type="number" min="40" max="95" defaultValue="60"/></label>
          </div>
          <button className="btn navy">Aramayı ve Alarmı Kaydet</button>
        </ActionForm>
      </div>
      <div className="card">
        <h2>Kayıtlı Aramalar</h2>
        {!searches?.length&&<p className="muted">Henüz kayıtlı arama yok.</p>}
        {!!searches?.length&&<div className="operation-list">{searches.map((s:any)=><div className="operation-row" key={s.id}>
          <span className="operation-module">{filterLabel[s.filter_type]||s.filter_type}</span>
          <b><Link href={'/kesfet?q='+encodeURIComponent(s.query_text||'')+'&type='+encodeURIComponent(s.filter_type)}>{s.name}</Link></b>
          <small>{s.query_text||'Filtre bazlı arama'}{s.category?' · '+s.category:''}{s.city?' · '+s.city:''}{s.hs_code?' · HS/GTİP '+s.hs_code:''} · {s.is_active?'Aktif':'Pasif'} · {s.alert_frequency==='instant'?'Anında':s.alert_frequency==='daily'?'Günlük':'Haftalık'} · ≥%{s.min_match_score}</small>
          <div className="actions">
            <ActionForm className="saved-search-alert-settings" action={updateSavedSearchAlertSettings}>
              <input type="hidden" name="search_id" value={s.id}/>
              <select name="alert_frequency" defaultValue={s.alert_frequency}><option value="instant">Anında</option><option value="daily">Günlük</option><option value="weekly">Haftalık</option></select>
              <input name="min_match_score" type="number" min="40" max="95" defaultValue={s.min_match_score}/>
              <button className="btn tertiary">Alarmı Güncelle</button>
            </ActionForm>
            <ActionForm action={setSavedSearchActive}><input type="hidden" name="search_id" value={s.id}/><input type="hidden" name="active" value={String(!s.is_active)}/><button className="btn secondary">{s.is_active?'Pasife Al':'Aktifleştir'}</button></ActionForm>
            <ActionForm action={deleteSavedSearch}><input type="hidden" name="search_id" value={s.id}/><button className="btn danger">Sil</button></ActionForm>
          </div>
        </div>)}</div>}
      </div>
    </section>

    <section className="card opportunity-alert-feed" style={{marginTop:18}}>
      <div className="section-heading"><span>AKILLI FIRSAT ALARMI</span><h2>Son Eşleşmeler</h2></div>
      {!alertMatches?.length&&<div className="empty-premium"><b>Henüz alarm eşleşmesi yok.</b><span>Yeni Ticaret kayıtları aktif kayıtlı aramalarınızla karşılaştırıldığında burada görünecek.</span></div>}
      {!!alertMatches?.length&&<div className="opportunity-alert-list">{alertMatches.map((m:any)=>{
        const post=Array.isArray(m.market_posts)?m.market_posts[0]:m.market_posts
        const search=Array.isArray(m.saved_searches)?m.saved_searches[0]:m.saved_searches
        const reasons=Array.isArray(m.reasons)?m.reasons:[]
        return <Link key={m.id} href={post?.id?'/firsatlar/'+post.id:'/firsatlar/tedarik'} className="opportunity-alert-row">
          <div className="opportunity-alert-score"><strong>%{m.match_score}</strong><span>Eşleşme</span></div>
          <div><small>{search?.name||'Kayıtlı arama'}</small><b>{post?.title||'Fırsat'}</b><p>{post?.category||'—'}{post?.city?' · '+post.city:''}</p><div className="alert-reasons">{reasons.slice(0,4).map((r:any,i:number)=><span key={i}>{r.label||r.code}</span>)}</div></div>
          <em>{m.notified_at?'Bildirildi':m.digest_delivered_at?'Özete girdi':'Bekliyor'}</em>
        </Link>
      })}</div>}
    </section>
  </main>
}
