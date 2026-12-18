export default function Loading(){
  return <main className="wrap system-state-shell" aria-busy="true" aria-live="polite">
    <section className="card system-state-card">
      <span className="eyebrow">WEONDU</span>
      <div className="system-loader" aria-hidden="true"/><h1>Yükleniyor</h1>
      <p>İçerik ve işlem bilgileri hazırlanıyor.</p>
    </section>
  </main>
}
