import Link from 'next/link'
import WorkNav from '@/components/WorkNav'
import { createClient } from '@/lib/supabase/server'
import SponsoredPlacement from '@/components/SponsoredPlacement'
import IdentityName from '@/components/IdentityName'

const employment:Record<string,string>={full_time:'Tam Zamanlı',part_time:'Yarı Zamanlı',contract:'Sözleşmeli',internship:'Staj',freelance:'Freelance'}
const workplace:Record<string,string>={onsite:'İş Yerinde',hybrid:'Hibrit',remote:'Uzaktan'}

export default async function WorkHome({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const q=await searchParams
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  let role:string|null=null
  let workPermissions:any=null
  if(user){
    const [{data:p},{data:permRows}]=await Promise.all([
      supabase.from('profiles').select('role').eq('id',user.id).maybeSingle(),
      supabase.rpc('current_work_company_permissions')
    ])
    role=p?.role||null
    workPermissions=(permRows as any[])?.[0]||null
  }
  const {data}=await supabase.rpc('public_work_job_feed',{p_limit:80})
  let jobs=(data||[]) as any[]
  const jobIds=jobs.map((x:any)=>x.id).filter(Boolean)
  const {data:jobCompanyMediaRows}=jobIds.length
    ?await supabase.rpc('public_work_job_company_media',{p_jobs:jobIds})
    :{data:[] as any[]}
  const jobCompanyMedia=new Map<string,string>(((jobCompanyMediaRows||[]) as any[]).filter(x=>x.logo_path).map(x=>[
    x.job_id,
    supabase.storage.from('profile-media').getPublicUrl(x.logo_path).data.publicUrl
  ]))
  const term=(q.q||'').trim().toLocaleLowerCase('tr-TR')
  if(term) jobs=jobs.filter(j=>[j.title,j.category,j.company_name,j.city,j.country].some(v=>String(v||'').toLocaleLowerCase('tr-TR').includes(term)))

  return <main className="wrap work-shell">
    <WorkNav role={role} permissions={workPermissions}/>
    <section className="work-hero">
      <div>
        <span className="platform-kicker">WEONDU WORK</span>
        <h1>Yeteneği işe, işi doğru yeteneğe bağlayan profesyonel ağ.</h1>
        <p>Yalın ve güvenli iş ilanı–başvuru akışı: şirket ilanı yayınlar, profesyonel profilini oluşturur ve doğrudan başvurur. Kararı WEONDU değil taraflar verir.</p>
        <div className="hero-action-cluster">
          {workPermissions?.can_publish&&<Link className="btn gold" href="/work/jobs/new">＋ İş İlanı Yayınla</Link>}
          {!user&&<Link className="btn gold" href="/auth/signup">WEONDU Hesabı Aç</Link>}
        </div>
      </div>
      <div className="work-hero-panel">
        <b>WEONDU Work İlkesi</b>
        <strong>Basit ilan. Net profil. Doğrudan başvuru.</strong>
        <span>Ağır işe alım otomasyonu, algoritmik karar ve aday eleme yok. Tarafların kriterleri görünür; son karar insanda.</span>
      </div>
    </section>

    <form className="card work-search" method="get">
      <label>İlanlarda ara<input name="q" defaultValue={q.q||''} placeholder="Pozisyon, uzmanlık, şirket veya şehir..."/></label>
      <button className="btn navy">Ara</button>
      {q.q&&<Link className="btn secondary" href="/work">Aramayı Temizle</Link>}
    </form>

    <SponsoredPlacement surface="work" query={q.q||undefined} maxSlots={2} organicCount={jobs.length}/>

    <div className="section-heading"><span>GÜNCEL FIRSATLAR</span><h2>İş İlanları</h2></div>
    {!jobs.length&&<div className="card empty-premium"><b>Aramanıza uygun açık ilan bulunamadı.</b><span>Farklı bir anahtar kelime deneyin veya daha sonra tekrar kontrol edin.</span></div>}
    <section className="work-job-grid">
      {jobs.map(j=><Link href={'/work/jobs/'+j.id} key={j.id} className="work-job-card">
        <div className="work-job-top"><span>{j.category}</span><small>{workplace[j.workplace_type]||j.workplace_type}</small></div>
        <h3>{j.title}</h3>
        <b><IdentityName name={j.company_name} imageUrl={jobCompanyMedia.get(j.id)} kind="company" className="compact"/></b>
        <p>{[j.city,j.country].filter(Boolean).join(', ')}</p>
        <div className="work-job-meta"><span>{employment[j.employment_type]||j.employment_type}</span>{j.application_deadline&&<span>Son: {j.application_deadline}</span>}</div>
        <em>İlanı İncele →</em>
      </Link>)}
    </section>
  </main>
}
