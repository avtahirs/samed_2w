import type { NextConfig } from 'next'

const isProduction=process.env.NODE_ENV==='production'
const supabaseOrigin=(()=>{
  try{return process.env.NEXT_PUBLIC_SUPABASE_URL?new URL(process.env.NEXT_PUBLIC_SUPABASE_URL).origin:null}
  catch{return null}
})()

const connectSources=["'self'",supabaseOrigin,"https://*.supabase.co","wss://*.supabase.co"].filter(Boolean).join(' ')
const csp=[
  "default-src 'self'",
  `script-src 'self' 'unsafe-inline'${isProduction?'':" 'unsafe-eval'"}`,
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob: https:",
  "media-src 'self' blob: https:",
  "font-src 'self' data:",
  `connect-src ${connectSources}`,
  "worker-src 'self' blob:",
  "object-src 'none'",
  "frame-ancestors 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "upgrade-insecure-requests"
].join('; ')

const securityHeaders=[
  {key:'X-Content-Type-Options',value:'nosniff'},
  {key:'X-Frame-Options',value:'DENY'},
  {key:'Referrer-Policy',value:'strict-origin-when-cross-origin'},
  {key:'Permissions-Policy',value:'camera=(), microphone=(), geolocation=(), payment=()'},
  {key:'Content-Security-Policy',value:csp},
  {key:'Cross-Origin-Opener-Policy',value:'same-origin'},
  {key:'X-DNS-Prefetch-Control',value:'off'},
  ...(isProduction?[{key:'Strict-Transport-Security',value:'max-age=31536000; includeSubDomains'}]:[])
]

const nextConfig:NextConfig={
  experimental:{serverActions:{bodySizeLimit:'2mb'}},
  async headers(){
    return [
      {source:'/:path*',headers:securityHeaders},
      {source:'/api/:path*',headers:[{key:'Cache-Control',value:'no-store'}]},
      {source:'/auth/:path*',headers:[{key:'Cache-Control',value:'no-store'}]}
    ]
  }
}

export default nextConfig
