import test from 'node:test'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'

const read=(path)=>readFileSync(new URL('../'+path,import.meta.url),'utf8')

test('WEONDU unified design system exposes common product tokens',()=>{
  const css=read('app/globals.css')
  assert.match(css,/WEONDU UNIFIED PRODUCT DESIGN SYSTEM/)
  for(const token of ['--weondu-navy','--weondu-gold','--weondu-canvas','--weondu-surface','--weondu-border']){
    assert.match(css,new RegExp(token))
  }
})

test('primary product areas share one hero grammar',()=>{
  const css=read('app/globals.css')
  assert.match(css,/\.platform-hero,\n\.work-hero,\n\.content-hero,\n\.demand-hero/)
  assert.match(css,/linear-gradient\(120deg,#071a35/)
})

test('button semantics remain visually distinct',()=>{
  const css=read('app/globals.css')
  assert.match(css,/\.btn\.gold,\.btn-primary/)
  assert.match(css,/\.btn\.navy,\.btn-secondary/)
  assert.match(css,/\.btn\.ghost,\.btn\.secondary,\.btn-tertiary/)
  assert.match(css,/\.btn\.danger,\.btn-danger/)
})

test('Discover uses the common command-center composition',()=>{
  const discover=read('components/DiscoveryFeed.tsx')
  assert.match(discover,/discover-command-center/)
  assert.match(discover,/discover-welcome/)
  assert.match(discover,/discover-kpis/)
  assert.match(discover,/discover-chipbar/)
})

test('Trade exposes primary and secondary creation actions',()=>{
  const trade=read('app/firsatlar/page.tsx')
  assert.match(trade,/demand-cta primary/)
  assert.match(trade,/demand-cta secondary/)
})

test('Trade lanes use the shared design system',()=>{
  const css=read('app/globals.css')
  const trade=read('app/firsatlar/page.tsx')
  assert.match(css,/\.trade-lanes/)
  assert.match(css,/\.trade-lane/)
  assert.match(trade,/trade-lanes/)
})


test('footer uses the approved WEONDU logo and does not repeat primary navigation',()=>{
  const footer=read('components/BrandFooter.tsx')
  const css=read('app/globals.css')
  assert.match(footer,/src="\/brand\/weondu-logo\.png"/)
  assert.doesNotMatch(footer,/href="\/kesfet"/)
  assert.doesNotMatch(footer,/href="\/akis"/)
  assert.doesNotMatch(footer,/href="\/work"/)
  assert.match(footer,/href="\/legal\/privacy"/)
  assert.doesNotMatch(css,/\.footer-weondu-logo\{[^}]*filter:/)
})


test('yardım cüzdan ve ücretlendirme yüzeyleri okunurluk-densite dengesini korur',()=>{
  const css=read('app/globals.css')
  assert.match(css,/WEONDU READABILITY STANDARD V1/)
  assert.match(css,/--font-body-lg:16px/)
  assert.match(css,/\.context-help-tooltip\{[\s\S]*width:min\(300px/)
  assert.match(css,/\.context-help-tooltip p\{[\s\S]*font-size:13\.5px/)
  assert.match(css,/\.wallet-page \.payment-method-card\{[\s\S]*min-height:104px/)
  assert.match(css,/\.wallet-owner-card \.form label,[\s\S]*font-size:var\(--font-body-md\)/)
  assert.match(css,/\.pricing-card>p,[\s\S]*font-size:var\(--font-body-sm\)/)
  assert.match(css,/\.admin-billing-page \.payment-method-card\{[\s\S]*min-height:104px/)
  assert.match(css,/\.form input,[\s\S]*font-size:var\(--font-body-lg\)/)
})

test('premium UI typography is bundled and applied consistently',()=>{
  const layout=read('app/layout.tsx')
  const css=read('app/globals.css')
  assert.match(layout,/Manrope/)
  assert.match(layout,/--font-weondu-ui/)
  assert.match(css,/WEONDU PREMIUM TYPOGRAPHY/)
  assert.match(css,/--weondu-ui-font:var\(--font-weondu-ui,/)
  assert.match(css,/\.global-nav-link,[\s\S]*\.btn,[\s\S]*font-family:var\(--weondu-ui-font\)/)
})


test('no legacy Arial overrides remain in the product UI',()=>{
  const css=read('app/globals.css')
  assert.doesNotMatch(css,/font-family:Arial,Helvetica,sans-serif/)
  assert.doesNotMatch(css,/font-family:"Aptos"/)
})


test('navigation hierarchy uses one readable type scale',()=>{
  const css=read('app/globals.css')
  assert.match(css,/WEONDU NAVIGATION TYPOGRAPHY STANDARD/)
  assert.match(css,/--nav-title-size:16px/)
  assert.match(css,/--nav-group-size:14px/)
  assert.match(css,/--nav-item-size:13px/)
  assert.match(css,/--nav-description-size:11\.5px/)
  assert.match(css,/\.branch-tree-copy b\{[\s\S]*font-size:var\(--nav-group-size\)/)
  assert.match(css,/\.branch-tree-link\{[\s\S]*font-size:var\(--nav-item-size\)/)
  assert.match(css,/\.section-nav nav a\{[\s\S]*font-size:var\(--nav-item-size\)/)
})


test('dashboard typography never falls back to browser serif',()=>{
  const css=read('app/globals.css')
  assert.match(css,/--weondu-ui-font:var\(--font-weondu-ui,"Segoe UI Variable"\)/)
  assert.match(css,/WEONDU DASHBOARD READABILITY LOCK/)
  assert.match(css,/\.business-dashboard,[\s\S]*\.branch-navigator,[\s\S]*font-family:var\(--weondu-ui-font\)/)
  assert.match(css,/\.account-home-facts span,[\s\S]*font-size:11px/)
  assert.match(css,/\.branch-tree-copy b\{[\s\S]*font-size:14px/)
  assert.match(css,/\.branch-tree-link\{[\s\S]*font-size:13px/)
})


test('premium weight scale avoids excessive heavy typography',()=>{
  const css=read('app/globals.css')
  assert.match(css,/WEONDU PREMIUM WEIGHT STANDARD/)
  assert.match(css,/--weight-regular:400/)
  assert.match(css,/--weight-medium:500/)
  assert.match(css,/--weight-semibold:600/)
  assert.match(css,/--weight-bold:700/)
  assert.doesNotMatch(css,/font-weight:(?:800|850|900)\b/)
  assert.match(css,/strong,[\s\S]*font-weight:var\(--weight-semibold\)/)
  assert.match(css,/h1,h2,h3,h4,h5,h6,[\s\S]*font-weight:var\(--weight-bold\)/)
  assert.match(css,/button,[\s\S]*font-weight:var\(--weight-semibold\)/)
})


test('premium surface standard uses cockpit plus cream turquoise palette',()=>{
  const css=read('app/globals.css')
  assert.match(css,/WEONDU PREMIUM SURFACE STANDARD/)
  assert.match(css,/--weondu-surface-cream:#fbf7ed/)
  assert.match(css,/--weondu-surface-turquoise:#eaf7f5/)
  assert.match(css,/\.account-home-card\{[\s\S]*linear-gradient\(135deg,var\(--weondu-cockpit\)/)
  assert.match(css,/\.grid2>\.card:nth-child\(even\),[\s\S]*background:var\(--weondu-surface-turquoise\)/)
  assert.match(css,/\.trust-profile-cinematic \.trust-network-section\{background:var\(--weondu-surface-turquoise\)\}/)
})


test('user menu stays opaque above cockpit content',()=>{
  const css=read('app/globals.css')
  assert.doesNotMatch(css,/(^|\n)\\n(?=\n|$)/)
  assert.match(css,/\.user-menu-popover\{[\s\S]*background:var\(--weondu-surface-warm,#fffdf8\)/)
  assert.match(css,/\.user-menu-popover\{[\s\S]*opacity:1/)
  assert.match(css,/\.user-menu-popover\{[\s\S]*z-index:520/)
})


test('structured text groups keep labels and statuses separated',()=>{
  const css=read('app/globals.css')
  const dashboard=read('app/dashboard/page.tsx')
  assert.match(css,/WEONDU STRUCTURED TEXT SPACING STANDARD/)
  assert.match(css,/\.account-center-profile-facts\{[^}]*gap:10px/)
  assert.match(css,/\.account-center-profile-facts span\{[^}]*display:block;[^}]*margin-bottom:3px/)
  assert.match(css,/\.account-center-profile-facts b\{[^}]*display:block/)
  assert.match(css,/\.notice>b\+span,[\s\S]*margin-top:6px/)
  assert.match(dashboard,/className="account-center-profile-facts"/)
  assert.match(dashboard,/<span>Hesap türü<\/span><b>\{roleLabel\(profile\.role\)\}<\/b>/)
  assert.match(dashboard,/<span>İş fırsatları<\/span><b>\{professionalProfile\?\.open_to_work\?'Açık':'Kapalı'\}<\/b>/)
})
