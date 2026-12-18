import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import {isLocale,t} from '../lib/i18n.ts'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('WEONDU Phase 1 supports only Turkish and English',()=>{
  assert.equal(isLocale('tr'),true)
  assert.equal(isLocale('en'),true)
  assert.equal(isLocale('ar'),false)
  assert.equal(t('tr','nav.discover'),'Keşfet')
  assert.equal(t('en','nav.discover'),'Discover')
})

test('language choice is persisted in cookie and authenticated profile',()=>{
  const action=read('app/actions/locale.ts')
  const migration=read('supabase/migrations/156_user_preferred_language.sql')
  assert.match(action,/LOCALE_COOKIE/)
  assert.match(action,/set_preferred_language/)
  assert.match(migration,/preferred_language text not null default 'tr'/)
  assert.match(migration,/p_language not in \('tr','en'\)/)
})

test('global chrome exposes TR EN switch and locale-aware html',()=>{
  const layout=read('app/layout.tsx')
  const header=read('components/BrandHeader.tsx')
  const switcher=read('components/LanguageSwitcher.tsx')
  assert.match(layout,/getLocale/)
  assert.match(layout,/<html lang=\{locale\}>/)
  assert.match(header,/LanguageSwitcher/)
  assert.match(switcher,/>TR</)
  assert.match(switcher,/>EN</)
})
