import {redirect} from 'next/navigation'
import {requireUser,type AppRole} from '@/lib/auth'

export const PLATFORM_ADMIN_PERMISSIONS=[
  'dashboard.view',
  'approvals.view','approvals.manage',
  'reports.view','reports.financial','reports.manage',
  'billing.view','billing.manage',
  'users.view','users.manage',
  'compliance.view','compliance.manage',
  'messages.view','messages.reply',
  'audit.view',
  'trade.view','trade.manage',
  'operations.view','operations.manage',
  'advertising.view','advertising.manage',
  'moderation.view','moderation.manage',
  'queue.view','queue.manage',
  'system.view','system.manage'
] as const

export const DELEGABLE_PLATFORM_ADMIN_PERMISSIONS=[
  'dashboard.view',
  'approvals.view','approvals.manage',
  'users.view','users.manage',
  'compliance.view','compliance.manage',
  'messages.view','messages.reply',
  'trade.view','trade.manage',
  'advertising.view','advertising.manage',
  'moderation.view','moderation.manage',
  'queue.view','queue.manage'
] as const

export type PlatformAdminPermission=typeof PLATFORM_ADMIN_PERMISSIONS[number]

export const PLATFORM_ADMIN_PERMISSION_GROUPS=[
  {title:'Genel Yönetim',description:'Operasyonel yönetim özeti ve KPI görünümü.',items:[
    ['dashboard.view','Yetki verilen yönetim kokpitini görüntüle']
  ]},
  {title:'Onaylar ve Uyum',description:'Kimlik, KYB, doğrulama ve yönetim kararları.',items:[
    ['approvals.view','Onay kuyruklarını görüntüle'],
    ['approvals.manage','Onay / red / uyuşmazlık kararı ver'],
    ['compliance.view','Kimlik, KYB ve yetki kayıtlarını görüntüle'],
    ['compliance.manage','Kimlik, KYB, yetki ve doğrulama kaydı değiştir']
  ]},
  {title:'Kullanıcılar',description:'Platform kullanıcı ve pilot erişim yönetimi.',items:[
    ['users.view','Kullanıcı ve davet kayıtlarını görüntüle'],
    ['users.manage','Kullanıcı durumu ve pilot davetlerini yönet']
  ]},
  {title:'Mesaj Merkezi',description:'Kişi ve şirketlerin yönetime mesajları.',items:[
    ['messages.view','Yönetim mesajlarını görüntüle'],
    ['messages.reply','Yönetim adına yanıtla ve görüşme durumunu değiştir']
  ]},
  {title:'Ticaret',description:'Fırsatlar ve ticaret verisi yönetimi.',items:[
    ['trade.view','Ticaret ve fırsat verilerini görüntüle'],
    ['trade.manage','Ticaret ve fırsat kayıtlarını yönet']
  ]},
  {title:'Reklam & Sponsorluk',description:'Kampanya, onay ve reklam performansı yönetimi.',items:[
    ['advertising.view','Reklam kampanyalarını ve performansını görüntüle'],
    ['advertising.manage','Kampanyaları incele, onayla ve reklam ayarlarını yönet']
  ]},
  {title:'Moderasyon & Güvenlik',description:'Küfür, hakaret, tehdit, şiddet ve taciz ihlallerini yönetin.',items:[
    ['moderation.view','Moderasyon olaylarını ve kullanıcı kısıtlarını görüntüle'],
    ['moderation.manage','Moderasyon kararlarını incele ve düzelt']
  ]},
  {title:'Sistem Kuyruğu',description:'Bekleyen, yeniden denenen ve manuel incelemeye düşen arka plan işlerini yönetin.',items:[
    ['queue.view','Sistem kuyruğu ve hata durumlarını görüntüle'],
    ['queue.manage','Kuyruktaki işleri yeniden dene veya iptal et']
  ]}
] as const

function permissionAllows(perms:string[],permission:string){
  if(perms.includes('*')||perms.includes(permission))return true
  if(permission.endsWith('.view')&&perms.includes(permission.replace('.view','.manage')))return true
  if(permission==='messages.view'&&perms.includes('messages.reply'))return true
  return false
}

export async function getPlatformAdminAccess(){
  const ctx=await requireUser({allowMfaSetup:true})
  const {data:rows,error}=await ctx.supabase.rpc('current_platform_admin_access')
  if(error)throw error
  const row=(rows as any[])?.[0]||{}
  const isOwner=!!row.is_owner
  const isDelegate=!!row.is_delegate
  const permissions=Array.isArray(row.permissions)?row.permissions as string[]:[]

  return {
    ...ctx,
    isOwner,
    isDelegate,
    permissions,
    expiresAt:row.expires_at as string|null,
    can:(permission:PlatformAdminPermission)=>isOwner||permissionAllows(permissions,permission)
  }
}

export async function requirePlatformAdmin(permission?:PlatformAdminPermission){
  const access=await getPlatformAdminAccess()
  if(!access.isOwner&&!access.isDelegate)redirect('/dashboard')
  if(permission&&!access.can(permission))redirect('/admin?error='+encodeURIComponent('Bu yönetim alanı için yetkiniz yok.'))
  return access
}

export async function requirePlatformAdminAny(permissions:PlatformAdminPermission[]){
  const access=await getPlatformAdminAccess()
  if(!access.isOwner&&!access.isDelegate)redirect('/dashboard')
  if(!access.isOwner&&!permissions.some(p=>access.can(p)))redirect('/admin?error='+encodeURIComponent('Bu yönetim alanı için yetkiniz yok.'))
  return access
}

export async function requireRoleOrPlatformPermission(roles:AppRole[],permission:PlatformAdminPermission){
  const ctx=await requireUser({allowMfaSetup:true})
  const {data:rows,error}=await ctx.supabase.rpc('current_platform_admin_access')
  if(error)throw error
  const row=(rows as any[])?.[0]||{}
  const permissions=Array.isArray(row.permissions)?row.permissions as string[]:[]
  const delegated=!!(row.is_owner||row.is_delegate)
  const permitted=!!row.is_owner||permissionAllows(permissions,permission)

  if(delegated&&permitted){
    return {...ctx,isOwner:!!row.is_owner,isDelegate:!!row.is_delegate,permissions,expiresAt:row.expires_at as string|null,can:(p:PlatformAdminPermission)=>!!row.is_owner||permissionAllows(permissions,p)}
  }

  if(roles.includes(ctx.profile.role))return {...ctx,isOwner:false,isDelegate:false,permissions:[] as string[],expiresAt:null,can:()=>false}
  redirect('/dashboard')
}

export async function requirePlatformOwner(){
  const access=await getPlatformAdminAccess()
  if(!access.isOwner)redirect('/admin?error='+encodeURIComponent('Bu alan yalnız platform sahibi içindir.'))
  return access
}


export async function requirePlatformOwnerUnlocked(){
  return requirePlatformOwner()
}
