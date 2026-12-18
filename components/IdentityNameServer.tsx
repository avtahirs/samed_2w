import IdentityName from '@/components/IdentityName'
import {createClient} from '@/lib/supabase/server'

export default async function IdentityNameServer({
  name,entityType,entityId,className=''
}:{
  name:string
  entityType:'user'|'company'
  entityId?:string|null
  className?:string
}){
  let imageUrl:string|null=null
  if(entityId){
    const supabase=await createClient()
    const {data}=await supabase.rpc('public_identity_media',{
      p_target_type:entityType,
      p_target:entityId
    })
    const row=(data as any[])?.[0]
    if(row?.image_path){
      imageUrl=supabase.storage.from('profile-media').getPublicUrl(row.image_path).data.publicUrl
    }
  }
  return <IdentityName name={name} imageUrl={imageUrl} kind={entityType==='company'?'company':'person'} className={className}/>
}
