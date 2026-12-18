export type ModerationDecision='allow'|'revise'|'block'|'review'|'restricted'

type ModerationResult={
  decision?:ModerationDecision
  category?:string|null
  severity?:number
  user_message?:string
  restricted_until?:string|null
}

export async function enforceUserTextModeration(
  supabase:any,
  surface:string,
  parts:Array<string|null|undefined>
){
  const text=parts.map(x=>String(x||'').trim()).filter(Boolean).join('\n')
  if(!text)return

  const {data,error}=await supabase.rpc('moderate_and_record_user_text',{
    p_surface:surface,
    p_text:text
  })
  if(error)throw error

  const result=(data||{}) as ModerationResult
  if(result.decision&&result.decision!=='allow'){
    throw new Error(result.user_message||'Bu içerik WEONDU iletişim kurallarına uygun değil.')
  }
}
