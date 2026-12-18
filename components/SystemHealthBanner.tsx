'use client'

import {useEffect,useRef,useState} from 'react'

type Health={
  ok:boolean
  degraded:boolean
  database:boolean
  queue_worker:boolean
  manual_attention:boolean
  heartbeat_age_seconds:number
}

export default function SystemHealthBanner(){
  const [health,setHealth]=useState<Health|null>(null)
  const [dismissed,setDismissed]=useState(false)
  const timer=useRef<ReturnType<typeof setInterval>|null>(null)

  useEffect(()=>{
    let active=true
    const check=async()=>{
      try{
        const response=await fetch('/api/health/deep',{cache:'no-store'})
        const data=await response.json()
        if(active){
          setHealth(data as Health)
          if(response.ok&&!data.degraded)setDismissed(false)
        }
      }catch{
        if(active)setHealth({
          ok:false,degraded:true,database:false,queue_worker:false,
          manual_attention:true,heartbeat_age_seconds:999999
        })
      }
    }
    void check()
    timer.current=setInterval(()=>void check(),60000)
    const onOnline=()=>void check()
    window.addEventListener('online',onOnline)
    return()=>{
      active=false
      if(timer.current)clearInterval(timer.current)
      window.removeEventListener('online',onOnline)
    }
  },[])

  if(!health||dismissed||(health.ok&&!health.degraded))return null

  const outage=!health.ok
  return <aside
    className={'system-health-banner '+(outage?'outage':'degraded')}
    role="status"
    aria-live="polite"
  >
    <div className="wrap system-health-banner-inner">
      <div>
        <b>{outage?'WEONDU geçici olarak bazı işlemleri tamamlayamıyor.':'Bazı arka plan işlemlerinde gecikme var.'}</b>
        <span>{outage
          ?'Kritik işlemlerde aynı düğmeye art arda basmayın. Güvenli tekrar mekanizması işlem kimliğini korur; bağlantı veya servis geri geldiğinde yeniden deneyebilirsiniz.'
          :'Ana ticari işlemler çalışmaya devam eder. Bildirim, eşleştirme veya benzeri arka plan işleri kuyrukta güvenli biçimde bekletilir.'}</span>
      </div>
      <button type="button" onClick={()=>setDismissed(true)} aria-label="Sistem durumunu kapat">Kapat</button>
    </div>
  </aside>
}
