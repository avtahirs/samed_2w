'use client'

import {usePathname,useSearchParams} from 'next/navigation'
import {setLanguage} from '@/app/actions/locale'
import type {Locale} from '@/lib/i18n'

export default function LanguageSwitcher({locale}:{locale:Locale}){
  const pathname=usePathname()||'/'
  const search=useSearchParams()
  const query=search.toString()
  const returnTo=pathname+(query?'?'+query:'')

  return <form className="language-switcher" action={setLanguage} aria-label="Language / Dil">
    <input type="hidden" name="return_to" value={returnTo}/>
    <button type="submit" name="language" value="tr" className={locale==='tr'?'active':''} aria-pressed={locale==='tr'}>TR</button>
    <span aria-hidden="true">|</span>
    <button type="submit" name="language" value="en" className={locale==='en'?'active':''} aria-pressed={locale==='en'}>EN</button>
  </form>
}
