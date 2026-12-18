'use client'

import {useState} from 'react'

export default function ContentShareButton({postId,title,className='',compact=false}:{postId:string,title:string,className?:string,compact?:boolean}){
  const [copied,setCopied]=useState(false)
  async function share(){
    const url=new URL('/akis/'+postId,window.location.origin).toString()
    try{
      if(navigator.share){
        await navigator.share({title,text:title,url})
        return
      }
      await navigator.clipboard.writeText(url)
      setCopied(true)
      window.setTimeout(()=>setCopied(false),1800)
    }catch{}
  }
  return <button type="button" className={className} onClick={share} aria-label="Gönderiyi paylaş" title="Gönder">
    {compact?(copied?'✓':'↗'):(copied?'Kopyalandı':'Gönder')}
  </button>
}
