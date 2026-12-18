import Link from 'next/link'

export default function NotFound(){
  return <main className="wrap system-state-shell">
    <section className="card system-state-card">
      <span className="eyebrow">WEONDU</span>
      <h1>Sayfa bulunamadı</h1>
      <p>Aradığınız kayıt mevcut olmayabilir, kaldırılmış olabilir veya bu kayda erişim yetkiniz bulunmayabilir.</p>
      <div className="actions">
        <Link className="btn navy" href="/kesfet">Keşfete Git</Link>
        <Link className="btn secondary" href="/">Ana Sayfa</Link>
      </div>
    </section>
  </main>
}
