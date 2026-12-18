import { NextResponse } from 'next/server'
import { createClient } from '@/lib/supabase/server'
import { appOrigin, authDestination } from '@/lib/security'
export async function GET(request: Request){
  const url=new URL(request.url)
  const code=url.searchParams.get('code')
  const token_hash=url.searchParams.get('token_hash')
  const type=url.searchParams.get('type')
  const origin=appOrigin()
  const supabase=await createClient()
  let error:{message:string}|null=null
  if(token_hash && (type==='email'||type==='recovery')) {
    ;({error}=await supabase.auth.verifyOtp({token_hash,type}))
  } else if(code) {
    ;({error}=await supabase.auth.exchangeCodeForSession(code))
  } else { error={message:'Geçersiz doğrulama bağlantısı'} }
  if(error) return NextResponse.redirect(new URL('/auth/login?error='+encodeURIComponent('Doğrulama başarısız. Yeni bir bağlantı isteyin.'),origin))
  const destination=type==='recovery'?'/auth/update-password':authDestination(url.searchParams.get('next'))
  return NextResponse.redirect(new URL(destination,origin))
}
