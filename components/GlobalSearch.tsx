'use client'

import {usePathname} from 'next/navigation'
import {t,type Locale} from '@/lib/i18n'

export default function GlobalSearch({locale='tr'}:{locale?:Locale}){
  const pathname=usePathname()
  const workActive=pathname==='/work'||pathname.startsWith('/work/')
  return <form className="global-search" method="get" action={workActive?'/work':'/kesfet'}>
    <span aria-hidden="true">⌕</span>
    <input
      name="q"
      aria-label={t(locale,'search.aria')}
      placeholder={t(locale,workActive?'search.work':'search.business')}
    />
  </form>
}
