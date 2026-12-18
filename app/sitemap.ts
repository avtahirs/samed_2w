import type {MetadataRoute} from 'next'

export default function sitemap():MetadataRoute.Sitemap{
  const base=process.env.NEXT_PUBLIC_APP_URL?.trim()||'https://www.weondu.com'
  const now=new Date()
  return [
    {url:new URL('/',base).toString(),lastModified:now,changeFrequency:'daily',priority:1},
    {url:new URL('/kesfet',base).toString(),lastModified:now,changeFrequency:'daily',priority:.9},
    {url:new URL('/akis',base).toString(),lastModified:now,changeFrequency:'daily',priority:.9},
    {url:new URL('/work',base).toString(),lastModified:now,changeFrequency:'daily',priority:.9},
    {url:new URL('/legal/privacy',base).toString(),lastModified:now,changeFrequency:'monthly',priority:.3},
    {url:new URL('/legal/terms',base).toString(),lastModified:now,changeFrequency:'monthly',priority:.3},
  ]
}
