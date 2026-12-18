import type {MetadataRoute} from 'next'

export default function robots():MetadataRoute.Robots{
  const base=process.env.NEXT_PUBLIC_APP_URL?.trim()||'https://www.weondu.com'
  return {
    rules:[
      {
        userAgent:'*',
        allow:['/','/kesfet','/kesfet/devir/','/akis','/work','/work/jobs/','/firsatlar/'],
        disallow:[
          '/admin/',
          '/dashboard',
          '/settings',
          '/notifications',
          '/onboarding',
          '/islemler/',
          '/teklifler',
          '/kaydedilenler',
          '/gonderilerim',
          '/auth/'
        ]
      }
    ],
    sitemap:new URL('/sitemap.xml',base).toString()
  }
}
