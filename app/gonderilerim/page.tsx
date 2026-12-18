import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import MediaGallery from '@/components/MediaGallery'
import { withdrawContentPost } from '@/app/actions/content'
import { requireUser } from '@/lib/auth'

const labels:Record<string,string>={insight:'İş İçgörüsü',how_to:'Nasıl Yapılır',technology:'Teknoloji',career:'Kariyer',opportunity:'Fırsat',case:'Vaka / Deneyim'}
const statusLabel:Record<string,string>={published:'Yayında',withdrawn:'Geri Çekildi'}

export default async function MyContentPosts(){
  const {supabase,user}=await requireUser()
  const {data,error}=await supabase.from('content_posts').select('*,content_post_media(storage_path,media_type,sort_order)').eq('author_user_id',user.id).order('created_at',{ascending:false})
  if(error)throw error
  const posts=(data||[]) as any[]

  return <main className="wrap content-shell">
    <div className="discover-back"><Link href="/akis">← Akışa dön</Link></div>
    <div className="pagehead">
      <div><div className="eyebrow">WEONDU AKIŞ</div><h1>Gönderilerim</h1><p className="muted">Yayınladığınız iş odaklı içerikleri ve bağlı fırsatları yönetin.</p></div>
      <Link className="btn gold" href="/akis/yeni">＋ Yeni Gönderi</Link>
    </div>

    {!posts.length&&<div className="card empty-premium"><b>Henüz gönderiniz yok.</b><span>İlk içerikle bilgi veya deneyiminizi iş fırsatına dönüştürmeye başlayın.</span><Link className="btn gold" href="/akis/yeni">Gönderi Oluştur</Link></div>}

    <section className="content-feed">
      {posts.map(p=>{const media=(p.content_post_media||[]).map((m:any)=>({path:m.storage_path,type:m.media_type,order:m.sort_order}));return <article key={p.id} className="card content-post">
        <div className="content-post-head">
          <div><span className="content-kind">{labels[p.content_kind]||p.content_kind}</span><small>{statusLabel[p.status]||p.status}</small></div>
          <time>{new Intl.DateTimeFormat('tr-TR',{dateStyle:'medium'}).format(new Date(p.created_at))}</time>
        </div>
        <MediaGallery bucket="content-media" items={media}/>
        <h2>{p.title}</h2>
        <p>{p.body}</p>
        <div className="content-post-actions">
          {p.related_market_post_id&&<Link className="btn gold" href={'/firsatlar/'+p.related_market_post_id}>Bağlı Fırsat →</Link>}
          {p.related_job_id&&<Link className="btn gold" href={'/work/jobs/'+p.related_job_id}>Bağlı İş İlanı →</Link>}
          {p.status==='published'&&<ActionForm action={withdrawContentPost} confirmMessage="Bu gönderiyi geri çekmek istediğinizden emin misiniz?"><input type="hidden" name="post_id" value={p.id}/><button className="btn danger">Gönderiyi Geri Çek</button></ActionForm>}
        </div>
      </article>})}
    </section>
  </main>
}
