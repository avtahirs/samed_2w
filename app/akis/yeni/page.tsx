import ActionForm from '@/components/ActionForm'
import MediaPicker from '@/components/MediaPicker'
import { createContentPost } from '@/app/actions/content'
import { requireRole } from '@/lib/auth'
import Link from 'next/link'

export default async function NewContentPost(){
  const {supabase,user,profile}=await requireRole('customer','provider','professional')
  let opportunities:any[]=[]
  let jobs:any[]=[]
  if(profile.role==='customer'||profile.role==='provider'){
    const {data:m}=await supabase.from('company_members').select('company_id').eq('user_id',user.id).maybeSingle()
    if(m?.company_id){
      const [{data:mp},{data:jp}]=await Promise.all([
        supabase.from('market_posts').select('id,title,kind').eq('company_id',m.company_id).eq('status','active').order('created_at',{ascending:false}).limit(30),
        supabase.from('job_postings').select('id,title').eq('company_id',m.company_id).eq('status','published').order('created_at',{ascending:false}).limit(30)
      ])
      opportunities=mp||[]
      jobs=jp||[]
    }
  }

  return <main className="wrap content-shell">
    <div className="discover-back"><Link href="/akis">← Akışa dön</Link></div>
    <div className="pagehead">
      <div><div className="eyebrow">CONTENT INTO OPPORTUNITY</div><h1>Gönderi Oluştur</h1><p className="muted">Bilgi verin, deneyim aktarın veya bir yöntemi anlatın. Şirket hesabındaysanız içeriği doğrudan kendi fırsatınıza ya da iş ilanınıza bağlayabilirsiniz.</p></div>
    </div>

    <div className="card">
      <ActionForm className="form" action={createContentPost}>
        <div className="grid2">
          <label>İçerik türü<select name="content_kind" defaultValue="insight"><option value="insight">İş İçgörüsü</option><option value="how_to">Nasıl Yapılır</option><option value="technology">Teknoloji</option><option value="career">Kariyer</option><option value="opportunity">Fırsat</option><option value="case">Vaka / Deneyim</option></select></label>
          {(profile.role==='customer'||profile.role==='provider')&&<label>İçerikten sonraki adım<select name="related" defaultValue=""><option value="">Bağlantı yok</option>{opportunities.map(x=><option key={x.id} value={'market:'+x.id}>Fırsat: {x.title}</option>)}{jobs.map(x=><option key={x.id} value={'job:'+x.id}>İş İlanı: {x.title}</option>)}</select></label>}
        </div>
        <label>Başlık<input name="title" required maxLength={180} placeholder="Örn. İhracat teklifinde teslim süresi nasıl gerçekçi hesaplanır?"/></label>
        <label>İçerik<textarea name="body" required maxLength={5000} placeholder="Somut bilgi, yöntem, deneyim ve uygulanabilir adımlar paylaşın."/></label>
        <div><div className="media-section-label">Medya <span className="muted">(isteğe bağlı)</span></div><MediaPicker/></div>
        <div className="notice"><b>Akış standardı:</b> Eğlence ve etkileşim avcılığı değil; iş dünyasına yararlı, somut ve gerektiğinde fırsata dönüşebilen içerik.</div>
        <button className="btn gold">Gönderiyi Yayınla</button>
      </ActionForm>
    </div>
  </main>
}
