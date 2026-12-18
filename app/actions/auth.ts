'use server'
import { runAction, type ActionResult } from '@/lib/action-errors'
import { redirect } from 'next/navigation'
import { z } from 'zod'
import { createClient } from '@/lib/supabase/server'
import { appOrigin } from '@/lib/security'

const emailSchema = z.string().email()

export async function signUp(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
    const email = emailSchema.parse(formData.get('email'))
    const password = z.string().min(8).parse(formData.get('password'))
    const full_name = z.string().min(2).max(150).parse(formData.get('full_name'))
    const role = 'customer' as const
    const terms = formData.get('terms') === 'on'
    if (!terms) redirect('/auth/signup?error=' + encodeURIComponent('WEONDU Platform Kullanım Şartları kabul edilmelidir'))
    const supabase = await createClient()
    const {data:runtimeRows}=await supabase.rpc('public_runtime_settings')
    const runtime=(runtimeRows as any[])?.[0]||{registration_mode:'open'}
    const inviteCode=z.string().trim().max(200).parse(formData.get('invite_code')||'')

    if(runtime.registration_mode==='closed'){
      redirect('/auth/signup?error=' + encodeURIComponent('Yeni hesap kaydı şu anda yönetim tarafından kapatılmıştır.'))
    }
    if(runtime.registration_mode==='invite_only'){
      if(!inviteCode)redirect('/auth/signup?error=' + encodeURIComponent('Bu dönem için geçerli davet kodu gereklidir.'))
      const {data:inviteOk}=await supabase.rpc('pilot_invite_available',{p_code:inviteCode,p_email:email})
      if(!inviteOk)redirect('/auth/signup?error=' + encodeURIComponent('Davet kodu geçerli değil veya kullanım süresi dolmuş.'))
    }

    const { data, error } = await supabase.auth.signUp({
      email,
      password,
      options: {
        emailRedirectTo: `${appOrigin()}/auth/callback`,
        data: {
          full_name,
          role,
          invite_code:inviteCode||undefined,
          terms_version:'2026-10-02',
          privacy_version:'2026-10-02'
        }
      }
    })
    if (error) redirect('/auth/signup?error=' + encodeURIComponent(error.message))
    if (data.session) redirect('/onboarding')
    redirect('/auth/login?created=1')
  })
}

export async function signOut() {
  return runAction(async () => {
    const supabase = await createClient()
    await supabase.auth.signOut()
    redirect('/')
  })
}

export async function requestPasswordReset(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
    const email = emailSchema.parse(formData.get('email'))
    const supabase = await createClient()
    const appUrl = appOrigin()
    const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: `${appUrl}/auth/callback?next=/auth/update-password` })
    if (error) redirect('/auth/forgot-password?error=' + encodeURIComponent(error.message))
    redirect('/auth/forgot-password?sent=1')
  })
}

export async function updatePassword(previous:ActionResult|FormData, supplied?:FormData) {
  const formData=supplied??previous as FormData
  return runAction(async () => {
    const password = z.string().min(8).parse(formData.get('password'))
    const confirm = z.string().min(8).parse(formData.get('confirm_password'))
    if (password !== confirm) redirect('/auth/update-password?error=' + encodeURIComponent('Şifreler eşleşmiyor'))
    const supabase = await createClient()
    const { data: { user } } = await supabase.auth.getUser()
    if (!user) redirect('/auth/login?error=' + encodeURIComponent('Şifre yenileme bağlantısını yeniden açın.'))
    const { data: profile } = await supabase.from('profiles').select('is_active').eq('id',user.id).single()
    if (!profile?.is_active) redirect('/auth/login?error=' + encodeURIComponent('Hesap aktif değil.'))
    const { error } = await supabase.auth.updateUser({ password })
    if (error) redirect('/auth/update-password?error=' + encodeURIComponent(error.message))
    await supabase.auth.signOut({ scope:'global' })
    redirect('/auth/login?password_updated=1')
  })
}
