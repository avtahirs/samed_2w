'use server'

import {cookies} from 'next/headers'
import {redirect} from 'next/navigation'
import {createClient} from '@/lib/supabase/server'
import {isLocale,LOCALE_COOKIE} from '@/lib/i18n'

function safeReturnPath(value:FormDataEntryValue|null){
  const raw=String(value||'/').trim()
  if(!raw.startsWith('/')||raw.startsWith('//')||raw.includes('\\'))return '/'
  return raw
}

export async function setLanguage(formData:FormData){
  const language=String(formData.get('language')||'')
  if(!isLocale(language))redirect('/')

  const cookieStore=await cookies()
  cookieStore.set(LOCALE_COOKIE,language,{
    httpOnly:false,
    sameSite:'lax',
    secure:process.env.NODE_ENV==='production',
    path:'/',
    maxAge:60*60*24*365
  })

  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  if(user){
    const {error}=await supabase.rpc('set_preferred_language',{p_language:language})
    if(error)throw error
  }

  redirect(safeReturnPath(formData.get('return_to')))
}
