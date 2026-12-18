import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import AuthShell from '@/components/AuthShell'
import { signUp } from '@/app/actions/auth'
import {createClient} from '@/lib/supabase/server'

export default async function Signup({ searchParams }:{ searchParams:Promise<Record<string,string|undefined>> }){
  const q=await searchParams
  const supabase=await createClient()
  const {data:runtimeRows}=await supabase.rpc('public_runtime_settings')
  const runtime=(runtimeRows as any[])?.[0]||{registration_mode:'open',signup_notice:null}
  const closed=runtime.registration_mode==='closed'
  const inviteOnly=runtime.registration_mode==='invite_only'

  return <AuthShell eyebrow="WEONDU HESABI" title="Hesap Aç" description="Business ve Work tek WEONDU hesabı altında, farklı çalışma alanları olarak çalışır." footer={<span>Zaten hesabınız var mı? <Link href="/auth/login"><b>Giriş Yap</b></Link></span>}>
    {q.error&&<div className="error">{q.error}</div>}
    {runtime.signup_notice&&<div className="notice"><b>WEONDU Yönetim Notu:</b> {runtime.signup_notice}</div>}
    {closed?<div className="card"><h3>Yeni hesap kaydı şu anda kapalı</h3><p className="muted">Mevcut kullanıcılar giriş yapmaya devam edebilir. Yeni kayıtlar yönetim panelinden yeniden açılabilir.</p><Link className="btn navy" href="/auth/login">Giriş Yap</Link></div>:<ActionForm className="form auth-form" action={signUp}>
      <label>Ad Soyad<input name="full_name" autoComplete="name" required/></label>
      <label>E-posta<input name="email" type="email" autoComplete="email" required/></label>
      <label>Şifre<input name="password" type="password" minLength={8} autoComplete="new-password" required/></label>
      {inviteOnly&&<label>Davet kodu<input name="invite_code" minLength={10} maxLength={200} required placeholder="WEONDU-..."/></label>}
      <label className="legal-check">
        <input name="terms" type="checkbox" required/>
        <span><Link href="/legal/privacy" target="_blank">KVKK Aydınlatma Metni</Link>ni okudum; <Link href="/legal/terms" target="_blank">WEONDU Platform Kullanım Şartları</Link>nı kabul ediyorum.</span>
      </label>
      <button className="btn gold">Hesap Oluştur</button>
    </ActionForm>}
  </AuthShell>
}
