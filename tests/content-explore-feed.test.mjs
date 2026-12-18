import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('Akış uses the visual explore composition rather than the old card feed',()=>{
  const page=read('app/akis/page.tsx')
  assert.match(page,/content-explore-grid/)
  assert.match(page,/Sana Özel/)
  assert.match(page,/Takip Ettiklerin/)
  assert.match(page,/Sektörüm/)
  assert.match(page,/Popüler/)
  assert.match(page,/Video/)
  assert.match(page,/public_content_explore_feed/)
  assert.match(page,/i===0\?'feature '/)
  assert.doesNotMatch(page,/\?'tall '/)
  assert.doesNotMatch(page,/className="content-feed"/)
})

test('Akış preserves the product boundary from content to commercial action',()=>{
  const page=read('app/akis/page.tsx')
  const detail=read('app/akis/[id]/page.tsx')
  assert.match(page,/İş dünyasında neler oluyor\?/)
  assert.match(page,/İçerik, bilgi, deneyim ve görünürlük burada yaşar/)
  assert.match(detail,/İÇERİKTEN FIRSATA/)
  assert.match(detail,/İlgili Fırsatı Gör/)
  assert.match(detail,/İş İlanını Gör/)
})

test('Akış supports save follow and dedicated post detail',()=>{
  const page=read('app/akis/page.tsx')
  const detail=read('app/akis/[id]/page.tsx')
  const actions=read('app/actions/content.ts')
  assert.match(page,/toggleContentSave/)
  assert.match(page,/href=\{'\/akis\/'\+p\.id\}/)
  assert.match(detail,/toggleContentSave/)
  assert.match(detail,/toggleContentFollow/)
  assert.match(actions,/toggle_content_follow/)
})

test('Akış explore design has responsive mosaic rules',()=>{
  const css=read('app/globals.css')
  assert.match(css,/\.content-explore-grid\{/)
  assert.match(css,/\.content-explore-tile\.feature\{grid-column:span 2;grid-row:auto;min-height:220px\}/)
  assert.doesNotMatch(css,/\.content-explore-tile\.tall/)
  assert.match(css,/min-height:155px/)
  assert.match(css,/grid-auto-flow:dense/)
  assert.match(css,/@media\(max-width:760px\)/)
  assert.match(css,/\.content-detail-card/)
})


test('Akış quick actions never inject visible success boxes or reshuffle for-you ranking',()=>{
  const page=read('app/akis/page.tsx')
  const css=read('app/globals.css')
  const migration=read('supabase/migrations/146_content_explore_stable_order.sql')
  assert.match(page,/showFeedback=\{false\}/)
  assert.match(css,/\.content-explore-quick-actions \.okbox/)
  assert.match(css,/display:none!important/)
  assert.doesNotMatch(migration,/for_you'\)='for_you' then r\.is_followed::int/)
  assert.doesNotMatch(migration,/for_you'\)='for_you' then r\.save_count/)
  assert.match(migration,/r\.published_at desc,\s*r\.id asc/)
})


test('Akış social engagement is wired end to end',()=>{
  const page=read('app/akis/page.tsx')
  const detail=read('app/akis/[id]/page.tsx')
  const actions=read('app/actions/content.ts')
  const css=read('app/globals.css')
  assert.match(page,/public_content_engagement/)
  assert.match(page,/toggleContentLike/)
  assert.match(page,/#yorumlar/)
  assert.match(page,/#gonder/)
  assert.match(detail,/createContentComment/)
  assert.match(detail,/updateContentComment/)
  assert.match(detail,/deleteContentComment/)
  assert.match(detail,/sendContentPost/)
  assert.match(detail,/reportContentPost/)
  assert.match(detail,/content_share_recipients/)
  assert.match(actions,/toggle_content_like/)
  assert.match(actions,/create_content_comment/)
  assert.match(actions,/send_content_post/)
  assert.match(actions,/report_content_post/)
  assert.match(css,/\.content-social-panel/)
})
