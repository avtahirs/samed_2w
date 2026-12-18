import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import { adminSetMarketPostStatus } from '@/app/actions/core'
import { requirePlatformAdmin } from '@/lib/platform-admin'
import { fmtDate } from '@/lib/utils'
import IdentityNameServer from '@/components/IdentityNameServer'

const kindLabel:Record<string,string>={goods_demand:'Ürün Talebi',goods_supply:'Ürün Sunumu',service_demand:'Hizmet Talebi',service_supply:'Hizmet Sunumu'}

export default async function AdminOpportunities(){
  const {supabase,can}=await requirePlatformAdmin('trade.view')
  const canManage=can('trade.manage')
  const {data:rows}=await supabase.from('market_posts').select('*,companies(name,city)').order('created_at',{ascending:false}).limit(300)
  return <main className={"wrap "+(!canManage?"admin-readonly":"")}>
    <RoleNav role="admin"/>{!canManage&&<div className="notice admin-readonly-notice"><b>Salt okunur erişim.</b> Bu alandaki yönetim işlemleri için ayrıca işlem yetkisi gerekir.</div>}
    <div className="pagehead"><div><div className="eyebrow">WEONDU Yönetim</div><h1>Fırsatlar</h1><p className="muted">Ürün ve hizmet talep/sunum kayıtlarını izleyin ve gerektiğinde askıya alın.</p></div></div>
    <div className="card"><table className="table"><thead><tr><th>Tür</th><th>Firma</th><th>Başlık</th><th>Şehir</th><th>Durum</th><th>Tarih</th><th>İşlem</th></tr></thead>
    <tbody>{rows?.map((p:any)=><tr key={p.id}>
      <td>{kindLabel[p.kind]||p.kind}</td><td><IdentityNameServer name={p.companies?.name||'Şirket'} entityType="company" entityId={p.companies?.id||p.company_id} className="compact"/></td><td><a href={'/firsatlar/'+p.id}><b>{p.title}</b></a></td><td>{p.city}</td><td><StatusBadge status={p.status}/></td><td>{fmtDate(p.created_at)}</td>
      <td>{canManage&&['active','suspended'].includes(p.status)&&<ActionForm action={adminSetMarketPostStatus} confirmMessage={p.status==='active'?'Bu fırsatı askıya almak istediğinizden emin misiniz?':undefined}><input type="hidden" name="post_id" value={p.id}/><input type="hidden" name="status" value={p.status==='active'?'suspended':'active'}/><button className={p.status==='active'?'btn danger':'btn secondary'}>{p.status==='active'?'Askıya Al':'Yeniden Aç'}</button></ActionForm>}</td>
    </tr>)}</tbody></table></div>
  </main>
}
