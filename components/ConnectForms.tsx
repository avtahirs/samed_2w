'use client'

import {useRef} from 'react'
import ActionForm from '@/components/ActionForm'
import {
  cancelConnectSession,
  completeConnectSession,
  createConnectSession,
  respondConnectSession,
  updateConnectSessionDetails
} from '@/app/actions/core'

function isoFromLocal(value:string){
  if(!value)return ''
  const d=new Date(value)
  return Number.isNaN(d.getTime())?'':d.toISOString()
}
function localInputValue(value?:string|null){
  if(!value)return ''
  const d=new Date(value)
  if(Number.isNaN(d.getTime()))return ''
  const shifted=new Date(d.getTime()-d.getTimezoneOffset()*60000)
  return shifted.toISOString().slice(0,16)
}

export function ConnectRequestForm({marketResponseId,operationId}:{marketResponseId?:string|null,operationId?:string|null}){
  const localRef=useRef<HTMLInputElement>(null)
  const isoRef=useRef<HTMLInputElement>(null)
  return <ActionForm className="form connect-form" action={createConnectSession} retryOnReconnect onSubmit={()=>{
    if(isoRef.current&&localRef.current)isoRef.current.value=isoFromLocal(localRef.current.value)
  }}>
    {marketResponseId&&<input type="hidden" name="market_response_id" value={marketResponseId}/>}
    {operationId&&<input type="hidden" name="operation_id" value={operationId}/>}
    <input ref={isoRef} type="hidden" name="requested_start"/>
    <div className="grid2">
      <label>Önerilen görüşme zamanı<input ref={localRef} type="datetime-local" required/></label>
      <label>Süre<select name="duration_minutes" defaultValue="30"><option value="15">15 dakika</option><option value="30">30 dakika</option><option value="45">45 dakika</option><option value="60">60 dakika</option><option value="90">90 dakika</option></select></label>
    </div>
    <label>Gündem<textarea name="agenda" maxLength={1200} placeholder="Görüşmede ele alınmasını istediğiniz ticari veya teknik başlıklar"/></label>
    <button className="btn navy">Connect Görüşmesi İste</button>
  </ActionForm>
}

export function ConnectRespondForm({sessionId,requestedStart,duration}:{sessionId:string,requestedStart?:string|null,duration?:number|null}){
  const localRef=useRef<HTMLInputElement>(null)
  const isoRef=useRef<HTMLInputElement>(null)
  const defaultLocal=localInputValue(requestedStart)
  return <div className="grid2 connect-decision-grid">
    <ActionForm className="form" action={respondConnectSession} retryOnReconnect onSubmit={()=>{
      if(isoRef.current&&localRef.current)isoRef.current.value=isoFromLocal(localRef.current.value)
    }}>
      <input type="hidden" name="session_id" value={sessionId}/>
      <input type="hidden" name="decision" value="accept"/>
      <input ref={isoRef} type="hidden" name="scheduled_start"/>
      <label>Kesin görüşme zamanı<input ref={localRef} type="datetime-local" required defaultValue={defaultLocal}/></label>
      <label>Süre<select name="duration_minutes" defaultValue={String(duration||30)}><option value="15">15 dakika</option><option value="30">30 dakika</option><option value="45">45 dakika</option><option value="60">60 dakika</option><option value="90">90 dakika</option></select></label>
      <label>Görüşme bağlantısı<input name="meeting_url" type="url" placeholder="https://..." maxLength={1000}/></label>
      <label>Yanıt notu<textarea name="response_note" maxLength={1200}/></label>
      <button className="btn gold">Görüşmeyi Kabul Et</button>
    </ActionForm>
    <ActionForm className="form" action={respondConnectSession} retryOnReconnect>
      <input type="hidden" name="session_id" value={sessionId}/>
      <input type="hidden" name="decision" value="decline"/>
      <input type="hidden" name="duration_minutes" value="30"/>
      <label>Red notu<textarea name="response_note" maxLength={1200} placeholder="İsteğe bağlı"/></label>
      <button className="btn danger">Talebi Reddet</button>
    </ActionForm>
  </div>
}

export function ConnectManageForm({sessionId,scheduledStart,duration,meetingUrl}:{sessionId:string,scheduledStart?:string|null,duration?:number|null,meetingUrl?:string|null}){
  const localRef=useRef<HTMLInputElement>(null)
  const isoRef=useRef<HTMLInputElement>(null)
  const defaultLocal=localInputValue(scheduledStart)
  return <>
    <ActionForm className="form" action={updateConnectSessionDetails} onSubmit={()=>{
      if(isoRef.current&&localRef.current)isoRef.current.value=isoFromLocal(localRef.current.value)
    }}>
      <input type="hidden" name="session_id" value={sessionId}/>
      <input ref={isoRef} type="hidden" name="scheduled_start"/>
      <div className="grid2">
        <label>Görüşme zamanı<input ref={localRef} type="datetime-local" required defaultValue={defaultLocal}/></label>
        <label>Süre<select name="duration_minutes" defaultValue={String(duration||30)}><option value="15">15 dakika</option><option value="30">30 dakika</option><option value="45">45 dakika</option><option value="60">60 dakika</option><option value="90">90 dakika</option></select></label>
      </div>
      <label>Görüşme bağlantısı<input name="meeting_url" type="url" defaultValue={meetingUrl||''} placeholder="https://..." maxLength={1000}/></label>
      <button className="btn secondary">Görüşme Bilgilerini Güncelle</button>
    </ActionForm>
    <div className="actions">
      <ActionForm action={cancelConnectSession} confirmMessage="Bu Connect görüşmesini iptal etmek istediğinizden emin misiniz?">
        <input type="hidden" name="session_id" value={sessionId}/><button className="btn danger">Görüşmeyi İptal Et</button>
      </ActionForm>
      <ActionForm action={completeConnectSession}>
        <input type="hidden" name="session_id" value={sessionId}/><button className="btn gold">Görüşme Tamamlandı</button>
      </ActionForm>
    </div>
  </>
}
