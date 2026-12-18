import Link from 'next/link'
import {redirect} from 'next/navigation'
import ActionForm from '@/components/ActionForm'
import WorkNav from '@/components/WorkNav'
import StatusBadge from '@/components/StatusBadge'
import {statusLabel as uiStatusLabel} from '@/lib/ui-labels'
import {withdrawWorkApplication} from '@/app/actions/work'
import {requireUser} from '@/lib/auth'
import IdentityName from '@/components/IdentityName'

const statusLabel:Record<string,string>={submitted:'Gönderildi',reviewing:'İnceleniyor',shortlisted:'Kısa Liste',accepted:'Kabul Edildi',rejected:'Sonuçlandı',withdrawn:'Geri Çekildi'}
const employment:Record<string,string>={full_time:'Tam Zamanlı',part_time:'Yarı Zamanlı',contract:'Sözleşmeli',internship:'Staj',freelance:'Freelance'}
const workplace:Record<string,string>={onsite:'İş Yerinde',hybrid:'Hibrit',remote:'Uzaktan'}

export default async function WorkApplications(){
  const {supabase,profile}=await requireUser()
  if(profile.role==='admin')redirect('/admin')
  const {data,error}=await supabase.rpc('my_work_applications')
  if(error)throw error
  const rows=(data||[]) as any[]
  const jobIds=rows.map((x:any)=>x.job_id).filter(Boolean)
  const {data:companyMediaRows}=jobIds.length
    ?await supabase.rpc('public_work_job_company_media',{p_jobs:jobIds})
    :{data:[] as any[]}
  const companyMedia=new Map<string,string>(((companyMediaRows||[]) as any[]).filter(x=>x.logo_path).map(x=>[
    x.job_id,
    supabase.storage.from('profile-media').getPublicUrl(x.logo_path).data.publicUrl
  ]))

  return <main className="wrap work-shell">
    <WorkNav role={profile.role}/>
    <section className="platform-hero compact">
      <div><span className="platform-kicker">WEONDU WORK</span><h1>Başvurularım</h1><p>Gönderdiğiniz başvuruların durumunu, ilan bağlamını ve işveren sürecindeki değişiklikleri tek ekrandan izleyin.</p></div>
      <strong className="hero-number">{rows.length}</strong>
    </section>

    {!rows.length&&<div className="card empty-premium"><b>Henüz başvurunuz yok.</b><span>İş ilanlarını inceleyerek ilk başvurunuzu oluşturabilirsiniz.</span><Link className="btn gold" href="/work">İlanlara Git</Link></div>}

    {!!rows.length&&<section className="work-application-grid">
      {rows.map(a=><article className="work-application-card" key={a.application_id}>
        <header>
          <div><span className="operation-module">WORK</span><h3><Link href={'/work/jobs/'+a.job_id}>{a.job_title}</Link></h3><p><IdentityName name={a.company_name} imageUrl={companyMedia.get(a.job_id)} kind="company" className="compact"/> · {[a.city,a.country].filter(Boolean).join(', ')}</p></div>
          <StatusBadge status={a.application_status}/>
        </header>
        <div className="work-application-meta">
          <span>{employment[a.employment_type]||a.employment_type}</span>
          <span>{workplace[a.workplace_type]||a.workplace_type}</span>
          <span>İlan: {uiStatusLabel(a.job_status)}</span>
        </div>
        <div className="work-application-actions">
          <Link className="btn navy" href={'/work/jobs/'+a.job_id}>İlanı İncele</Link>
          {['submitted','reviewing','shortlisted'].includes(a.application_status)
            ?<ActionForm action={withdrawWorkApplication} confirmMessage="Başvurunuzu geri çekmek istediğinizden emin misiniz?"><input type="hidden" name="application_id" value={a.application_id}/><input type="hidden" name="job_id" value={a.job_id}/><button className="btn danger">Başvuruyu Geri Çek</button></ActionForm>
            :<span className="muted">{statusLabel[a.application_status]||a.application_status}</span>}
        </div>
      </article>)}
    </section>}
  </main>
}
