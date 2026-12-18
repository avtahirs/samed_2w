import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import AuthShell from '@/components/AuthShell'
import { requestPasswordReset } from '@/app/actions/auth'

export default async function ForgotPassword({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const q=await searchParams
  return <AuthShell eyebrow="HESAP GÜVENLİĞİ" title="Şifreyi Yenile" description="Hesap e-postanıza güvenli bir şifre yenileme bağlantısı göndeririz." footer={<Link href="/auth/login"><b>Giriş ekranına dön</b></Link>}>
    {q.sent&&<div className="okbox">Şifre yenileme bağlantısı gönderildi. E-posta kutunuzu kontrol edin.</div>}
    {q.error&&<div className="error">{q.error}</div>}
    <ActionForm className="form auth-form" action={requestPasswordReset}>
      <label>E-posta<input name="email" type="email" autoComplete="email" required/></label>
      <button className="btn navy">Yenileme Bağlantısı Gönder</button>
    </ActionForm>
  </AuthShell>
}
