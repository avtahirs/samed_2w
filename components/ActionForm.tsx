'use client'
import { useActionState, useEffect, useRef, useState } from 'react'
import type { ActionResult } from '@/lib/action-errors'
import type { FormHTMLAttributes } from 'react'
type Props = Omit<FormHTMLAttributes<HTMLFormElement>,'action'> & {action:(state:ActionResult,data:FormData)=>Promise<ActionResult>,confirmMessage?:string,retryOnReconnect?:boolean,showFeedback?:boolean}
export default function ActionForm({action,children,confirmMessage,retryOnReconnect=false,showFeedback=true,onSubmit,...props}:Props) {
  const [result,formAction,pending]=useActionState(action,{} as ActionResult)
  const submitLock=useRef(false)
  const formRef=useRef<HTMLFormElement|null>(null)
  const autoRetryRef=useRef(false)
  const [queuedOffline,setQueuedOffline]=useState(false)
  const [operationKey,setOperationKey]=useState('')
  useEffect(()=>{setOperationKey(crypto.randomUUID())},[])
  useEffect(()=>{if(!pending)submitLock.current=false;if(result.success){setOperationKey(crypto.randomUUID());setQueuedOffline(false)}},[pending,result])
  useEffect(()=>{
    if(!retryOnReconnect)return
    const retry=()=>{
      if(!queuedOffline||pending||!formRef.current)return
      autoRetryRef.current=true
      formRef.current.requestSubmit()
    }
    const markOffline=()=>{
      if(pending||submitLock.current)setQueuedOffline(true)
    }
    window.addEventListener('online',retry)
    window.addEventListener('offline',markOffline)
    if(queuedOffline&&!pending&&navigator.onLine)queueMicrotask(retry)
    return()=>{
      window.removeEventListener('online',retry)
      window.removeEventListener('offline',markOffline)
    }
  },[retryOnReconnect,queuedOffline,pending])
  return <form {...props} ref={formRef} action={formAction} aria-busy={pending} onSubmit={(event)=>{onSubmit?.(event);if(event.defaultPrevented)return;if(retryOnReconnect&&!navigator.onLine){event.preventDefault();setQueuedOffline(true);return}if(confirmMessage&&!autoRetryRef.current&&!window.confirm(confirmMessage)){event.preventDefault();return}autoRetryRef.current=false;if(submitLock.current){event.preventDefault();return}submitLock.current=true}}>
    <input type="hidden" name="operation_key" value={operationKey}/>
    <fieldset disabled={pending} style={{border:0,padding:0,margin:0,minWidth:0,display:'contents'}}>{children}</fieldset>
    {showFeedback&&queuedOffline&&<p role="status" className="warningbox">Bağlantı kesildi. Aynı işlem kimliği korunuyor; bağlantı gelir gelmez işlem güvenli biçimde yeniden denenecek.</p>}
    {showFeedback&&pending&&<p role="status" className="muted">Kaydediliyor…</p>}
    {showFeedback&&result.error&&<p role="alert" className="error">{result.error}</p>}
    {showFeedback&&result.success&&<p role="status" className="okbox">İşlem kaydedildi.</p>}
    {result.generatedSecret&&<div role="status" className="okbox"><b>Yönetim giriş şifresi</b><p><code>{result.generatedSecret}</code></p><small>Bu şifre yalnız şimdi gösterilir. Yetkili kişiye güvenli kanaldan iletin.</small></div>}
  </form>
}
