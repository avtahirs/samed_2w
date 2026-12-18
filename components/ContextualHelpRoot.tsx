import HelpProvider from '@/components/HelpProvider'
import {createClient} from '@/lib/supabase/server'

export default async function ContextualHelpRoot({children}:{children:React.ReactNode}){
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  let enabled=true
  if(user){
    const {data}=await supabase.from('user_ui_preferences')
      .select('context_help_enabled')
      .eq('user_id',user.id)
      .maybeSingle()
    if(typeof data?.context_help_enabled==='boolean')enabled=data.context_help_enabled
  }
  return <HelpProvider initialEnabled={enabled} signedIn={!!user}>{children}</HelpProvider>
}
