import { defineConfig } from '@playwright/test'
export default defineConfig({
 testDir:'./tests/browser',
 workers:1,
 webServer:{
  command:'npm run start',
  url:'http://127.0.0.1:3000',
  reuseExistingServer:true,
  timeout:120000,
  env:{
   ...process.env,
   NEXT_TELEMETRY_DISABLED:'1',
   NEXT_PUBLIC_APP_URL:'http://127.0.0.1:3000',
   NEXT_PUBLIC_SUPABASE_URL:'http://127.0.0.1:59999',
   NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY:'browser-smoke-placeholder',
   FEATURE_AI_OCR:'false'
  }
 },
 use:{baseURL:process.env.E2E_APP_URL||'http://127.0.0.1:3000',trace:'retain-on-failure'},
 reporter:[['list'],['html',{open:'never'}]],
 timeout:30000
})
