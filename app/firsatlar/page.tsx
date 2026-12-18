import Link from 'next/link'
import RoleNav from '@/components/RoleNav'
import { requireCompanyUser } from '@/lib/auth'
import { fmtDate } from '@/lib/utils'
import { statusLabel as commonStatusLabel } from '@/lib/ui-labels'
import IdentityNameServer from '@/components/IdentityNameServer'

const kindLabel:Record<string,string>={goods_demand:'Ürün Talebi',goods_supply:'Ürün Sunumu',service_demand:'Hizmet Talebi',service_supply:'Hizmet Sunumu'}
const statusLabel:Record<string,string>={active:'Aktif',matched:'Eşleşti',completed:'Tamamlandı',withdrawn:'Geri Çekildi',suspended:'Askıda'}

export default async function Firsatlar(){
  const {supabase,profile,companyId}=await requireCompanyUser()
  const {data:company}=companyId
    ?await supabase.from('companies').select('name').eq('id',companyId).maybeSingle()
    :{data:null as any}
  const [{data:mine},{data:responses},{data:projects}]=await Promise.all([
    companyId?supabase.from('market_posts').select('*').eq('company_id',companyId).order('created_at',{ascending:false}):Promise.resolve({data:[] as any[]}),
    companyId?supabase.from('market_responses').select('*,market_posts(title,kind,status,city)').eq('company_id',companyId).order('created_at',{ascending:false}):Promise.resolve({data:[] as any[]}),
    companyId?supabase.from('sourcing_projects').select('id,name,target_kind,category,city,status').eq('company_id',companyId).order('created_at',{ascending:false}).limit(4):Promise.resolve({data:[] as any[]})
  ])

  const records=mine||[]
  const lastDemand=records.find((p:any)=>['goods_demand','service_demand'].includes(p.kind))||null
  const activeCount=records.filter((p:any)=>p.status==='active').length
  const matchedCount=records.filter((p:any)=>['matched','completed'].includes(p.status)).length

  return <main className="wrap demand-center">
    <RoleNav role={profile.role}/>

    <section className="demand-hero">
      <div>
        <div className="eyebrow">WEONDU BUSINESS</div>
        <h1>TİCARET <span>MERKEZİ</span></h1>
        <p>Talep ve sunumlarınızı yönetin, tedarik adaylarını kısa listeleyin, teklifleri karşılaştırın ve kabul kararına kadar olan ticari süreci aynı merkezde yürütün.</p>
        <div className="actions">
          <Link className="btn gold" href="/firsatlar/yeni?kind=goods_demand">＋ Ürün Talebi Aç</Link>
          <Link className="btn ghost" href="/firsatlar/yeni?kind=service_demand">Hizmet Talebi Aç</Link>
          <Link className="btn ghost" href="/firsatlar/tedarik">Tedarik Projeleri</Link>
          <Link className="btn ghost" href="/teklifler">Tekliflerim</Link>
        </div>
      </div>
      <div className="demand-network"><b>WEONDU</b><span>Talep / Sunum → Eşleşme → Teklif / BAFO → Kabul → İşlem</span></div>
    </section>

    <section className="demand-kpis">
      <div><span>Aktif Kayıt</span><strong>{activeCount}</strong><small>Yanıt bekleyen kayıtlar</small></div>
      <div><span>Eşleşen / Tamamlanan</span><strong>{matchedCount}</strong><small>İlerleyen fırsatlar</small></div>
      <div><span>Verdiğiniz Yanıt</span><strong>{responses?.length||0}</strong><small>Diğer fırsatlara teklifleriniz</small></div>
      <div><span>Tedarik Projesi</span><strong>{projects?.length||0}</strong><small>Kısa liste ve sourcing</small></div>
    </section>

    <section className="trade-lanes" aria-label="Ticaret işlem türleri">
      <Link href="/firsatlar/yeni?kind=goods_demand" className="trade-lane primary"><span>01</span><b>Ürün / Tedarik</b><small>Talep, sunum, sourcing, teklif ve BAFO</small></Link>
      <Link href="/firsatlar/yeni?kind=service_demand" className="trade-lane"><span>02</span><b>Hizmet</b><small>Kurumsal ve profesyonel hizmet talep / sunumları</small></Link>
      <Link href="/firsatlar/yeni?kind=service_demand&category=Teknik%20Bakım" className="trade-lane"><span>03</span><b>Teknik Bakım</b><small>Bakım, onarım ve teknik destek ihtiyacını ticaret talebi olarak açın</small></Link>
      <Link href="/firsatlar/yeni?kind=service_demand&category=Kiralama" className="trade-lane"><span>04</span><b>Kiralama</b><small>Ekipman ve geçici kullanım ihtiyacını Ticaret içinde yönetin</small></Link>
      <Link href="/firsatlar/yeni?kind=goods_supply&category=Devir%20ve%20Tasfiye" className="trade-lane"><span>05</span><b>Devir & Tasfiye</b><small>Makine, ekipman ve fazla stok sunumlarını Ticaret içinde yönetin</small></Link>
      <Link href="/teklifler" className="trade-lane"><span>06</span><b>Teklifler</b><small>Verdiğiniz ve yönettiğiniz ticari karşılıklar</small></Link>
    </section>

    <section className="demand-columns">
      <article className="demand-panel">
        <header><i>01</i><div><b>TALEP VE SUNUM</b><small>Ticari ihtiyacınızı veya kapasitenizi doğru formatta yayınlayın.</small></div></header>
        <div className="demand-visual"><strong>Ne arıyorsunuz?</strong><span>Ürün, kapasite veya hizmet ihtiyacınızı yapılandırılmış kayıt olarak paylaşın.</span></div>
        <div className="demand-two">
          <Link href="/firsatlar/yeni?kind=goods_demand"><b>Ürün Arıyorum</b><span>Satın alma / tedarik talebi</span></Link>
          <Link href="/firsatlar/yeni?kind=service_demand"><b>Hizmet Arıyorum</b><span>Uzmanlık / kurumsal hizmet</span></Link>
        </div>
        <div className="actions"><Link className="demand-cta primary" href="/firsatlar/yeni?kind=goods_demand">Talep Oluştur →</Link><Link className="demand-cta secondary" href="/firsatlar/yeni?kind=goods_supply">Sunum Oluştur →</Link></div>
      </article>

      <article className="demand-panel">
        <header><i>02</i><div><b>YAPILANDIRILMIŞ TALEP</b><small>Son talebinizin temel kriterleri.</small></div></header>
        {lastDemand?<div className="demand-specs">
          <div><span>Tür</span><b>{kindLabel[lastDemand.kind]}</b></div>
          <div><span>Kategori</span><b>{lastDemand.category}</b></div>
          <div><span>Başlık</span><b>{lastDemand.title}</b></div>
          <div><span>Miktar</span><b>{lastDemand.quantity!=null?lastDemand.quantity+' '+(lastDemand.unit||''):'Belirtilmedi'}</b></div>
          <div><span>Lokasyon</span><b>{lastDemand.city}</b></div>
          <div><span>Durum</span><b>{statusLabel[lastDemand.status]||lastDemand.status}</b></div>
        </div>:<div className="demand-empty"><b>Henüz talebiniz yok.</b><span>İlk talebi açtığınızda kriterleri burada göreceksiniz.</span></div>}
        <Link className="demand-cta primary" href={lastDemand?'/firsatlar/'+lastDemand.id:'/firsatlar/yeni?kind=goods_demand'}>{lastDemand?'Talebi İncele':'Talep Oluştur'} →</Link>
      </article>

      <article className="demand-panel">
        <header><i>03</i><div><b>TEDARİKÇİ BULMA MOTORU</b><small>Aramayı projeye dönüştürün, adayları kısa listeleyin.</small></div></header>
        <div className="demand-projects">
          {projects?.length?projects.map((p:any)=><Link key={p.id} href={'/firsatlar/tedarik/'+p.id}><span className="demand-avatar">{p.target_kind==='goods_supply'?'Ü':'H'}</span><span><b>{p.name}</b><small>{p.category||'Kategori yok'} · {p.city||'Tüm lokasyonlar'}</small></span><em>{commonStatusLabel(p.status)}</em></Link>):<div className="demand-empty"><b>Henüz sourcing projesi yok.</b><span>Bir talebi sistematik tedarikçi aramasına dönüştürün.</span></div>}
        </div>
        <Link className="demand-cta primary" href="/firsatlar/tedarik">Tedarik Projelerini Aç →</Link>
      </article>
    </section>

    <section className="demand-process">
      <div><i>1</i><b>Talebi Paylaş</b><span>İhtiyacı girin</span></div>
      <div><i>2</i><b>Yapılandır</b><span>Kriterleri netleştirin</span></div>
      <div><i>3</i><b>Adayları Bul</b><span>Uygun tarafları keşfedin</span></div>
      <div><i>4</i><b>Karşılaştır</b><span>Teklifleri kıyaslayın</span></div>
      <div><i>5</i><b>İşleme Geç</b><span>İşlem Odası'nda ilerleyin</span></div>
    </section>

    <section className="demand-valuebar">
      <div><b>◎ Küresel Ağ</b><span>Tek hesap, geniş fırsat havuzu</span></div>
      <div><b>✓ Doğrulama</b><span>Güven sinyalleri ve kayıt izi</span></div>
      <div><b>⌁ Açıklanabilir Eşleşme</b><span>Neden eşleştiğini görün</span></div>
      <div><b>▣ Ortak İşlem Çekirdeği</b><span>Tekliften sonuca aynı akış</span></div>
    </section>

    <section className="card demand-records">
      <div className="section-heading inline"><div><span>ŞİRKET KAYITLARI</span><h2><IdentityNameServer name={company?.name||'İşletmeniz'} entityType="company" entityId={companyId} className="compact"/> — Talep ve Sunumlar</h2></div><Link href="/firsatlar/yeni?kind=goods_supply">＋ Sunum Oluştur</Link></div>
      {!records.length&&<div className="empty-premium"><b>Henüz kayıt yok.</b><span>İlk talebinizi veya sunumunuzu oluşturarak başlayın.</span></div>}
      {!!records.length&&<div className="operation-list">{records.slice(0,8).map((p:any)=><Link key={p.id} className="operation-row" href={'/firsatlar/'+p.id}><span className="operation-module">{kindLabel[p.kind]||p.kind}</span><b>{p.title}</b><small>{p.city} · {fmtDate(p.created_at)}</small><em>{statusLabel[p.status]||p.status} →</em></Link>)}</div>}
    </section>
  </main>
}
