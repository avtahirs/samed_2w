import Link from 'next/link'
import { notFound } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'

const kindLabel:Record<string,string>={goods_demand:'Mal Talebi',goods_supply:'Mal Sunumu',service_demand:'Hizmet Talebi',service_supply:'Hizmet Sunumu'}

export default async function DirectoryPage({level,slug}:{level:'sector'|'category'|'product',slug:string}){
  const supabase=await createClient()
  let entity:any=null
  let sector:any=null
  let category:any=null
  let children:any[]=[]

  if(level==='sector'){
    const {data}=await supabase.from('business_sectors').select('*').eq('slug',slug).eq('is_active',true).maybeSingle()
    entity=data
    if(entity){
      const {data:c}=await supabase.from('business_categories').select('*').eq('sector_id',entity.id).eq('is_active',true).order('sort_order')
      children=c||[]
    }
  }else if(level==='category'){
    const {data}=await supabase.from('business_categories').select('*,business_sectors(*)').eq('slug',slug).eq('is_active',true).maybeSingle()
    entity=data
    sector=(data as any)?.business_sectors
    if(entity){
      const {data:p}=await supabase.from('business_products').select('*').eq('category_id',entity.id).eq('is_active',true).order('sort_order')
      children=p||[]
    }
  }else{
    const {data}=await supabase.from('business_products').select('*,business_categories(*,business_sectors(*))').eq('slug',slug).eq('is_active',true).maybeSingle()
    entity=data
    category=(data as any)?.business_categories
    sector=category?.business_sectors
  }
  if(!entity)notFound()

  const [{data:feed},{data:capabilityCount}]=await Promise.all([
    supabase.rpc('directory_market_feed',{p_level:level,p_slug:slug,p_limit:60}),
    supabase.rpc('directory_capability_count',{p_level:level,p_slug:slug})
  ])
  const rows=(feed||[]) as any[]
  const title=entity.name
  const back=level==='sector'?'/sektorler':level==='category'?'/sektorler/'+sector?.slug:'/kategori/'+category?.slug

  return <main className="wrap discover-page">
    <div className="discover-back"><Link href={back}>← Geri dön</Link></div>
    <section className="platform-hero">
      <div><span className="platform-kicker">WEONDU SEÇİLMİŞ DİKEY</span><h1>{title}</h1><p>{entity.description}</p></div>
      <div className="hero-mini-stats"><span><b>{rows.length}</b> Aktif fırsat</span><span><b>{capabilityCount||0}</b> Açık kabiliyet profili</span></div>
    </section>

    {!!children.length&&<section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>{level==='sector'?'KATEGORİLER':'ÜRÜNLER'}</span><h2>{level==='sector'?'Alt Kategoriler':'Ürün / Çözüm Sayfaları'}</h2></div>
      <div className="grid">{children.map((x:any)=><Link className="card opportunity-choice" key={x.id} href={level==='sector'?'/kategori/'+x.slug:'/urun/'+x.slug}><b>{x.name}</b><p className="muted">{x.description}</p></Link>)}</div>
    </section>}

    <section className="card" style={{marginTop:18}}>
      <div className="section-heading inline"><div><span>CANLI PAZAR</span><h2>Aktif Talep ve Sunumlar</h2></div><Link href={'/kesfet?q='+encodeURIComponent(title)}>Keşfet'te ara →</Link></div>
      {!rows.length&&<div className="empty-premium"><b>Bu başlıkta henüz aktif fırsat yok.</b><span>İlk talepler ve sunumlar yayınlandığında burada otomatik görünecek.</span></div>}
      {!!rows.length&&<div className="operation-list">{rows.map((r:any)=><Link className="operation-row" key={r.id} href={'/firsatlar/'+r.id}>
        <span className="operation-module">{kindLabel[r.kind]||r.kind}</span><b>{r.title}</b><small>{r.category} · {r.city}{r.quantity!=null?' · '+r.quantity+' '+(r.unit||''):''}</small><em>İncele →</em>
      </Link>)}</div>}
    </section>

    <section className="card" style={{marginTop:18}}>
      <div className="eyebrow">WEONDU Dikey Mantığı</div>
      <h3>Statik katalog değil; talep, sunum ve kabiliyet verisiyle yaşayan pazar sayfası.</h3>
      <p className="muted">Bu sayfalar yalnız sınıflandırma yapmaz. Aktif fırsatları ve sourcing'e açık kabiliyetleri aynı bağlamda toplar; işlem yine Talep Merkezi, teklif karşılaştırma ve İşlem Odası üzerinden ilerler.</p>
    </section>
  </main>
}
