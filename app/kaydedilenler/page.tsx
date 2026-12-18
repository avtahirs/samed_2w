import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import MediaGallery from '@/components/MediaGallery'
import { toggleContentSave } from '@/app/actions/content'
import { requireUser } from '@/lib/auth'
import IdentityName from '@/components/IdentityName'

const labels:Record<string,string>={insight:'İş İçgörüsü',how_to:'Nasıl Yapılır',technology:'Teknoloji',career:'Kariyer',opportunity:'Fırsat',case:'Vaka / Deneyim'}

export default async function SavedContent(){
  const {supabase}=await requireUser()
  const {data,error}=await supabase.rpc('saved_content_feed',{p_limit:100})
  if(error)throw error
  const posts=(data||[]) as any[]
  const postIds=posts.map((p:any)=>p.id)
  const {data:authorMediaRows}=postIds.length
    ?await supabase.rpc('public_content_author_media',{p_posts:postIds})
    :{data:[] as any[]}
  const authorMedia=new Map<string,{url:string,kind:string}>(((authorMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.post_id,
    {url:supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl,kind:x.author_kind}
  ]))
  return <main className="wrap content-shell">
    <div className="discover-back"><Link href="/akis">← Akışa dön</Link></div>
    <div className="pagehead"><div><div className="eyebrow">WEONDU AKIŞ</div><h1>Kaydedilenler</h1><p className="muted">Daha sonra işinize yarayacak değerli içerikleri burada tutun.</p></div></div>
    {!posts.length&&<div className="card empty-premium"><b>Henüz kaydettiğiniz içerik yok.</b><span>Akışta önemli bulduğunuz gönderileri kaydedebilirsiniz.</span><Link className="btn gold" href="/akis">Akışa Git</Link></div>}
    <section className="content-feed">
      {posts.map(p=>{const media=Array.isArray(p.media)&&p.media.length?p.media:p.cover_media_path?[{path:p.cover_media_path,type:p.cover_media_type,order:0}]:[];return <article key={p.id} className="card content-post">
        <div className="content-post-head"><div><span className="content-kind">{labels[p.content_kind]||p.content_kind}</span><small>{p.author_kind==='company'?'KURUM':'PROFESYONEL'}</small></div><time>{new Intl.DateTimeFormat('tr-TR',{dateStyle:'medium'}).format(new Date(p.saved_at))}</time></div>
        <MediaGallery bucket="content-media" items={media}/><h2>{p.title}</h2><div className="content-author"><IdentityName name={p.author_name} imageUrl={authorMedia.get(p.id)?.url} kind={authorMedia.get(p.id)?.kind==='company'?'company':'person'} className="compact"/></div><p>{p.body}</p>
        <div className="content-post-actions">
          {p.related_market_post_id&&<Link className="btn gold" href={'/firsatlar/'+p.related_market_post_id}>Fırsata Git →</Link>}
          {p.related_job_id&&<Link className="btn gold" href={'/work/jobs/'+p.related_job_id}>İş İlanına Git →</Link>}
          <ActionForm action={toggleContentSave}><input type="hidden" name="post_id" value={p.id}/><button className="btn secondary">Kaydı Kaldır</button></ActionForm>
        </div>
      </article>})}
    </section>
  </main>
}
