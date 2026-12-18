import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import { toggleContentSave, toggleContentLike } from '@/app/actions/content'
import { createClient } from '@/lib/supabase/server'
import SponsoredPlacement from '@/components/SponsoredPlacement'
import IdentityName from '@/components/IdentityName'

const labels:Record<string,string>={
  insight:'İş İçgörüsü',how_to:'Nasıl Yapılır',technology:'Teknoloji',
  career:'Kariyer',opportunity:'Fırsat',case:'Vaka / Deneyim'
}
const modeLabel:Record<string,string>={
  for_you:'Sana Özel',following:'Takip Ettiklerin',sector:'Sektörüm',popular:'Popüler',video:'Video'
}

type EngagementRow={
  post_id:string
  like_count:number
  comment_count:number
  share_count:number
  liked_by_me:boolean
}

function firstMedia(p:any){
  const media=Array.isArray(p.media)?p.media:[]
  if(media.length)return media[0]
  if(p.cover_media_path)return {path:p.cover_media_path,type:p.cover_media_type,order:0}
  return null
}

export default async function Akis({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const q=await searchParams
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  let role:string|null=null
  let saved=new Set<string>()
  if(user){
    const [{data:p},{data:s}]=await Promise.all([
      supabase.from('profiles').select('role').eq('id',user.id).maybeSingle(),
      supabase.from('content_saves').select('post_id').eq('user_id',user.id)
    ])
    role=p?.role||null
    saved=new Set((s||[]).map((x:any)=>x.post_id))
  }

  const mode=['for_you','following','sector','popular','video'].includes(String(q.mode))?String(q.mode):'for_you'
  const kind=(q.kind||'').trim()
  const term=(q.q||'').trim()
  const {data,error}=await supabase.rpc('public_content_explore_feed',{
    p_limit:72,p_mode:mode,p_kind:kind||null,p_query:term||null
  })
  const posts=(data||[]) as any[]
  const postIds=posts.map((p:any)=>p.id)
  const [{data:engagementRows},{data:authorMediaRows}]=postIds.length
    ?await Promise.all([
      supabase.rpc('public_content_engagement',{p_posts:postIds}),
      supabase.rpc('public_content_author_media',{p_posts:postIds})
    ])
    :[{data:[] as any[]},{data:[] as any[]}]
  const engagement=new Map<string,EngagementRow>(
    ((engagementRows||[]) as EngagementRow[]).map((e)=>[e.post_id,e])
  )
  const authorMedia=new Map<string,string>(
    ((authorMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
      x.post_id,
      supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
    ])
  )

  const publicUrl=(path:string)=>{
    if(path.startsWith('/')||/^https?:\/\//i.test(path))return path
    return supabase.storage.from('content-media').getPublicUrl(path).data.publicUrl
  }

  return <main className="wrap content-explore-shell">
    <section className="content-explore-head">
      <div>
        <span className="platform-kicker">WEONDU AKIŞ</span>
        <h1>İş dünyasında neler oluyor?</h1>
        <p>İçerik, bilgi, deneyim ve görünürlük burada yaşar. Ticari karar ve işlem ise Keşfet, Ticaret ve İşlemler alanlarında devam eder.</p>
      </div>
      <div className="content-explore-actions">
        {user&&role!=='admin'&&<Link className="btn gold" href="/akis/yeni">＋ Gönderi Oluştur</Link>}
        {user&&<Link className="btn secondary" href="/gonderilerim">Gönderilerim</Link>}
        {user&&<Link className="btn secondary" href="/kaydedilenler">Kaydedilenler</Link>}
        {!user&&<Link className="btn gold" href="/auth/signup">WEONDU'ya Katıl</Link>}
      </div>
    </section>

    <form className="content-explore-search" method="get">
      <input type="hidden" name="mode" value={mode}/>
      <span>⌕</span>
      <input name="q" defaultValue={term} placeholder="Konu, şirket, profesyonel veya anahtar kelime ara"/>
      <select name="kind" defaultValue={kind}>
        <option value="">Tüm İçerikler</option>
        <option value="insight">İş İçgörüsü</option>
        <option value="how_to">Nasıl Yapılır</option>
        <option value="technology">Teknoloji</option>
        <option value="career">Kariyer</option>
        <option value="opportunity">Fırsat</option>
        <option value="case">Vaka / Deneyim</option>
      </select>
      <button className="btn navy">Ara</button>
    </form>

    <nav className="content-explore-tabs" aria-label="Akış filtreleri">
      {Object.entries(modeLabel).map(([key,label])=><Link key={key} className={mode===key?'active':''} href={'/akis?mode='+key+(term?'&q='+encodeURIComponent(term):'')+(kind?'&kind='+encodeURIComponent(kind):'')}>{label}</Link>)}
    </nav>

    <SponsoredPlacement surface="feed" query={term||undefined} maxSlots={2} organicCount={posts.length}/>

    {error&&<div className="error">Akış şu anda yüklenemedi. Lütfen daha sonra yeniden deneyin.</div>}
    {!error&&!posts.length&&<div className="card empty-premium"><b>Bu görünümde henüz içerik yok.</b><span>Farklı bir filtre seçebilir veya ilk nitelikli gönderiyi oluşturabilirsiniz.</span></div>}

    <section className="content-explore-grid">
      {posts.map((p:any,i:number)=>{
        const media=firstMedia(p)
        const mediaUrl=media?.path?publicUrl(media.path):null
        const tileClass='content-explore-tile kind-'+p.content_kind+' '+(i===0?'feature ':'')+(media?.type==='video'?'video ':'')+(mediaUrl?'has-media':'no-media')
        return <article key={p.id} className={tileClass}>
          <Link href={'/akis/'+p.id} className="content-explore-cover" aria-label={p.title}>
            {mediaUrl&&media.type==='image'&&<img src={mediaUrl} alt="" loading={i<8?'eager':'lazy'}/>}
            {mediaUrl&&media.type==='video'&&<video src={mediaUrl} muted playsInline preload="metadata"/>}
            {!mediaUrl&&<div className="content-explore-fallback"><span>{p.author_kind==='company'?'▦':'◉'}</span><small>{labels[p.content_kind]||p.content_kind}</small></div>}
            <div className="content-explore-shade"/>
            {media?.type==='video'&&<div className="content-explore-play">▶</div>}
            <div className="content-explore-copy">
              <div className="content-explore-meta"><span>{labels[p.content_kind]||p.content_kind}</span>{p.author_sector&&<em>{p.author_sector}</em>}</div>
              <h2>{p.title}</h2>
              <p><IdentityName name={p.author_name} imageUrl={authorMedia.get(p.id)} kind={p.author_kind==='company'?'company':'person'} className="compact"/></p>
              <div className="content-explore-foot">
                <span>{engagement.get(p.id)?.like_count||0} beğeni · {engagement.get(p.id)?.comment_count||0} yorum · {p.save_count||0} kayıt</span>
                {(p.related_market_post_id||p.related_job_id)&&<b>İlgili fırsat ↗</b>}
              </div>
            </div>
          </Link>
          {user&&<div className="content-explore-quick-actions">
            <ActionForm action={toggleContentLike} showFeedback={false}><input type="hidden" name="post_id" value={p.id}/><button aria-label={engagement.get(p.id)?.liked_by_me?'Beğeniyi kaldır':'Beğen'} title={engagement.get(p.id)?.liked_by_me?'Beğeniyi kaldır':'Beğen'}>{engagement.get(p.id)?.liked_by_me?'♥':'♡'}</button></ActionForm>
            <Link href={'/akis/'+p.id+'#yorumlar'} aria-label="Yorum yap" title="Yorum">◌</Link>
            <ActionForm action={toggleContentSave} showFeedback={false}><input type="hidden" name="post_id" value={p.id}/><button aria-label={saved.has(p.id)?'Kaydı kaldır':'Kaydet'} title={saved.has(p.id)?'Kaydı kaldır':'Kaydet'}>{saved.has(p.id)?'★':'☆'}</button></ActionForm>
            <Link href={'/akis/'+p.id+'#gonder'} aria-label="Gönder" title="Gönder">↗</Link>
          </div>}
        </article>
      })}
    </section>
  </main>
}
