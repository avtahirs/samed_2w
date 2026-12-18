import {requirePlatformOwnerUnlocked} from '@/lib/platform-admin'

function csvCell(value:unknown){
  const s=String(value??'').replace(/"/g,'""')
  return '"'+s+'"'
}

export async function GET(){
  const {supabase}=await requirePlatformOwnerUnlocked()
  const [{data:sessions},{data:audit}]=await Promise.all([
    supabase.from('platform_admin_access_sessions').select('*').order('entered_at',{ascending:false}).limit(5000),
    supabase.from('audit_logs').select('actor_id,action,entity_type,entity_id,created_at').order('created_at',{ascending:false}).limit(10000)
  ])
  const ids=[...new Set([...(sessions||[]).map((x:any)=>x.user_id),...(audit||[]).map((x:any)=>x.actor_id).filter(Boolean)])]
  const {data:people}=ids.length?await supabase.from('profiles').select('id,full_name').in('id',ids):{data:[] as any[]}
  const names=new Map((people||[]).map((x:any)=>[x.id,x.full_name||x.id]))

  const rows:string[]=[]
  rows.push(['Tür','Zaman','Kişi','İşlem','Kayıt Türü','Kayıt ID','Oturum'].map(csvCell).join(','))
  for(const x of sessions||[])rows.push([
    'Yönetim Girişi',x.entered_at,names.get(x.user_id)||x.user_id,'panel_entered','platform_admin','',x.session_id
  ].map(csvCell).join(','))
  for(const x of audit||[])rows.push([
    'İşlem',x.created_at,x.actor_id?(names.get(x.actor_id)||x.actor_id):'Sistem',x.action,x.entity_type,x.entity_id||'',''
  ].map(csvCell).join(','))

  const body='\uFEFF'+rows.join('\n')
  return new Response(body,{headers:{
    'content-type':'text/csv; charset=utf-8',
    'content-disposition':'attachment; filename="weondu-yonetim-denetim.csv"',
    'cache-control':'no-store'
  }})
}
