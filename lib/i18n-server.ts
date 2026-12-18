import {cookies} from 'next/headers'
import {createClient} from '@/lib/supabase/server'
import {DEFAULT_LOCALE,LOCALE_COOKIE,isLocale,type Locale} from '@/lib/i18n'

export async function getLocale():Promise<Locale>{
  const cookieStore=await cookies()
  const cookieLocale=cookieStore.get(LOCALE_COOKIE)?.value
  if(isLocale(cookieLocale))return cookieLocale

  try{
    const supabase=await createClient()
    const {data:{user}}=await supabase.auth.getUser()
    if(user){
      const {data:profile}=await supabase
        .from('profiles')
        .select('preferred_language')
        .eq('id',user.id)
        .maybeSingle()
      if(isLocale(profile?.preferred_language))return profile.preferred_language
    }
  }catch{}

  return DEFAULT_LOCALE
}
