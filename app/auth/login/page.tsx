import Link from 'next/link'
import AuthShell from '@/components/AuthShell'
import EmailOtpLogin from '@/components/EmailOtpLogin'

export default async function Login({ searchParams }:{ searchParams:Promise<Record<string,string|undefined>> }){
  const q=await searchParams
  return <AuthShell eyebrow="WEONDU HESABI" title="Giriş Yap" description="E-posta adresinize gelen güvenli bağlantı ile giriş yapın." footer={<span>Hesabınız yok mu? <Link href="/auth/signup"><b>Hesap Aç</b></Link></span>}>
    {q.error&&<div className="error">{q.error}</div>}
    {q.created&&<div className="okbox">Hesabınız oluşturuldu. Giriş bağlantısı isteyebilirsiniz.</div>}
    <EmailOtpLogin/>
  </AuthShell>
}
