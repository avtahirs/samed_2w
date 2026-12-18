import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('global system health banner polls the deep health endpoint',()=>{
  const banner=read('components/SystemHealthBanner.tsx')
  const layout=read('app/layout.tsx')
  assert.match(banner,/\/api\/health\/deep/)
  assert.match(banner,/setInterval\(\(\)=>void check\(\),60000\)/)
  assert.match(banner,/window\.addEventListener\('online',onOnline\)/)
  assert.match(layout,/SystemHealthBanner/)
})

test('health banner distinguishes outage from degraded background processing',()=>{
  const banner=read('components/SystemHealthBanner.tsx')
  assert.match(banner,/outage=!health\.ok/)
  assert.match(banner,/Ana ticari işlemler çalışmaya devam eder/)
  assert.match(banner,/aynı düğmeye art arda basmayın/)
})

test('health banner does not expose internal queue details',()=>{
  const banner=read('components/SystemHealthBanner.tsx')
  assert.doesNotMatch(banner,/queue_backlog|last_error|payload|user_id|company_id/)
})
