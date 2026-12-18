'use client'

import Link from 'next/link'
import {usePathname} from 'next/navigation'
import {t,type Locale} from '@/lib/i18n'

export default function CockpitSwitch({
  businessHref,
  showManagement=false,
  managementHref='/admin',
  locale='tr'
}:{
  businessHref:string
  showManagement?:boolean
  managementHref?:string
  locale?:Locale
}){
  const pathname=usePathname()
  const managementActive=pathname==='/admin'||pathname.startsWith('/admin/')
  const workActive=pathname==='/work'||pathname.startsWith('/work/')
  const businessActive=!managementActive&&!workActive

  return <div className="cockpit-switch" aria-label={t(locale,'cockpit.areas')}>
    <Link href={businessHref} className={'cockpit-tab '+(businessActive?'active':'')}>BUSINESS</Link>
    <Link href="/work" className={'cockpit-tab '+(workActive?'active':'')}>WORK</Link>
    {showManagement&&<Link href={managementHref} className={'cockpit-tab '+(managementActive?'active':'')}>{t(locale,'cockpit.management')}</Link>}
  </div>
}
