import RoleNav from '@/components/RoleNav'
import OpportunityComposer from '@/components/OpportunityComposer'
import {createMarketPost} from '@/app/actions/core'
import {requireCompanyUser} from '@/lib/auth'

const kindTitle:Record<string,string>={
  goods_demand:'Ürün Arıyorum',
  goods_supply:'Sunum Oluştur',
  service_demand:'Hizmet Arıyorum',
  service_supply:'Hizmet Sunuyorum'
}

export default async function NewOpportunity({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const q=await searchParams
  const {supabase,profile,companyId}=await requireCompanyUser()

  const selected=['goods_demand','goods_supply','service_demand','service_supply'].includes(q.kind||'')?q.kind!:'goods_demand'
  const [{data:company},{data:propertyGateRows}]=await Promise.all([
    supabase.from('companies').select('city').eq('id',companyId).maybeSingle(),
    supabase.rpc('property_trade_gate_snapshot',{p_action:'publish'})
  ])
  const propertyGate=(propertyGateRows as any[])?.[0]||null

  return <main className="wrap opportunity-create-page">
    <RoleNav role={profile.role}/>
    <div className="pagehead composer-pagehead">
      <div>
        <div className="eyebrow">CONTENT INTO OPPORTUNITY</div>
        <h1>{kindTitle[selected]}</h1>
        <p className="muted">Ürün, hizmet, satın alma ihtiyacı veya ticari fırsatı yapılandırılmış biçimde yayınlayın. Medya, ticari model ve doğrulama bilgileri tek kayıtta birleşsin.</p>
      </div>
    </div>
    <OpportunityComposer action={createMarketPost} initialKind={selected} initialCity={company?.city||'İstanbul'} propertyGate={propertyGate}/>
  </main>
}
