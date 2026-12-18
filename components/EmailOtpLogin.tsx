'use client'

import {useState} from 'react'
import {createClient} from '@/lib/supabase/client'

type EntryMode='user'|'admin'

export default function EmailOtpLogin(){
  const [email,setEmail]=useState('')
  const [entryMode,setEntryMode]=useState<EntryMode>('user')
  const [sent,setSent]=useState(false)
  const [busy,setBusy]=useState(false)
  const [error,setError]=useState('')

  async function sendLink(){
    const clean=email.trim().toLowerCase()
    if(!clean)return
    setBusy(true);setError('')
    try{
      const supabase=createClient()
      const next=entryMode==='admin'?'/admin':'/dashboard'
      const {error}=await supabase.auth.signInWithOtp({
        email:clean,
        options:{
          shouldCreateUser:false,
          emailRedirectTo:`${window.location.origin}/auth/callback?next=${encodeURIComponent(next)}`
        }
      })
      if(error)throw error
      setSent(true)
    }catch(e:any){
      setError(e?.message||'Giriş bağlantısı gönderilemedi.')
    }finally{setBusy(false)}
  }

  return <div className="form auth-form email-otp-login">
    {!sent?<>

      <label>E-posta
        <input type="email" autoComplete="email" value={email} onChange={e=>setEmail(e.target.value)} required/>
      </label>

      <label>Giriş Tanımı
        <select value={entryMode} onChange={e=>setEntryMode(e.target.value as EntryMode)}>
          <option value="user">Kullanıcı</option>
          <option value="admin">Admin / Yönetim</option>
        </select>
      </label>

      <div className="notice"><b>Kullanıcı:</b> Business veya Work alanına girer. <b>Admin / Yönetim:</b> yalnız platform sahibi veya yetki verilmiş yönetici hesabı açılır.</div>

      <button className="btn navy" type="button" onClick={sendLink} disabled={busy||!email.trim()}>
        {busy?'Bağlantı gönderiliyor…':'E-postama Giriş Bağlantısı Gönder'}
      </button>
    </>:<>
      <div className="okbox"><b>{email}</b> adresine WEONDU giriş bağlantısı gönderildi. E-postadaki bağlantıya tıklayın; seçtiğiniz alana doğrudan girersiniz.</div>
      <button className="btn ghost" type="button" onClick={()=>{setSent(false);setError('')}}>E-postayı Değiştir</button>
      <button className="btn ghost" type="button" onClick={sendLink} disabled={busy}>Bağlantıyı Yeniden Gönder</button>
    </>}

    {error&&<p className="error" role="alert">{error}</p>}
  </div>
}
