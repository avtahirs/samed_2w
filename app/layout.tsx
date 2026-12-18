import './globals.css'
import type { Metadata } from 'next'
import {Manrope} from 'next/font/google'
import BrandHeader from '@/components/BrandHeader'
import BrandFooter from '@/components/BrandFooter'
import SiteChrome from '@/components/SiteChrome'
import SystemHealthBanner from '@/components/SystemHealthBanner'
import ContextualHelpRoot from '@/components/ContextualHelpRoot'
import UiLanguageBridge from '@/components/UiLanguageBridge'
import {getLocale} from '@/lib/i18n-server'

const manrope=Manrope({subsets:['latin','latin-ext'],display:'swap',variable:'--font-weondu-ui'})

const siteUrl=process.env.NEXT_PUBLIC_APP_URL?.trim()||'https://www.weondu.com'

export async function generateMetadata():Promise<Metadata>{
  const locale=await getLocale()
  const description=locale==='en'
    ?'Content Into Opportunity — the global business network from discovery to secure transaction execution.'
    :'Content Into Opportunity — keşiften güvenli işleme uzanan küresel iş ağı.'
  return {
    metadataBase:new URL(siteUrl),
    title:{default:'WEONDU',template:'%s | WEONDU'},
    description,
    applicationName:'WEONDU',
    manifest:'/manifest.webmanifest',
    alternates:{canonical:'/'},
    openGraph:{type:'website',siteName:'WEONDU',title:'WEONDU',description,url:'/'},
    robots:{index:true,follow:true}
  }
}

export default async function RootLayout({children}:{children:React.ReactNode}){
  const locale=await getLocale()
  return <html lang={locale}>
    <body className={manrope.variable}>
      <script src="/register-sw.js" defer/>
      <UiLanguageBridge locale={locale}/>
      <SystemHealthBanner/>
      <ContextualHelpRoot>
        <SiteChrome header={<BrandHeader locale={locale}/>} footer={<BrandFooter locale={locale}/>}>
          {children}
        </SiteChrome>
      </ContextualHelpRoot>
    </body>
  </html>
}
