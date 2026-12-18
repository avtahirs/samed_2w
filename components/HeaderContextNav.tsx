'use client'

import Link from 'next/link'
import {usePathname} from 'next/navigation'
import {t,type Locale} from '@/lib/i18n'

export default function HeaderContextNav({role,locale='tr',hasCompanyContext=false}:{role:string|null,locale?:Locale,hasCompanyContext?:boolean}){
  const pathname=usePathname()
  const workActive=pathname==='/work'||pathname.startsWith('/work/')

  return <>
    {workActive
      ?<>
        <Link href="/work" className="discover-link">{t(locale,'nav.jobs')}</Link>
        <Link href="/akis" className="header-icon-link">{t(locale,'nav.feed')}</Link>
      </>
      :<>
        <Link href="/kesfet" className="discover-link">{t(locale,'nav.discover')}</Link>
        <Link href="/akis" className="discover-link">{t(locale,'nav.feed')}</Link>
        {hasCompanyContext&&<Link href="/firsatlar" className="discover-link">{t(locale,'nav.trade')}</Link>}
        {hasCompanyContext&&<Link href="/islemler" className="discover-link">{t(locale,'nav.operations')}</Link>}
        {hasCompanyContext&&<Link href="/firsatlar/yeni?kind=goods_demand" className="header-action">{t(locale,'nav.createDemand')}</Link>}
      </>}
    {hasCompanyContext&&<Link href="/connect" className="header-icon-link">{t(locale,'nav.connect')}</Link>}
    {role&&<Link href="/notifications" className="header-icon-link">{t(locale,'nav.notifications')}</Link>}
  </>
}
