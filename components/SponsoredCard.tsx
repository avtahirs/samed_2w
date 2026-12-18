'use client'

import Link from 'next/link'
import {useEffect} from 'react'
import {recordAdvertisingEvent} from '@/app/actions/advertising'
import IdentityName from '@/components/IdentityName'

export default function SponsoredCard({
  campaignId,label,title,subtitle,city,advertiser,advertiserImageUrl,advertiserKind='company',href,surface,track=true
}:{
  campaignId:string
  label:string
  title:string
  subtitle?:string|null
  city?:string|null
  advertiser?:string|null
  advertiserImageUrl?:string|null
  advertiserKind?:'person'|'company'
  href:string
  surface:'discover'|'feed'|'search'|'work'
  track?:boolean
}){
  useEffect(()=>{if(track)void recordAdvertisingEvent(campaignId,'impression',surface)},[campaignId,surface,track])
  return <article className="card sponsored-card">
    <div className="content-post-head">
      <div><span className="content-kind">{label}</span><small><IdentityName name={advertiser||'WEONDU Reklamvereni'} imageUrl={advertiserImageUrl} kind={advertiserKind} className="compact"/></small></div>
      <span className="operation-module">{label==='Sponsorlu'?'SPONSORLUK':'TANITIM'}</span>
    </div>
    <h2>{title}</h2>
    {subtitle&&<p>{subtitle}</p>}
    {city&&<div className="discover-location">⌖ {city}</div>}
    <div className="content-post-actions">
      <Link className="btn gold" href={href} onClick={()=>{if(track)void recordAdvertisingEvent(campaignId,'qualified_click',surface)}}>İncele →</Link>
    </div>
  </article>
}
