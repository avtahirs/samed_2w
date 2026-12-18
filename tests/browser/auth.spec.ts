import {test,expect} from '@playwright/test'

test('public screens and anonymous role guards',async({page})=>{
 await page.goto('/');await expect(page).toHaveTitle(/WEONDU/)
 for(const route of ['/dashboard','/admin/users','/auth/update-password','/work/profile','/work/applications','/work/jobs/new','/akis/yeni']){
  await page.goto(route);await expect(page).toHaveURL(/\/auth\/login/)
 }
 await page.goto('/auth/signup');await expect(page.getByRole('heading',{name:'Hesap Aç'})).toBeVisible()
})
test('empty callback does not escape application origin',async({page,baseURL})=>{
 await page.goto('/auth/callback?next=%2F%5Cevil.test')
 await expect(page).toHaveURL(/\/auth\/login/)
 expect(new URL(page.url()).origin).toBe(new URL(baseURL!).origin)
})


test('public entry keeps the holding screen and public navigation leads to Discover',async({page})=>{
 await page.goto('/')
 await expect(page).toHaveURL(/\/$/)
 const holding=page.getByRole('main').getByRole('img',{name:'WEONDU — Content Into Opportunity',exact:true})
 await expect(holding).toBeVisible()
 await expect(holding).toHaveAttribute('src','/weondu-holding.webp')

 await page.goto('/work')
 await expect(page).toHaveURL(/\/work$/)
 await expect(page.getByRole('link',{name:'Keşfet',exact:true})).toBeVisible()
 await expect(page.getByRole('link',{name:'Akış',exact:true})).toBeVisible()
 await expect(page.getByRole('link',{name:'Giriş',exact:true})).toBeVisible()
 await page.getByRole('link',{name:'Keşfet',exact:true}).click()
 await expect(page).toHaveURL(/\/kesfet$/)
})


test('public entry points do not overflow on mobile and tablet',async({page})=>{
 for(const viewport of [{width:390,height:844},{width:430,height:932},{width:820,height:1180}]){
  await page.setViewportSize(viewport)
  for(const route of ['/','/kesfet','/work','/ucretlendirme','/auth/login','/auth/signup']){
   await page.goto(route,{waitUntil:'domcontentloaded'})
   await page.waitForTimeout(50)
   const overflow=await page.evaluate(()=>document.documentElement.scrollWidth-document.documentElement.clientWidth)
   expect(overflow,route+' horizontal overflow at '+viewport.width+'px').toBeLessThanOrEqual(1)
  }
 }
})



test('empty discovery and long query remain usable',async({page})=>{
 const longQuery='WEONDU-'+('çokuzunaramametni-'.repeat(30))
 await page.goto('/kesfet?q='+encodeURIComponent(longQuery))
 await expect(page.getByText('Henüz yayında kayıt yok.')).toBeVisible()
 const search=page.getByRole('textbox',{name:"Keşfet'te ara"})
 await expect(search).toHaveValue(longQuery)
 const overflow=await page.evaluate(()=>document.documentElement.scrollWidth-document.documentElement.clientWidth)
 expect(overflow).toBeLessThanOrEqual(1)
})

test('validation error is visible and actionable',async({page})=>{
 await page.goto('/auth/signup')
 await page.locator('[name=full_name]').fill('Test')
 await page.locator('[name=email]').fill('gecersiz')
 await page.locator('[name=password]').fill('123')
 await page.locator('[name=terms]').check()
 await page.getByRole('button',{name:'Hesap Oluştur'}).click()
 await expect(page.getByRole('alert')).toBeVisible()
})


test('long card content wraps without horizontal overflow',async({page})=>{
  await page.setViewportSize({width:390,height:844})
  await page.setContent('<main class="wrap"><article class="discover-showcase-card"><div class="discover-card-copy"><h3 id="long-title"></h3><p id="long-body"></p></div></article></main>')
  await page.addStyleTag({path:'app/globals.css'})
  const long='WEONDU_'+('KESINTISIZUZUNMETIN'.repeat(35))
  await page.locator('#long-title').evaluate((el,text)=>{el.textContent=String(text)},long)
  await page.locator('#long-body').evaluate((el,text)=>{el.textContent=String(text)},long)
  const metrics=await page.evaluate(()=>({
    documentOverflow:document.documentElement.scrollWidth-document.documentElement.clientWidth,
    titleOverflow:(document.getElementById('long-title')?.scrollWidth||0)-(document.getElementById('long-title')?.clientWidth||0),
    bodyOverflow:(document.getElementById('long-body')?.scrollWidth||0)-(document.getElementById('long-body')?.clientWidth||0)
  }))
  expect(metrics.documentOverflow).toBeLessThanOrEqual(1)
  expect(metrics.titleOverflow).toBeLessThanOrEqual(1)
  expect(metrics.bodyOverflow).toBeLessThanOrEqual(1)
})

test('public browser back and forward navigation stays coherent',async({page})=>{
  await page.goto('/')
  await page.goto('/kesfet')
  await page.goto('/work')
  await page.goBack({waitUntil:'domcontentloaded'})
  await expect(page).toHaveURL(/\/kesfet$/)
  await page.goBack({waitUntil:'domcontentloaded'})
  await expect(page).toHaveURL(/\/$/)
  await page.goForward({waitUntil:'domcontentloaded'})
  await expect(page).toHaveURL(/\/kesfet$/)
})


test('390 and 430px mobile ergonomics keep touch targets and dense rows usable',async({page})=>{
  for(const viewport of [{width:390,height:844},{width:430,height:932}]){
    await page.setViewportSize(viewport)
    await page.setContent(`
      <main class="wrap">
        <section class="platform-hero compact"><div><span class="platform-kicker">WEONDU</span><h1>Mobil İşlem</h1><p>İşlem odası mobil kontrolü</p></div><div class="hero-action-cluster"><a class="btn ghost inverse" href="#">Kaynak İşlemi Aç</a></div></section>
        <section class="business-kpis">
          <div class="business-kpi"><span>Durum</span><strong>Açık</strong><small>İşlem</small></div>
          <div class="business-kpi"><span>Tutar</span><strong>125.000 TL</strong><small>Kabul edilen kayıt</small></div>
        </section>
        <div class="operation-list">
          <a class="operation-row" href="#">
            <span class="operation-module">Ticaret</span><b>Uzun işlem başlığı mobil satır testi</b><small>04.10.2026 · İstanbul</small><em>Aç →</em>
          </a>
        </div>
        <form class="form"><label>E-posta<input type="email" value="test@example.com"/></label><button class="btn navy">Devam</button></form>
      </main>
    `)
    await page.addStyleTag({path:'app/globals.css'})
    const metrics=await page.evaluate(()=>({
      overflow:document.documentElement.scrollWidth-document.documentElement.clientWidth,
      buttonHeight:(document.querySelector('.btn') as HTMLElement)?.getBoundingClientRect().height||0,
      inputHeight:(document.querySelector('input[type=email]') as HTMLElement)?.getBoundingClientRect().height||0,
      inputFont:parseFloat(getComputedStyle(document.querySelector('input[type=email]') as Element).fontSize),
      operationColumns:getComputedStyle(document.querySelector('.operation-row') as Element).gridTemplateColumns,
      operationSmall:getComputedStyle(document.querySelector('.operation-row>small') as Element).display
    }))
    expect(metrics.overflow).toBeLessThanOrEqual(1)
    expect(metrics.buttonHeight).toBeGreaterThanOrEqual(44)
    expect(metrics.inputHeight).toBeGreaterThanOrEqual(44)
    expect(metrics.inputFont).toBeGreaterThanOrEqual(16)
    expect(metrics.operationColumns.split(' ').length).toBe(2)
    expect(metrics.operationSmall).not.toBe('none')
  }
})

test('mobile wide tables scroll inside their own surface without widening the page',async({page})=>{
  await page.setViewportSize({width:390,height:844})
  await page.setContent(`
    <main class="wrap">
      <table class="table">
        <thead><tr><th>Şirket</th><th>Durum</th><th>Tutar</th><th>Termin</th><th>Yetkili</th><th>Son işlem</th></tr></thead>
        <tbody><tr><td>WEONDU Test Şirketi</td><td>Aktif</td><td>125.000 USD</td><td>45 gün</td><td>Satın Alma</td><td>04.10.2026</td></tr></tbody>
      </table>
    </main>
  `)
  await page.addStyleTag({path:'app/globals.css'})
  const metrics=await page.evaluate(()=>{
    const table=document.querySelector('.table') as HTMLElement
    const first=document.querySelector('.table td:first-child') as HTMLElement
    return {
      pageOverflow:document.documentElement.scrollWidth-document.documentElement.clientWidth,
      tableScrollable:table.scrollWidth>table.clientWidth,
      firstPosition:getComputedStyle(first).position
    }
  })
  expect(metrics.pageOverflow).toBeLessThanOrEqual(1)
  expect(metrics.tableScrollable).toBe(true)
  expect(metrics.firstPosition).toBe('sticky')
})
