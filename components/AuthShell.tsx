import Link from 'next/link'

export default function AuthShell({
  eyebrow='WEONDU',
  title,
  description,
  children,
  footer
}:{
  eyebrow?:string
  title:string
  description?:string
  children:React.ReactNode
  footer?:React.ReactNode
}){
  return <main className="wrap auth-shell">
    <section className="auth-card">
      <div className="auth-brand-block">
        <img src="/brand/weondu-logo.png" alt="WEONDU" className="auth-logo"/>
        <span className="eyebrow">{eyebrow}</span>
        <h1>{title}</h1>
        {description&&<p>{description}</p>}
      </div>
      <div className="auth-content">{children}</div>
      {footer&&<div className="auth-footer">{footer}</div>}
      <div className="auth-legal"><Link href="/legal/privacy">KVKK</Link><span>·</span><Link href="/legal/terms">Kullanım Şartları</Link></div>
    </section>
  </main>
}
