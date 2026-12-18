'use client'

export default function GlobalError({reset}:{error:Error&{digest?:string},reset:()=>void}){
  return <html lang="tr"><body>
    <main className="wrap system-state-shell">
      <section className="card system-state-card">
        <span className="eyebrow">WEONDU</span>
        <h1>Sistem işlemi tamamlanamadı</h1>
        <p>Beklenmeyen bir hata oluştu. Güvenli biçimde yeniden deneyebilirsiniz.</p>
        <button className="btn navy" onClick={()=>reset()}>Yeniden Dene</button>
      </section>
    </main>
  </body></html>
}
