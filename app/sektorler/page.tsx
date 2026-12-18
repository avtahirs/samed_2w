import Link from 'next/link'
import { createClient } from '@/lib/supabase/server'

export default async function Sectors(){
  const supabase=await createClient()
  const {data:sectors}=await supabase.from('business_sectors').select('*').eq('is_active',true).order('sort_order')
  return <main className="wrap">
    <section className="platform-hero"><div><span className="platform-kicker">WEONDU BUSINESS DİKEYLERİ</span><h1>Sektör, kategori ve ürün keşfi</h1><p>WEONDU Faz 1 için seçilmiş dikeylerden başlayın; aktif talep, sunum ve kabiliyet sinyallerini aynı bağlamda görün.</p></div></section>
    <section className="grid" style={{marginTop:18}}>{(sectors||[]).map((s:any)=><Link className="card opportunity-choice" key={s.id} href={'/sektorler/'+s.slug}><div className="eyebrow">SEKTÖR</div><h2>{s.name}</h2><p className="muted">{s.description}</p><b>İncele →</b></Link>)}</section>
  </main>
}
