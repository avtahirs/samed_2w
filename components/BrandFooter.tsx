import Link from 'next/link'
import {t,type Locale} from '@/lib/i18n'

export default function BrandFooter({locale='tr'}:{locale?:Locale}){
  return <footer className="brand-footer">
    <div className="wrap footer-minimal">
      <Link href="/" className="footer-brand" aria-label={t(locale,'header.home')}>
        <img src="/brand/weondu-logo.png" alt="WEONDU — Content Into Opportunity" className="footer-weondu-logo"/>
      </Link>

      <div className="footer-corporate-signature">
        <strong>{t(locale,'footer.developed')}</strong>
        <span>{t(locale,'footer.rights')}</span>
        <a href="http://www.kopruas.com" target="_blank" rel="noreferrer">www.kopruas.com</a>
      </div>

      <nav className="footer-legal-links" aria-label={t(locale,'footer.legal')}>
        <Link href="/legal/privacy">{t(locale,'footer.privacy')}</Link>
        <Link href="/legal/terms">{t(locale,'footer.terms')}</Link>
      </nav>
    </div>
  </footer>
}
