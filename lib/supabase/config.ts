export function supabaseConfig() {
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL
 const key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY
 if(!url||!key)throw new Error('Supabase URL/publishable key yapılandırılmamış')
 if(key.startsWith('sb_secret_'))throw new Error('Supabase secret key istemciye verilemez')
 if(key.includes('.')){
  try{if(JSON.parse(atob(key.split('.')[1].replace(/-/g,'+').replace(/_/g,'/'))).role==='service_role')throw new Error('Supabase service_role istemciye verilemez')}
  catch(e){if(e instanceof Error&&e.message.includes('service_role'))throw e}
 }
 return {url,key}
}
