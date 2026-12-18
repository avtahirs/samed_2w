import {NextResponse} from 'next/server'
import {createClient} from '@/lib/supabase/server'

export const dynamic='force-dynamic'

export async function GET(){
  try{
    const supabase=await createClient()
    const {data,error}=await supabase.rpc('public_system_health')
    if(error)throw error
    const health=(data||{}) as Record<string,unknown>
    const ok=health.ok===true
    return NextResponse.json(
      {
        ok,
        service:'weondu-core',
        database:health.database===true,
        queue_worker:health.queue_worker===true,
        degraded:health.degraded===true,
        manual_attention:health.manual_attention===true,
        heartbeat_age_seconds:Number(health.heartbeat_age_seconds??999999),
        checked_at:health.checked_at||new Date().toISOString()
      },
      {
        status:ok?200:503,
        headers:{'Cache-Control':'no-store, max-age=0'}
      }
    )
  }catch{
    return NextResponse.json(
      {
        ok:false,
        service:'weondu-core',
        database:false,
        queue_worker:false,
        degraded:true,
        manual_attention:true,
        checked_at:new Date().toISOString()
      },
      {
        status:503,
        headers:{'Cache-Control':'no-store, max-age=0'}
      }
    )
  }
}
