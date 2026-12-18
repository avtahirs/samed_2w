import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('contextual help is global, dismissible and persistent',()=>{
  const provider=read('components/HelpProvider.tsx')
  const root=read('components/ContextualHelpRoot.tsx')
  const layout=read('app/layout.tsx')
  const migration=read('supabase/migrations/154_contextual_help_preferences.sql')
  assert.match(provider,/Açıklamaları Kapat/)
  assert.match(provider,/Açıklamaları Aç/)
  assert.match(provider,/localStorage\.setItem\('weondu\.contextHelp'/)
  assert.match(provider,/setContextHelpEnabled/)
  assert.match(root,/user_ui_preferences/)
  assert.match(layout,/ContextualHelpRoot/)
  assert.match(migration,/context_help_enabled boolean not null default true/)
})

test('contextual help supports hover concepts and route guidance',()=>{
  const provider=read('components/HelpProvider.tsx')
  const catalog=read('lib/help-catalog.ts')
  assert.match(provider,/mouseover/)
  assert.match(provider,/focusin/)
  assert.match(provider,/inferredKey/)
  assert.match(catalog,/Business Ana Panel/)
  assert.match(catalog,/WEONDU Work/)
  assert.match(catalog,/Faturalama Yönetimi/)
  assert.match(catalog,/İşlem Odası/)
})

test('account settings exposes help preference control',()=>{
  const settings=read('app/settings/page.tsx')
  const toggle=read('components/HelpSettingsToggle.tsx')
  assert.match(settings,/HelpSettingsToggle/)
  assert.match(toggle,/Açıklamaları Kapat/)
})
