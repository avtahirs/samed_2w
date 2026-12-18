import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import WorkNav from '@/components/WorkNav'
import { changeWorkJobStatus } from '@/app/actions/work'
import { requireRole } from '@/lib/auth'

const employment:Record<string,string>={full_time:'Tam Zamanlı',part_time:'Yarı Zamanlı',contract:'Sözleşmeli',internship:'Staj',freelance:'Freelance'}
const status:Record<string,string>={published:'Yayında',closed:'Kapalı',filled:'Pozisyon Dolu',withdrawn:'Geri Çekildi'}

export default async function MyWorkJobs(){
  const {supabase,user,profile}=await requireRole('customer','provider')
  const [{data:member},{data:permRows}]=await Promise.all([
    supabase.from('company_members').select('company_id').eq('user_id',user.id).maybeSingle(),
    supabase.rpc('current_work_company_permissions')
  ])
  const permissions=(permRows as any[])?.[0]||null
  if(!permissions?.can_manage_jobs&&!permissions?.can_view_applicants)return <main className="wrap work-shell"><WorkNav role={profile.role} permissions={permissions}/><div className="error">Bu hesap için işveren ilan yönetimi yetkisi tanımlı değil.</div></main>
  const companyId=member?.company_id
  const result=companyId
    ?await supabase.from('job_postings').select('id,title,category,employment_type,workplace_type,city,status,application_deadline,created_at').eq('company_id',companyId).order('created_at',{ascending:false})
    :{data:[] as any[]}
  const jobs=(result.data||[]) as any[]

  return <main className="wrap work-shell">
    <WorkNav role={profile.role} permissions={permissions}/>
    <div className="pagehead">
      <div><div className="eyebrow">WEONDU Work</div><h1>İlanlarım</h1><p className="muted">Yayınladığınız pozisyonları, durumlarını ve başvurularını yönetin.</p></div>
      {permissions?.can_publish&&<Link className="btn gold" href="/work/jobs/new">＋ Yeni İlan</Link>}
    </div>

    {!jobs.length&&<div className="card empty-premium"><b>Henüz iş ilanınız yok.</b><span>İlk pozisyonunuzu yayınlayarak WEONDU Work iş akışını başlatın.</span>{permissions?.can_publish&&<Link className="btn gold" href="/work/jobs/new">İlan Yayınla</Link>}</div>}

    {!!jobs.length&&<div className="card"><div className="operation-list">
      {jobs.map(j=><div className="operation-row" key={j.id}>
        <span className="operation-module">{status[j.status]||j.status}</span>
        <div><b><Link href={'/work/jobs/'+j.id}>{j.title}</Link></b><small>{j.category} · {employment[j.employment_type]||j.employment_type}{j.city?' · '+j.city:''}</small></div>
        <small>{j.application_deadline?'Son başvuru: '+j.application_deadline:'Son tarih yok'}</small>
        <div className="actions">
          <Link className="btn ghost" href={'/work/jobs/'+j.id}>Başvurular</Link>
          {permissions?.can_manage_jobs&&j.status==='published'&&<ActionForm action={changeWorkJobStatus}><input type="hidden" name="job_id" value={j.id}/><input type="hidden" name="status" value="closed"/><button className="btn ghost">Kapat</button></ActionForm>}
        </div>
      </div>)}
    </div></div>}
  </main>
}
