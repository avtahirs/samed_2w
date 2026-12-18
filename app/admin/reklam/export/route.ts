import {getPlatformAdminAccess} from '@/lib/platform-admin'

function csvCell(value:unknown){
  const s=String(value??'').replace(/"/g,'""')
  return '"'+s+'"'
}

export async function GET(){
  const {supabase,isOwner,isDelegate,can}=await getPlatformAdminAccess()
  if(!isOwner&&!isDelegate)return new Response('Yetkisiz',{status:403})
  if(!can('advertising.view'))return new Response('Yetkisiz',{status:403})

  const [{data:campaigns},{data:events},{data:revenue}]=await Promise.all([
    supabase.from('ad_campaigns').select('*').order('created_at',{ascending:false}).limit(10000),
    supabase.from('ad_events').select('*').order('created_at',{ascending:false}).limit(50000),
    supabase.from('platform_revenue_events').select('*').eq('revenue_type','advertising').order('occurred_at',{ascending:false}).limit(10000)
  ])

  const rows:string[]=[]
  rows.push(['Kayıt','Zaman','Kampanya ID','Ürün','Sahip Türü','Kampanya','Durum','Hedef','Yerleşim','Bütçe Credit','Rezerv Credit','Harcanan Credit','İade Credit','Olay','Ülke','Şehir','Sektör','Gelir Türü','Gelir Alt Türü','Tutar','Para Birimi','Açıklama'].map(csvCell).join(','))
  for(const c of campaigns||[])rows.push([
    'Kampanya',c.created_at,c.id,c.product_code,c.owner_kind,c.name,c.status,c.objective,
    (c.placements||[]).join(' | '),c.budget_credits,c.charged_credits,c.spent_credits,c.refunded_credits,'','','','','','','','',''
  ].map(csvCell).join(','))
  const byId=new Map((campaigns||[]).map((c:any)=>[c.id,c]))
  for(const e of events||[]){
    const c:any=byId.get(e.campaign_id)
    rows.push([
      'Olay',e.created_at,e.campaign_id,c?.product_code||'',c?.owner_kind||'',c?.name||'',c?.status||'',c?.objective||'',
      e.surface,c?.budget_credits||'',c?.charged_credits||'',e.charged_credits||0,c?.refunded_credits||'',
      e.event_type,e.viewer_country||'',e.viewer_city||'',e.viewer_sector||'','','','','',''
    ].map(csvCell).join(','))
  }
  for(const r of revenue||[]){
    const c:any=byId.get(r.advertising_campaign_id)
    rows.push([
      'Gelir',r.occurred_at,r.advertising_campaign_id||'',r.revenue_subtype||c?.product_code||'',
      c?.owner_kind||'',c?.name||'',c?.status||'',c?.objective||'',
      c?.placements?.join(' | ')||'','','','','','','','','',
      r.revenue_type,r.revenue_subtype||'',r.amount,r.currency,r.description||''
    ].map(csvCell).join(','))
  }
  return new Response('\uFEFF'+rows.join('\n'),{headers:{
    'content-type':'text/csv; charset=utf-8',
    'content-disposition':'attachment; filename="weondu-reklam-raporu.csv"',
    'cache-control':'no-store'
  }})
}
