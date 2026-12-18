import {createClient} from '@/lib/supabase/server'

type MediaItem={path:string,type:string,order?:number}

export default async function MediaGallery({bucket,items,className=''}:{bucket:'content-media'|'opportunity-media',items:MediaItem[],className?:string}){
  if(!items?.length)return null
  const supabase=await createClient()
  const normalized=items
    .filter(x=>x?.path&&['image','video','document'].includes(x.type))
    .sort((a,b)=>(a.order??0)-(b.order??0))
    .slice(0,8)
  if(!normalized.length)return null

  return <div className={'media-gallery '+className}>
    {normalized.map((item,i)=>{
      const url=supabase.storage.from(bucket).getPublicUrl(item.path).data.publicUrl
      if(item.type==='image')return <a key={item.path} href={url} target="_blank" rel="noopener noreferrer" className={'media-gallery-item '+(i===0?'primary':'')}><img src={url} alt="" loading={i===0?'eager':'lazy'}/></a>
      if(item.type==='video')return <div key={item.path} className={'media-gallery-item '+(i===0?'primary':'')}><video src={url} controls preload="metadata"/></div>
      return <a key={item.path} href={url} target="_blank" rel="noopener noreferrer" className="media-gallery-item document"><span>PDF</span><b>Dokümanı Aç ↗</b></a>
    })}
  </div>
}
