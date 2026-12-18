'use client'

import Link from 'next/link'

export default function CompanyCenterError({reset}:{error:Error&{digest?:string},reset:()=>void}){
  return <main className="wrap company-center-error-page">
    <section className="card company-center-error-card">
      <div className="eyebrow">WEONDU ŞİRKET MERKEZİ</div>
      <h1>Şirket Merkezi yüklenemedi</h1>
      <p>Şirket hesabınız açık kalır. Bir alt veri kaynağı geçici olarak yanıt vermediyse yeniden deneyebilir veya ana panele dönebilirsiniz.</p>
      <div className="actions">
        <button className="btn navy" onClick={()=>reset()}>Tekrar Dene</button>
        <Link className="btn secondary" href="/dashboard">Ana Panele Dön</Link>
        <Link className="btn ghost" href="/kesfet">Keşfete Git</Link>
      </div>
    </section>
  </main>
}
