import BranchNavigator, {type BranchNavGroup} from '@/components/BranchNavigator'
import {createClient} from '@/lib/supabase/server'

function allows(perms:string[],permission:string){
  if(perms.includes('*')||perms.includes(permission))return true
  if(permission.endsWith('.view')&&perms.includes(permission.replace('.view','.manage')))return true
  if(permission==='reports.view'&&(perms.includes('reports.financial')||perms.includes('reports.manage')))return true
  if(permission==='reports.financial'&&perms.includes('reports.manage'))return true
  if(permission==='messages.view'&&perms.includes('messages.reply'))return true
  return false
}

export default async function RoleNav({role}:{role:'customer'|'provider'|'admin'}){
  const supabase=await createClient()
  if(role==='admin'){
    const {data:rows}=await supabase.rpc('current_platform_admin_access')
    const access=(rows as any[])?.[0]||{}
    const isOwner=!!access.is_owner
    const isDelegate=!!access.is_delegate
    if(!isOwner&&!isDelegate)return null
    const permissions=Array.isArray(access.permissions)?access.permissions as string[]:[]
    const can=(permission:string)=>isOwner||allows(permissions,permission)

    const groups:BranchNavGroup[]=[
      ...(isOwner?[{label:'Platform Sahibi',items:[
        {href:'/admin/platform-sahibi',label:'Platform Sahibi Merkezi',emphasis:true},
        {href:'/admin/ucretlendirme',label:'Ücretlendirme & Credit'},
        {href:'/admin/platform-sahibi/kampanyalar',label:'Kampanyalar & Teşvikler'},
        {href:'/admin/raporlar',label:'Finansal Raporlar & Gelir'},
        {href:'/admin/platform-sahibi/weondu-kimlikleri',label:'WEONDU ID Yönetimi',emphasis:true},
        {href:'/admin/yetkiler',label:'Yetki Yönetimi',emphasis:true},
        {href:'/admin/yetkiler/giris-kayitlari',label:'Yönetim Giriş Kayıtları'},
        {href:'/admin/audit',label:'Audit & Denetim'},
        {href:'/admin/sistem-ayarlari',label:'Sistem Ayarları'}
      ]}]:[]),
      {label:'Yetki Verilen Yönetim',items:[
        ...(can('dashboard.view')?[{href:'/admin',label:'Yönetim Merkezi',emphasis:true}]:[]),
        ...(can('approvals.view')?[{href:'/admin/onay-merkezi',label:'Onay Merkezi'}]:[]),
        ...(can('dashboard.view')?[{href:'/admin/traction',label:'Çekiş & KPI'}]:[]),
        ...(can('trade.view')?[{href:'/admin/firsatlar',label:'Fırsatlar'}]:[]),
        ...(can('trade.view')?[{href:'/admin/ticaret-verisi',label:'Ticaret Verisi'}]:[]),
        ...(can('advertising.view')?[{href:'/admin/reklam',label:'Reklam & Sponsorluk'}]:[]),
        ...(can('moderation.view')?[{href:'/admin/moderasyon',label:'Moderasyon & Güvenlik'}]:[]),
        ...(can('queue.view')?[{href:'/admin/kuyruk',label:'Sistem Kuyruğu'}]:[]),
        ...(can('compliance.view')?[{href:'/admin/dogrulama',label:'Doğrulama'}]:[]),
        ...(can('compliance.view')?[{href:'/admin/uyum-risk',label:'Uyum / Risk'}]:[]),
        ...(can('approvals.view')?[{href:'/admin/cases',label:'Uyuşmazlık'}]:[]),
        ...(can('users.view')?[{href:'/admin/users',label:'Kullanıcılar'}]:[]),
        ...(can('messages.view')?[{href:'/admin/mesajlar',label:'Mesaj Merkezi'}]:[]),
        {href:'/notifications',label:'Bildirimler'}
      ]}
    ] .filter(group=>group.items.length) as BranchNavGroup[]
    return <BranchNavigator title="WEONDU Yönetim Ağacı" groups={groups} variant="admin"/>
  }

  const {data:companyId}=await supabase.rpc('current_company_id')

  const groups:BranchNavGroup[]=[
    {label:'Hesabım',description:'Kişisel hesap, bildirim ve ödeme alanları',items:[
      {href:'/dashboard',label:'Hesap Özeti'},
      {href:'/notifications',label:'Bildirimler'},
      {href:'/cuzdan',label:'Cüzdan & Faturalama'},
      {href:'/admin-mesajlari',label:'Yönetime Mesaj'}
    ]},
    {label:'Keşfet & Akış',description:'Fırsatları, içerikleri ve bağlantıları bulun',items:[
      {href:'/kesfet',label:'Keşfet',emphasis:true},
      {href:'/akis',label:'Akış'},
      {href:'/connect',label:'Connect'}
    ]},
    {label:'Ticaret',description:'Talep, sunum ve teklif süreçleri',items:[
      {href:'/firsatlar',label:'Ticaret Merkezi'},
      {href:'/firsatlar/yeni?kind=goods_demand',label:'Ürün Talebi Aç'},
      {href:'/firsatlar/yeni?kind=service_demand',label:'Hizmet Talebi Aç'},
      {href:'/firsatlar/yeni?kind=goods_supply',label:'Ürün Sunumu Oluştur'},
      {href:'/firsatlar/yeni?kind=service_supply',label:'Hizmet Sunumu Oluştur'},
      {href:'/teklifler',label:'Tekliflerim'}
    ]},
    {label:'İşlemler',description:'Kabul sonrası yürütme ve onaylar',items:[
      {href:'/islemler',label:'İşlem Odaları'},
      {href:'/islemler/onay-bekleyenler',label:'Onay Bekleyenler'}
    ]},
    {label:'Şirket',description:'Şirket profili, bilgiler, ekip ve yetkiler',items:[
      ...(companyId?[{href:'/sirket/'+companyId,label:'Şirket Profili',emphasis:true,activeOn:['/sirket']}]:[]),
      {href:'/firma',label:'Şirket Merkezi',activeOn:['/firma/ekip-yetkiler','/firma/islem-politikalari','/firma/yetki-limitleri']},
      {href:'/tanitim',label:'Tanıtım & Görünürlük'}
    ]}
  ]
  return <BranchNavigator title="Hesap ve Şirket Bölümleri" groups={groups} variant="company"/>
}