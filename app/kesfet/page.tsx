import {redirect} from 'next/navigation'
import {createClient} from '@/lib/supabase/server'
import DiscoveryFeed from '@/components/DiscoveryFeed'

export default async function Kesfet({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const q=await searchParams
  const raw=String(q.q||'').trim()
  if(raw && (/^[KC]\d{8}$/i.test(raw)||/^w:/i.test(raw))){
    const supabase=await createClient()
    const {data}=await supabase.rpc('resolve_weondu_identity',{p_query:raw})
    const hit=(data as any[])?.[0]
    if(hit?.entity_type==='company')redirect('/sirket/'+hit.entity_id)
    if(hit?.entity_type==='user')redirect('/kullanici/'+hit.entity_id)
  }
  return <DiscoveryFeed filters={{q:q.q,type:q.type}}/>
}
