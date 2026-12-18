import ActionForm from '@/components/ActionForm'
import AuthShell from '@/components/AuthShell'
import { updatePassword } from '@/app/actions/auth'
import { requireUser } from '@/lib/auth'

export default async function UpdatePassword({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const q=await searchParams
  await requireUser()
  return <AuthShell eyebrow="HESAP GÜVENLİĞİ" title="Yeni Şifre Belirle" description="En az 8 karakterden oluşan yeni şifrenizi iki kez girin.">
    {q.error&&<div className="error">{q.error}</div>}
    <ActionForm className="form auth-form" action={updatePassword}>
      <label>Yeni şifre<input name="password" type="password" minLength={8} autoComplete="new-password" required/></label>
      <label>Yeni şifre tekrar<input name="confirm_password" type="password" minLength={8} autoComplete="new-password" required/></label>
      <button className="btn navy">Şifreyi Güncelle</button>
    </ActionForm>
  </AuthShell>
}
