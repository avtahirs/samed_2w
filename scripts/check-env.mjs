const required=['NEXT_PUBLIC_APP_URL','NEXT_PUBLIC_SUPABASE_URL','NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY']
const errors=[]
for(const name of required)if(!process.env[name])errors.push(`${name} eksik`)
for(const name of ['NEXT_PUBLIC_APP_URL','NEXT_PUBLIC_SUPABASE_URL'])if(process.env[name]) {
 try{const u=new URL(process.env[name]);if(!['http:','https:'].includes(u.protocol)||u.username||u.password)throw Error();if(process.env.NODE_ENV==='production'&&u.protocol!=='https:'&&!['localhost','127.0.0.1'].includes(u.hostname))errors.push(`${name} production için HTTPS olmalı`)}catch{errors.push(`${name} geçersiz URL`)}
}
if(process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY?.startsWith('sb_secret_'))errors.push('Secret key browser ortamına konulamaz')
const key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY
if(key?.includes('.')){try{if(JSON.parse(Buffer.from(key.split('.')[1],'base64url')).role==='service_role')errors.push('service_role browser ortamına konulamaz')}catch{errors.push('Geçersiz JWT anahtarı')}}
if(process.env.FEATURE_AI_OCR==='true')for(const name of ['OPENAI_API_KEY','OPENAI_VISION_MODEL'])if(!process.env[name])errors.push(`${name} AI için eksik`)
if(process.env.NODE_ENV==='production')for(const name of ['NEXT_PUBLIC_LEGAL_OPERATOR_NAME','NEXT_PUBLIC_LEGAL_OPERATOR_ADDRESS','NEXT_PUBLIC_LEGAL_OPERATOR_REGISTRY','NEXT_PUBLIC_LEGAL_CONTACT'])if(!process.env[name])errors.push(`${name} production için eksik`)
for(const feature of ['FEATURE_ONLINE_PAYMENT','FEATURE_SMS','FEATURE_CARGO_API'])if(process.env[feature]==='true')errors.push(`${feature} bu MVP'de uygulanmadı; etkinleştirmeyin`)
if(process.env.PAYMENTS_MODE&&process.env.PAYMENTS_MODE!=='manual')errors.push('MVP ödeme modu manual olmalı')
if(errors.length){console.error(errors.join('\n'));process.exit(1)}
console.log('Environment configuration valid (secrets not printed).')
