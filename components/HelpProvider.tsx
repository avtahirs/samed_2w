'use client'

import Link from 'next/link'
import {createContext,useCallback,useContext,useEffect,useMemo,useRef,useState} from 'react'
import {usePathname} from 'next/navigation'
import {setContextHelpEnabled} from '@/app/actions/help'
import {HELP_CONCEPTS,routeGuide} from '@/lib/help-catalog'

type HelpContextValue={
  enabled:boolean
  setEnabled:(value:boolean)=>void
  openHelp:(key?:string)=>void
}
const HelpContext=createContext<HelpContextValue|null>(null)

export function useContextHelp(){
  return useContext(HelpContext)
}

export default function HelpProvider({
  initialEnabled=true,
  signedIn=false,
  children
}:{
  initialEnabled?:boolean
  signedIn?:boolean
  children:React.ReactNode
}){
  const pathname=usePathname()
  const [enabled,setEnabledState]=useState(initialEnabled)
  const [panelOpen,setPanelOpen]=useState(false)
  const [activeKey,setActiveKey]=useState<string|null>(null)
  const [tip,setTip]=useState<{key:string;top:number;left:number}|null>(null)
  const closeTipTimer=useRef<ReturnType<typeof setTimeout>|null>(null)
  const guide=useMemo(()=>routeGuide(pathname),[pathname])

  const cancelTipClose=useCallback(()=>{
    if(closeTipTimer.current){
      clearTimeout(closeTipTimer.current)
      closeTipTimer.current=null
    }
  },[])

  const scheduleTipClose=useCallback((delay=220)=>{
    cancelTipClose()
    closeTipTimer.current=setTimeout(()=>{
      setTip(null)
      closeTipTimer.current=null
    },delay)
  },[cancelTipClose])

  useEffect(()=>{
    const stored=window.localStorage.getItem('weondu.contextHelp')
    if(stored==='off')setEnabledState(false)
    if(stored==='on')setEnabledState(true)
  },[])

  useEffect(()=>{
    cancelTipClose()
    setPanelOpen(false)
    setActiveKey(null)
    setTip(null)
  },[pathname,cancelTipClose])

  const setEnabled=useCallback((value:boolean)=>{
    setEnabledState(value)
    window.localStorage.setItem('weondu.contextHelp',value?'on':'off')
    if(!value){
      cancelTipClose()
      setTip(null)
    }
    if(signedIn)void setContextHelpEnabled(value).catch(()=>{})
  },[signedIn,cancelTipClose])

  const openHelp=useCallback((key?:string)=>{
    if(key&&HELP_CONCEPTS[key])setActiveKey(key)
    setPanelOpen(true)
  },[])

  useEffect(()=>{
    if(!enabled)return
    const inferredKey=(element:HTMLElement)=>{
      if(element.dataset.help&&HELP_CONCEPTS[element.dataset.help])return element.dataset.help
      const text=(element.textContent||'').replace(/\s+/g,' ').trim().toLocaleLowerCase('tr-TR')
      const aliases:[RegExp,string][]=[
        [/\bbafo\b/i,'bafo'],
        [/\bconnect\b/i,'connect'],
        [/smarttag/i,'smarttag'],
        [/kabiliyet pasaportu/i,'capability'],
        [/faturalama yönetimi/i,'billing'],
        [/cüzdan & faturalama|kişisel cüzdan|şirket cüzdanı|\bcüzdan\b/i,'wallet'],
        [/\bcredit\b/i,'credit'],
        [/moderasyon|güvenlik/i,'moderation'],
        [/sponsorluk|tanıtım & görünürlük|öne çıkar/i,'sponsorship'],
        [/ekip & yetki|yetki matrisi|yetki ver/i,'permissions'],
        [/adayları gör|aday değerlendirme/i,'applicant'],
        [/talep aç|ürün talebi|hizmet talebi/i,'demand'],
        [/sunum oluştur|ürün sunumu|hizmet sunumu/i,'supply'],
        [/işlem odası|\bişlemler\b/i,'transaction'],
        [/\bticaret\b|fırsatlar/i,'trade'],
        [/\bakış\b/i,'feed'],
        [/\bkeşfet\b/i,'discover'],
        [/weondu work|\bwork\b/i,'work']
      ]
      return aliases.find(([pattern])=>pattern.test(text))?.[1]||null
    }
    const show=(target:EventTarget|null)=>{
      const targetElement=target instanceof Element?target:null
      if(targetElement?.closest('.context-help-tooltip,.context-help-panel,.context-help-launcher')){
        cancelTipClose()
        return
      }
      const element=targetElement?.closest<HTMLElement>('[data-help],a,button,summary,h1,h2,h3,label,b,strong')||null
      const key=element?inferredKey(element):null
      if(!element||!key||!HELP_CONCEPTS[key])return
      cancelTipClose()
      const rect=element.getBoundingClientRect()
      const width=Math.min(340,window.innerWidth-24)
      const left=Math.max(12,Math.min(window.innerWidth-width-12,rect.left+rect.width/2-width/2))
      const top=Math.max(12,rect.bottom+8)
      setTip({key,top,left})
    }
    const over=(event:MouseEvent)=>show(event.target)
    const focus=(event:FocusEvent)=>show(event.target)
    const out=(event:MouseEvent)=>{
      const to=event.relatedTarget
      if(to instanceof Element&&to.closest('.context-help-tooltip,.context-help-panel,.context-help-launcher')){
        cancelTipClose()
        return
      }
      if(to instanceof Element&&to.closest('[data-help],a,button,summary,h1,h2,h3,label,b,strong'))return
      scheduleTipClose()
    }
    const blur=(event:FocusEvent)=>{
      const to=event.relatedTarget
      if(to instanceof Element&&to.closest('.context-help-tooltip,.context-help-panel,.context-help-launcher')){
        cancelTipClose()
        return
      }
      scheduleTipClose(180)
    }
    document.addEventListener('mouseover',over,true)
    document.addEventListener('focusin',focus,true)
    document.addEventListener('mouseout',out,true)
    document.addEventListener('focusout',blur,true)
    return()=>{
      document.removeEventListener('mouseover',over,true)
      document.removeEventListener('focusin',focus,true)
      document.removeEventListener('mouseout',out,true)
      document.removeEventListener('focusout',blur,true)
    }
  },[enabled,cancelTipClose,scheduleTipClose])

  const concept=activeKey?HELP_CONCEPTS[activeKey]:null
  const tipConcept=tip?HELP_CONCEPTS[tip.key]:null

  return <HelpContext.Provider value={{enabled,setEnabled,openHelp}}>
    {children}

    {enabled&&tip&&tipConcept&&<div
      className="context-help-tooltip"
      style={{top:tip.top,left:tip.left}}
      role="tooltip"
      onMouseEnter={cancelTipClose}
      onMouseLeave={()=>scheduleTipClose()}
      onFocusCapture={cancelTipClose}
      onBlurCapture={event=>{
        const to=event.relatedTarget
        if(to instanceof Element&&event.currentTarget.contains(to))return
        scheduleTipClose(180)
      }}
    >
      <b>{tipConcept.title}</b>
      <p>{tipConcept.body}</p>
      {tipConcept.actionHref&&tipConcept.actionHref!==pathname&&<Link href={tipConcept.actionHref}>{tipConcept.actionLabel||'Nasıl yapılır?'} →</Link>}
    </div>}

    <button
      type="button"
      className={'context-help-launcher '+(enabled?'enabled':'disabled')}
      onClick={()=>setPanelOpen(v=>!v)}
      aria-expanded={panelOpen}
      aria-label="WEONDU kullanım yardımını aç"
    >
      <span>?</span>
      <b>{enabled?'Yardım':'Yardımı Aç'}</b>
    </button>

    {panelOpen&&<aside className="context-help-panel" aria-label="WEONDU kullanım rehberi">
      <div className="context-help-panel-head">
        <div><span>WEONDU REHBERİ</span><h2>{concept?.title||guide.title}</h2></div>
        <button type="button" onClick={()=>setPanelOpen(false)} aria-label="Yardımı kapat">×</button>
      </div>

      {concept
        ?<div className="context-help-concept">
          <p>{concept.body}</p>
          {concept.actionHref&&concept.actionHref!==pathname&&<Link className="btn ghost" href={concept.actionHref}>{concept.actionLabel||'İlgili Alana Git'} →</Link>}
          <button type="button" className="context-help-back" onClick={()=>setActiveKey(null)}>← Sayfa rehberine dön</button>
        </div>
        :<>
          <p className="context-help-summary">{guide.summary}</p>
          <ol className="context-help-steps">{guide.steps.map((step,index)=><li key={step}><span>{index+1}</span><b>{step}</b></li>)}</ol>
          <div className="context-help-concepts">
            {guide.concepts.map(key=>{
              const item=HELP_CONCEPTS[key]
              if(!item)return null
              return <button type="button" key={key} onClick={()=>setActiveKey(key)}>
                <b>{item.title}</b><span>Kısa açıklama →</span>
              </button>
            })}
          </div>
        </>}

      <div className="context-help-settings">
        <div>
          <b>{enabled?'Açıklamalar açık':'Açıklamalar kapalı'}</b>
          <small>{enabled?'Buton ve kavramların üzerine gelince kısa açıklama gösterilir.':'Otomatik açıklamalar gösterilmez. Yardım düğmesi her zaman kullanılabilir.'}</small>
        </div>
        <button type="button" className="btn ghost" onClick={()=>setEnabled(!enabled)}>
          {enabled?'Açıklamaları Kapat':'Açıklamaları Aç'}
        </button>
      </div>
    </aside>}
  </HelpContext.Provider>
}
