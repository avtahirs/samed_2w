import Link from 'next/link'
import {notFound} from 'next/navigation'
import ActionForm from '@/components/ActionForm'
import MediaGallery from '@/components/MediaGallery'
import {toggleContentSave,toggleContentFollow,toggleContentLike,createContentComment,updateContentComment,deleteContentComment,sendContentPost,reportContentPost} from '@/app/actions/content'
import {createClient} from '@/lib/supabase/server'
import ContentShareButton from '@/components/ContentShareButton'
import IdentityName from '@/components/IdentityName'

const labels:Record<string,string>={
  insight:'İş İçgörüsü',how_to:'Nasıl Yapılır',technology:'Teknoloji',
  career:'Kariyer',opportunity:'Fırsat',case:'Vaka / Deneyim'
}

export default async function AkisDetay({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  const [{data:rows},{data:saves},{data:engagementRows},{data:comments},{data:recipients},{data:authorMediaRows}]=await Promise.all([
    supabase.rpc('public_content_post_detail',{p_post:id}),
    user?supabase.from('content_saves').select('post_id').eq('user_id',user.id).eq('post_id',id):Promise.resolve({data:[] as any[]}),
    supabase.rpc('public_content_engagement',{p_posts:[id]}),
    supabase.rpc('public_content_comments',{p_post:id,p_limit:100}),
    user?supabase.rpc('content_share_recipients'):Promise.resolve({data:[] as any[]}),
    supabase.rpc('public_content_author_media',{p_posts:[id]})
  ])
  const post=(rows as any[])?.[0]
  if(!post)notFound()
  const saved=!!saves?.length
  const engagement=(engagementRows as any[])?.[0]||{}
  const media=Array.isArray(post.media)?post.media:[]
  const commentRows=(comments||[]) as any[]
  const recipientRows=(recipients||[]) as any[]
  const authorMedia=(authorMediaRows as any[])?.[0]
  const authorImageUrl=authorMedia?.image_path?supabase.storage.from('profile-media').getPublicUrl(authorMedia.image_path).data.publicUrl:null
  const commentUserIds=[...new Set(commentRows.map(x=>x.user_id).filter(Boolean))]
  const {data:commentMediaRows}=commentUserIds.length
    ?await supabase.rpc('public_identity_media_batch',{p_user_ids:commentUserIds,p_company_ids:[]})
    :{data:[] as any[]}
  const commentMedia=new Map<string,string>(
    ((commentMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
      x.entity_id,
      supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
    ])
  )

  return <main className="wrap content-detail-shell">
    <div className="discover-back"><Link href="/akis">← Akışa dön</Link></div>

    <article className="content-detail-card">
      <div className="content-detail-media">
        <MediaGallery bucket="content-media" items={media} className="content-detail-gallery"/>
      </div>

      <div className="content-detail-copy">
        <div className="content-detail-topline">
          <span>{labels[post.content_kind]||post.content_kind}</span>
          <time>{new Intl.DateTimeFormat('tr-TR',{dateStyle:'medium'}).format(new Date(post.published_at))}</time>
        </div>

        <h1>{post.title}</h1>

        <div className="content-detail-author">
          <div>
            <IdentityName name={post.author_name} imageUrl={authorImageUrl} kind={post.author_kind==='company'?'company':'person'} className="large"/>
            <span>{post.author_kind==='company'?'Şirket':'Profesyonel'}{post.author_sector?' · '+post.author_sector:''}</span>
          </div>
          {user&&<ActionForm action={toggleContentFollow}>
            <input type="hidden" name="post_id" value={post.id}/>
            <button className={post.is_followed?'btn secondary':'btn gold'}>{post.is_followed?'Takip Ediliyor':'Takip Et'}</button>
          </ActionForm>}
        </div>

        <div className="content-detail-body">{post.body}</div>

        {(post.related_market_post_id||post.related_job_id)&&<section className="content-detail-bridge">
          <div>
            <span>İÇERİKTEN FIRSATA</span>
            <h2>{post.target_title||'Bağlantılı fırsat'}</h2>
            {post.target_subtitle&&<p>{post.target_subtitle}</p>}
            <div className="content-detail-bridge-meta">
              {post.target_city&&<b>⌖ {post.target_city}</b>}
              {post.target_status&&<b>{post.target_status}</b>}
              {post.target_price!=null&&<strong>{post.target_commercial_model==='starting_from'?'Başlangıç ':''}{new Intl.NumberFormat('tr-TR',{maximumFractionDigits:2}).format(Number(post.target_price))} {post.target_currency==='TRY'?'TL':post.target_currency}</strong>}
            </div>
          </div>
          <Link className="btn gold" href={post.related_market_post_id?'/firsatlar/'+post.related_market_post_id:'/work/jobs/'+post.related_job_id}>
            {post.related_market_post_id?'İlgili Fırsatı Gör':'İş İlanını Gör'} →
          </Link>
        </section>}

        <div className="content-detail-actions">
          {user&&<ActionForm action={toggleContentLike} showFeedback={false}>
            <input type="hidden" name="post_id" value={post.id}/>
            <button className="btn ghost">{engagement.liked_by_me?'♥ Beğenildi':'♡ Beğen'}</button>
          </ActionForm>}
          <a className="btn ghost" href="#yorumlar">💬 Yorum</a>
          {user&&<ActionForm action={toggleContentSave} showFeedback={false}>
            <input type="hidden" name="post_id" value={post.id}/>
            <button className="btn ghost">{saved?'★ Kaydedildi':'☆ Kaydet'}</button>
          </ActionForm>}
          {user&&<a className="btn ghost" href="#gonder">↗ Gönder</a>}
          <ContentShareButton postId={post.id} title={post.title} className="btn ghost"/>
          <span>{engagement.like_count||0} beğeni · {engagement.comment_count||0} yorum · {post.save_count||0} kayıt</span>
        </div>
      </div>
    </article>

    <section id="yorumlar" className="content-social-panel">
      <div className="content-social-head">
        <div><span className="platform-kicker">YORUMLAR</span><h2>{engagement.comment_count||0} yorum</h2></div>
      </div>

      {user?<ActionForm action={createContentComment} className="content-comment-form">
        <input type="hidden" name="post_id" value={post.id}/>
        <textarea name="body" maxLength={1200} required placeholder="Yorumunuzu yazın…"/>
        <button className="btn navy">Yorum Yap</button>
      </ActionForm>:<div className="notice"><Link href="/auth/login">Yorum yapmak için giriş yapın.</Link></div>}

      <div className="content-comment-list">
        {!commentRows.length&&<p className="muted">Henüz yorum yok. İlk yorumu siz yazabilirsiniz.</p>}
        {commentRows.map((comment:any)=><article key={comment.id} className="content-comment-item">
          <div className="content-comment-meta">
            <IdentityName name={comment.author_name} imageUrl={commentMedia.get(comment.user_id)} kind="person"/>
            <time>{new Intl.DateTimeFormat('tr-TR',{dateStyle:'medium',timeStyle:'short'}).format(new Date(comment.created_at))}</time>
          </div>
          <p>{comment.body}</p>
          {comment.can_manage&&<details className="content-comment-manage">
            <summary>Düzenle / Sil</summary>
            <ActionForm action={updateContentComment} className="content-comment-edit">
              <input type="hidden" name="post_id" value={post.id}/>
              <input type="hidden" name="comment_id" value={comment.id}/>
              <textarea name="body" maxLength={1200} required defaultValue={comment.body}/>
              <button className="btn secondary">Yorumu Güncelle</button>
            </ActionForm>
            <ActionForm action={deleteContentComment} confirmMessage="Bu yorum silinsin mi?">
              <input type="hidden" name="post_id" value={post.id}/>
              <input type="hidden" name="comment_id" value={comment.id}/>
              <button className="btn danger">Yorumu Sil</button>
            </ActionForm>
          </details>}
        </article>)}
      </div>
    </section>

    {user&&<section id="gonder" className="content-social-panel">
      <div className="content-social-head">
        <div><span className="platform-kicker">WEONDU İÇİNDE GÖNDER</span><h2>Kullanıcıya veya şirkete gönder</h2></div>
      </div>
      <ActionForm action={sendContentPost} className="content-send-form">
        <input type="hidden" name="post_id" value={post.id}/>
        <select name="target" required defaultValue="">
          <option value="" disabled>Alıcı seçin</option>
          {recipientRows.map((r:any)=><option key={r.target_key} value={r.target_key}>{r.display_name}{r.subtitle?' · '+r.subtitle:''}</option>)}
        </select>
        <textarea name="note" maxLength={500} placeholder="İsterseniz kısa bir not ekleyin."/>
        <button className="btn gold">Gönder</button>
      </ActionForm>
      {!recipientRows.length&&<p className="muted">Gönderilebilecek başka aktif kullanıcı veya şirket bulunamadı.</p>}
    </section>}

    {user&&<section className="content-social-panel content-report-panel">
      <details>
        <summary>Gönderiyi bildir</summary>
        <ActionForm action={reportContentPost} className="content-report-form">
          <input type="hidden" name="post_id" value={post.id}/>
          <select name="reason" required defaultValue="">
            <option value="" disabled>Neden seçin</option>
            <option value="profanity">Küfür / ağır saldırgan dil</option>
            <option value="insult">Hakaret</option>
            <option value="threat">Tehdit</option>
            <option value="violence">Şiddet çağrısı / şiddet içeriği</option>
            <option value="hate">Nefret söylemi</option>
            <option value="sexual_harassment">Cinsel taciz</option>
            <option value="spam">Spam</option>
            <option value="misleading">Yanıltıcı içerik</option>
            <option value="inappropriate">Diğer uygunsuz içerik</option>
            <option value="scam">Dolandırıcılık şüphesi</option>
            <option value="rights">Hak ihlali</option>
            <option value="other">Diğer</option>
          </select>
          <textarea name="details" maxLength={1200} placeholder="İsterseniz açıklama ekleyin."/>
          <button className="btn secondary">Bildir</button>
        </ActionForm>
      </details>
    </section>}
  </main>
}
