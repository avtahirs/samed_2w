import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import {signOut} from '@/app/actions/auth'
import {createClient} from '@/lib/supabase/server'
import GlobalSearch from '@/components/GlobalSearch'
import LanguageSwitcher from '@/components/LanguageSwitcher'
import {t,type Locale} from '@/lib/i18n'

function HeaderIcon({kind}:{kind:'message'|'notification'}){
  if(kind==='message')return <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3.75 5.75h16.5v12.5H3.75z"/><path d="m4.5 6.5 7.5 6 7.5-6"/></svg>
  return <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M18 9a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9"/><path d="M10 21h4"/></svg>
}

export default async function BrandHeader({locale='tr'}:{locale?:Locale}){
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()

  let unreadNotifications=0
  let unreadMessages=0
  let messageHref='/admin-mesajlari'

  if(user){
    const [{data:adminRows},{count:notificationCount},{data:threads}]=await Promise.all([
      supabase.rpc('current_platform_admin_access'),
      supabase.from('notifications').select('id',{count:'exact',head:true}).eq('user_id',user.id).is('read_at',null),
      supabase.from('admin_message_threads')
        .select('last_user_message_at,last_admin_message_at,last_user_read_at,last_admin_read_at')
        .order('updated_at',{ascending:false})
        .limit(250)
    ])
    unreadNotifications=notificationCount||0
    const access=(adminRows as any[])?.[0]
    const permissions=(access?.permissions||[]) as string[]
    const canManageMessages=!!access?.is_owner||(
      !!access?.is_delegate&&(permissions.includes('*')||permissions.includes('messages.view'))
    )
    messageHref=canManageMessages?'/admin/mesajlar':'/admin-mesajlari'
    unreadMessages=(threads||[]).filter((row:any)=>canManageMessages
      ?!!row.last_user_message_at&&(!row.last_admin_read_at||new Date(row.last_user_message_at)>new Date(row.last_admin_read_at))
      :!!row.last_admin_message_at&&(!row.last_user_read_at||new Date(row.last_admin_message_at)>new Date(row.last_user_read_at))
    ).length
  }

  const badge=(count:number)=>count>99?'99+':String(count)

  return <header className="brand-header">
    <div className="wrap brand-header-inner">
      <Link href="/kesfet" className="brand-lockup" aria-label={t(locale,'header.home')}>
        <img src="/brand/weondu-logo.png" alt="WEONDU — Content Into Opportunity" className="weondu-logo"/>
      </Link>

      <GlobalSearch locale={locale}/>

      <nav className="brand-header-nav brand-header-nav-minimal" aria-label={t(locale,'header.mainMenu')}>
        {user
          ?<Link href="/dashboard" className="global-nav-link">{locale==='tr'?'Hesabım':'My Account'}</Link>
          :<Link href="/auth/login" className="global-nav-link">{t(locale,'header.signIn')}</Link>}
        <Link href="/kesfet" className="global-nav-link">{t(locale,'nav.discover')}</Link>
        <Link href="/akis" className="global-nav-link">{t(locale,'nav.feed')}</Link>

        <LanguageSwitcher locale={locale}/>

        {user&&<>
          <Link
            href={messageHref}
            className={'header-status-link '+(unreadMessages?'has-unread':'')}
            aria-label={(locale==='tr'?'Mesajlar':'Messages')+(unreadMessages?' · '+unreadMessages+' yeni':'')}
            title={locale==='tr'?'Mesajlar':'Messages'}
          >
            <HeaderIcon kind="message"/>
            {unreadMessages>0&&<span className="header-status-badge">{badge(unreadMessages)}</span>}
          </Link>
          <Link
            href="/notifications"
            className={'header-status-link '+(unreadNotifications?'has-unread':'')}
            aria-label={(locale==='tr'?'Bildirimler':'Notifications')+(unreadNotifications?' · '+unreadNotifications+' yeni':'')}
            title={locale==='tr'?'Bildirimler':'Notifications'}
          >
            <HeaderIcon kind="notification"/>
            {unreadNotifications>0&&<span className="header-status-badge">{badge(unreadNotifications)}</span>}
          </Link>
          <ActionForm action={signOut} className="header-signout-form">
            <button className="header-compact-signout">{t(locale,'header.signOut')}</button>
          </ActionForm>
        </>}
      </nav>
    </div>
  </header>
}
