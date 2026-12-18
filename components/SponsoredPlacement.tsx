'use client'

import {useEffect,useState} from 'react'
import {createClient} from '@/lib/supabase/client'
import SponsoredCard from '@/components/SponsoredCard'

type Slot={
  campaign_id:string
  sponsor_label:string
  title:string
  subtitle?:string|null
  city?:string|null
  advertiser_name?:string|null
  advertiser_entity_type?:'user'|'company'|null
  advertiser_entity_id?:string|null
  advertiser_image_url?:string|null
  action_path:string
}

export default function SponsoredPlacement({
  surface,query,maxSlots=3,organicCount=10
}:{
  surface:'discover'|'feed'|'search'|'work'
  query?:string
  maxSlots?:number
  organicCount?:number
}){
  const [slots,setSlots]=useState<Slot[]>([])
  const [track,setTrack]=useState(false)

  useEffect(()=>{
    let active=true
    const supabase=createClient()
    ;(async()=>{
      try{
        const [{data:{user}},{data,error}]=await Promise.all([
          supabase.auth.getUser(),
          supabase.rpc('public_active_ad_slots_v2',{
            p_surface:surface,
            p_limit:maxSlots,
            p_query:query||null,
            p_organic_count:organicCount
          })
        ])
        if(!active)return
        setTrack(!!user)
        if(!error&&Array.isArray(data)){
          const rows=data as Slot[]
          const userIds=rows.filter(x=>x.advertiser_entity_type==='user'&&x.advertiser_entity_id).map(x=>x.advertiser_entity_id as string)
          const companyIds=rows.filter(x=>x.advertiser_entity_type==='company'&&x.advertiser_entity_id).map(x=>x.advertiser_entity_id as string)
          const {data:mediaRows}=await supabase.rpc('public_identity_media_batch',{p_user_ids:userIds,p_company_ids:companyIds})
          const media=new Map<string,string>(((mediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
            x.entity_type+':'+x.entity_id,
            supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
          ]))
          if(active)setSlots(rows.map(x=>({
            ...x,
            advertiser_image_url:x.advertiser_entity_type&&x.advertiser_entity_id
              ?media.get(x.advertiser_entity_type+':'+x.advertiser_entity_id)||null
              :null
          })))
        }
      }catch{
        if(active)setSlots([])
      }
    })()
    return()=>{active=false}
  },[surface,query,maxSlots,organicCount])

  if(!slots.length)return null

  return <section className="sponsored-placement" aria-label="Öne çıkan ve sponsorlu tanıtımlar">
    <div className="section-heading"><span>TANITIM</span><h2>Öne Çıkanlar</h2></div>
    <div className="grid3">
      {slots.map(x=><SponsoredCard
        key={x.campaign_id}
        campaignId={x.campaign_id}
        label={x.sponsor_label}
        title={x.title}
        subtitle={x.subtitle}
        city={x.city}
        advertiser={x.advertiser_name}
        advertiserImageUrl={x.advertiser_image_url}
        advertiserKind={x.advertiser_entity_type==='user'?'person':'company'}
        href={x.action_path}
        surface={surface}
        track={track}
      />)}
    </div>
  </section>
}
