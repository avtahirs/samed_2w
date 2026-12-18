'use server'

import {createClient} from '@/lib/supabase/server'

export async function setContextHelpEnabled(enabled:boolean){
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  if(!user)return {ok:false}
  const {error}=await supabase.rpc('set_user_context_help_enabled',{p_enabled:!!enabled})
  if(error)throw error
  return {ok:true}
}
