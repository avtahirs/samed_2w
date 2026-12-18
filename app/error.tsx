'use client'

import Link from 'next/link'

export default function ErrorPage({reset}:{error:Error&{digest?:string},reset:()=>void}){
  return <main className="wrap system-state-shell">
    <section className="card system-state-card">
      <div className="eyebrow">WEONDU</div>
      <h1>İşlem tamamlanamadı</h1>
      <p>Bu sayfadaki bir işlem beklenmeyen şekilde durdu. Hesabınız veya şirket bağlantınız silinmedi. Yeniden deneyebilir ya da güvenli bir ana bölüme dönebilirsiniz.</p>
      <div className="actions">
        <button className="btn navy" onClick={()=>reset()}>Tekrar Dene</button>
        <Link className="btn secondary" href="/dashboard">Hesabım</Link>
        <Link className="btn ghost" href="/kesfet">Keşfet</Link>
      </div>
    </section>
  </main>
}
