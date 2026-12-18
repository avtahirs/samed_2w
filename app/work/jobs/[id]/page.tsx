import Link from 'next/link'
import { notFound } from 'next/navigation'
import ActionForm from '@/components/ActionForm'
import WorkNav from '@/components/WorkNav'
import StatusBadge from '@/components/StatusBadge'
import WorkVideoPicker from '@/components/WorkVideoPicker'
import { applyToWorkJob, changeWorkApplicationStatus, changeWorkJobStatus, withdrawWorkApplication } from '@/app/actions/work'
import { createClient } from '@/lib/supabase/server'
import IdentityName from '@/components/IdentityName'

const employment:Record<string,string>={full_time:'Tam Zamanlı',part_time:'Yarı Zamanlı',contract:'Sözleşmeli',internship:'Staj',freelance:'Freelance'}
const workplace:Record<string,string>={onsite:'İş Yerinde',hybrid:'Hibrit',remote:'Uzaktan'}
const appStatus:Record<string,string>={submitted:'Gönderildi',reviewing:'İnceleniyor',shortlisted:'Kısa Liste',accepted:'Kabul Edildi',rejected:'Sonuçlandı',withdrawn:'Geri Çekildi'}

export default async function WorkJobDetail({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  const {data:publicRows}=await supabase.rpc('public_work_job_detail_v2',{p_id:id})
  let job=(publicRows as any[])?.[0]||null
  let role:string|null=null,companyId:string|null=null,owner=false,mine:any=null,applicants:any[]=[],fit:any=null,workPermissions:any=null,hasProfessionalProfile=false
  if(user){
    const [{data:p},{data:m},{data:privateJob},{data:permRows}]=await Promise.all([
      supabase.from('profiles').select('role').eq('id',user.id).maybeSingle(),
      supabase.from('company_members').select('company_id').eq('user_id',user.id).maybeSingle(),
      supabase.from('job_postings').select('*').eq('id',id).maybeSingle(),
      supabase.rpc('current_work_company_permissions')
    ])
    role=p?.role||null
    companyId=m?.company_id||null
    workPermissions=(permRows as any[])?.[0]||null
    if(privateJob){
      owner=!!companyId&&companyId===privateJob.company_id
      job={...job,...privateJob,company_name:job?.company_name}
    }
    if(role!=='admin'){
      const [{data:professional},{data:a}]=await Promise.all([
        supabase.from('professional_profiles').select('user_id').eq('user_id',user.id).maybeSingle(),
        supabase.from('job_applications').select('*').eq('job_id',id).eq('applicant_id',user.id).maybeSingle()
      ])
      hasProfessionalProfile=!!professional
      mine=a
      if(hasProfessionalProfile){
        const {data:f,error:fitError}=await supabase.rpc('professional_job_fit',{p_job:id})
        if(!fitError)fit=(f as any[])?.[0]||null
      }
    }
    if((owner&&workPermissions?.can_view_applicants)||role==='admin'){
      const {data:a}=await supabase.rpc('work_job_applicant_comparison',{p_job:id})
      applicants=(a||[]) as any[]
    }
  }
  if(!job) notFound()

  const jobVideoUrl=job.intro_video_path
    ?supabase.storage.from('work-job-media').getPublicUrl(job.intro_video_path).data.publicUrl
    :null

  let myApplicationVideoUrl:string|null=null
  if(mine?.intro_video_path){
    const {data}=await supabase.storage.from('work-application-media').createSignedUrl(mine.intro_video_path,60*30)
    myApplicationVideoUrl=data?.signedUrl||null
  }

  if(applicants.length){
    applicants=await Promise.all(applicants.map(async(a:any)=>{
      if(!a.intro_video_path)return {...a,intro_video_url:null}
      const {data}=await supabase.storage.from('work-application-media').createSignedUrl(a.intro_video_path,60*30)
      return {...a,intro_video_url:data?.signedUrl||null}
    }))
  }

  const [{data:relatedContent},{data:jobCompanyMediaRows}]=await Promise.all([
    supabase.rpc('public_related_content',{p_market:null,p_job:id,p_limit:6}),
    supabase.rpc('public_work_job_company_media',{p_jobs:[id]})
  ])
  const jobCompanyMedia=(jobCompanyMediaRows as any[])?.[0]||null
  const jobCompanyLogoUrl=jobCompanyMedia?.logo_path
    ?supabase.storage.from('profile-media').getPublicUrl(jobCompanyMedia.logo_path).data.publicUrl
    :null
  const applicantIds=applicants.map((a:any)=>a.applicant_id).filter(Boolean)
  const {data:applicantMediaRows}=applicantIds.length
    ?await supabase.rpc('public_identity_media_batch',{p_user_ids:applicantIds,p_company_ids:[]})
    :{data:[] as any[]}
  const applicantMedia=new Map<string,string>(((applicantMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.entity_id,
    supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
  ]))
  const relatedIds=(relatedContent||[]).map((x:any)=>x.id)
  const {data:relatedMediaRows}=relatedIds.length
    ?await supabase.rpc('public_content_author_media',{p_posts:relatedIds})
    :{data:[] as any[]}
  const relatedMedia=new Map<string,{url:string,kind:string}>(((relatedMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.post_id,
    {url:supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl,kind:x.author_kind}
  ]))

  return <main className="wrap work-shell">
    <WorkNav role={role} permissions={workPermissions}/>
    <div className="discover-back"><Link href="/work">← İş ilanlarına dön</Link></div>
    <section className="work-detail-hero">
      <div><div className="eyebrow">WEONDU Work</div><h1>{job.title}</h1><p><IdentityName name={job.company_name||'WEONDU Business üyesi'} imageUrl={jobCompanyLogoUrl} kind="company" className="compact"/> · {[job.city,job.country].filter(Boolean).join(', ')}</p></div>
      <StatusBadge status={job.status||'published'}/>
    </section>
    {jobVideoUrl&&<section className="card work-job-video">
      <div className="section-heading"><span>VİDEOLU İLAN</span><h2>Pozisyon / İş Yeri Tanıtımı</h2></div>
      <video src={jobVideoUrl} controls preload="metadata" style={{width:'100%',maxHeight:520,borderRadius:16}}/>
      <p className="muted">Bu video işveren tarafından ilana eklenmiştir. WEONDU videoyu aday sıralaması veya otomatik karar ölçütü olarak kullanmaz.</p>
    </section>}

    <section className="grid2">
      <div className="card">
        <h3>Pozisyon Bilgileri</h3>
        <p><b>Kategori:</b> {job.category}</p>
        <p><b>Çalışma:</b> {employment[job.employment_type]||job.employment_type} · {workplace[job.workplace_type]||job.workplace_type}</p>
        <p><b>Asgari deneyim:</b> {job.minimum_experience_years==null?'Belirtilmedi':job.minimum_experience_years+' yıl'}</p>
        <p><b>Son başvuru:</b> {job.application_deadline||'Belirtilmedi'}</p>
        {!!job.required_skills?.length&&<p><b>Temel yetkinlikler:</b> {job.required_skills.join(' · ')}</p>}
      </div>
      <div className="card">
        <h3>WEONDU Work İlkesi</h3>
        <p className="muted">WEONDU eşleşmeyi ve başvuru akışını kolaylaştırır; işe alım kararını otomatik vermez, adayları sizin yerinize elemez.</p>
      </div>
    </section>
    {!!relatedContent?.length&&<section className="card related-content-section">
      <div className="section-heading"><span>AKIŞTAN FIRSATA</span><h2>Bu ilanla bağlantılı içerikler</h2></div>
      <div className="related-content-grid">{relatedContent.map((x:any)=><Link key={x.id} href={'/akis?focus='+x.id} className="related-content-card">
        <span>{x.content_kind}</span><h3>{x.title}</h3><p>{x.body_excerpt}</p><small><IdentityName name={x.author_name} imageUrl={relatedMedia.get(x.id)?.url} kind={relatedMedia.get(x.id)?.kind==='company'?'company':'person'} className="compact"/></small>
      </Link>)}</div>
    </section>}

    {user&&role!=='admin'&&fit&&<section className="card work-fit-card">
      <div className="section-heading"><span>AÇIKLANABİLİR UYUM</span><h2>Profiliniz ile ilanın kriterleri</h2></div>
      <p className="muted">Bu bölüm bir karar, aday puanı veya otomatik eleme değildir; yalnız profilinizdeki açık veriler ile ilan kriterlerini karşılaştırır.</p>
      <div className="business-kpis">
        <div className="business-kpi"><span>Yetkinlik Örtüşmesi</span><strong>%{fit.skill_match_percent}</strong><small>{fit.matched_skill_count}/{fit.required_skill_count} temel yetkinlik</small></div>
        <div className="business-kpi"><span>Deneyim Sinyali</span><strong>{fit.experience_ok?'Uygun':'Eksik'}</strong><small>{fit.minimum_experience_years==null?'Asgari yıl belirtilmedi':(fit.candidate_experience_years??'—')+' / '+fit.minimum_experience_years+' yıl'}</small></div>
        <div className="business-kpi"><span>Konum Sinyali</span><strong>{fit.location_signal?'Uyumlu':'Farklı'}</strong><small>Çalışma modeli ve şehir bilgisine göre</small></div>
      </div>
      {!!fit.matched_skills?.length&&<p><b>Örtüşen yetkinlikler:</b> {fit.matched_skills.join(' · ')}</p>}
      {!!fit.missing_skills?.length&&<p><b>Profilinizde görünmeyen ilan yetkinlikleri:</b> {fit.missing_skills.join(' · ')}</p>}
    </section>}

    <section className="card work-job-body"><h2>İşin Kapsamı</h2><p>{job.description}</p>{job.requirements&&<><h3>Aranan Nitelikler</h3><p>{job.requirements}</p></>}</section>

    {user&&role!=='admin'&&job.status==='published'&&<section className="card work-apply">
      <h2>{mine&&mine.status!=='withdrawn'?'Başvurunuz':'Bu ilana başvur'}</h2>
      {!hasProfessionalProfile
        ?<div className="notice"><b>Önce Work profilinizi tamamlayın.</b><div className="actions"><Link className="btn gold" href="/work/profile/edit">Profesyonel Profil Oluştur</Link></div></div>
        :mine&&mine.status!=='withdrawn'
          ?<><div className="okbox">Durum: {appStatus[mine.status]||mine.status}</div>{myApplicationVideoUrl&&<div className="work-application-video"><b>Başvuru tanıtım videonuz</b><video src={myApplicationVideoUrl} controls preload="metadata" style={{width:'100%',maxHeight:420,borderRadius:14,marginTop:10}}/></div>}{['submitted','reviewing','shortlisted'].includes(mine.status)&&<ActionForm action={withdrawWorkApplication} confirmMessage="Başvurunuzu geri çekmek istediğinizden emin misiniz?"><input type="hidden" name="application_id" value={mine.id}/><input type="hidden" name="job_id" value={id}/><button className="btn danger">Başvuruyu Geri Çek</button></ActionForm>}</>
          :<ActionForm className="form" action={applyToWorkJob} retryOnReconnect><input type="hidden" name="job_id" value={id}/><label>Kısa başvuru notu<textarea name="cover_note" placeholder="Bu role neden uygun olduğunuzu birkaç somut cümleyle anlatın."/></label><WorkVideoPicker bucket="work-application-media" label="Kısa tanıtım videosu" hint="İsterseniz kendinizi, deneyiminizi ve bu role katkınızı kısa bir videoyla anlatabilirsiniz. Video yalnızca yetkili işveren kullanıcıları tarafından görülebilir."/><div className="notice"><b>Video zorunlu değildir.</b> Video eklememek başvurunun değerlendirilmesinde olumsuz kriter değildir.</div><button className="btn gold">Başvuruyu Gönder</button></ActionForm>}
    </section>}

    {!user&&<section className="card work-apply"><h2>Başvuru yapmak için WEONDU hesabı açın.</h2><Link className="btn gold" href="/auth/signup">WEONDU Hesabı Aç</Link></section>}

    {((owner&&workPermissions?.can_view_applicants)||role==='admin')&&<section className="card work-applicants">
      <div className="section-heading inline"><div><span>İŞVEREN ALANI</span><h2>Başvurular ({applicants.length})</h2></div></div>
      {!applicants.length&&<div className="empty-premium"><b>Henüz başvuru yok.</b><span>İlan yayında kaldıkça başvurular burada listelenecek.</span></div>}
      {!!applicants.length&&<div className="work-applicant-grid">{applicants.map(a=><article className="work-applicant-card" key={a.application_id}>
        <header>
          <div>
            <span className="operation-module">{appStatus[a.status]||a.status}</span>
            <h3><Link href={'/kullanici/'+a.applicant_id}><IdentityName name={a.full_name||'Profesyonel'} imageUrl={applicantMedia.get(a.applicant_id)} kind="person"/></Link></h3>
            <p>{a.headline||'Profesyonel profil'} · {[a.city,a.country].filter(Boolean).join(', ')}</p><Link className="work-trust-profile-link" href={'/kullanici/'+a.applicant_id}>Güven profilini gör →</Link>
          </div>
          <div className="work-fit-badges">
            <span>Yetkinlik %{a.skill_match_percent}</span>
            <span>{a.experience_ok?'Deneyim uyumlu':'Deneyim eksik'}</span>
            <span>{a.location_signal?'Konum uyumlu':'Konum farklı'}</span>
          </div>
        </header>

        <div className="work-applicant-signals">
          <div><span>Deneyim</span><b>{a.experience_years!=null?a.experience_years+' yıl':'Belirtilmedi'}</b><small>{a.minimum_experience_years!=null?'İlan asgarisi '+a.minimum_experience_years+' yıl':'İlanda asgari yıl yok'}</small></div>
          <div><span>Örtüşen Yetkinlik</span><b>{a.matched_skill_count}/{a.required_skill_count}</b><small>{a.matched_skills?.length?a.matched_skills.join(' · '):'Örtüşme görünmüyor'}</small></div>
        </div>

        {!!a.missing_skills?.length&&<div className="work-missing-skills"><b>Profilde görünmeyen ilan yetkinlikleri</b><span>{a.missing_skills.join(' · ')}</span></div>}
        {a.cover_note&&<div className="work-cover-note"><b>Başvuru notu</b><p>{a.cover_note}</p></div>}
        {a.intro_video_url&&<div className="work-cover-note"><b>Aday tanıtım videosu</b><video src={a.intro_video_url} controls preload="metadata" style={{width:'100%',maxHeight:420,borderRadius:14,marginTop:10}}/><small>Bu video yalnızca başvuruyu görme yetkisi bulunan işveren kullanıcılarına gösterilir.</small></div>}

        <footer>
          <small>WEONDU bu sinyallerle aday seçmez veya sıralamaz. Karar işverene aittir.</small>
          {['submitted','reviewing','shortlisted'].includes(a.status)&&(role==='admin'||workPermissions?.can_review_applications||workPermissions?.can_decide_applications)&&<ActionForm action={changeWorkApplicationStatus} retryOnReconnect>
            <input type="hidden" name="application_id" value={a.application_id}/><input type="hidden" name="job_id" value={id}/>
            <select name="status" defaultValue={a.status==='submitted'?'reviewing':a.status}>
              {(role==='admin'||workPermissions?.can_review_applications)&&<option value="reviewing">İncelemede</option>}
              {(role==='admin'||workPermissions?.can_review_applications)&&<option value="shortlisted">Kısa Liste</option>}
              {(role==='admin'||workPermissions?.can_decide_applications)&&<option value="accepted">Kabul</option>}
              {(role==='admin'||workPermissions?.can_decide_applications)&&<option value="rejected">Sonuçlandır</option>}
            </select>
            <button className="btn navy">Durumu Güncelle</button>
          </ActionForm>}
          {['accepted','rejected','withdrawn'].includes(a.status)&&<StatusBadge status={a.status}/> }
        </footer>
      </article>)}</div>}
      <div className="actions" style={{marginTop:18}}>
        {(role==='admin'||workPermissions?.can_manage_jobs)&&job.status==='published'&&<ActionForm action={changeWorkJobStatus} confirmMessage="Bu ilanı kapatmak istediğinizden emin misiniz?"><input type="hidden" name="job_id" value={id}/><input type="hidden" name="status" value="filled"/><button className="btn gold">Pozisyon Dolu</button></ActionForm>}
        {(role==='admin'||workPermissions?.can_manage_jobs)&&job.status==='published'&&<ActionForm action={changeWorkJobStatus} confirmMessage="Bu ilanı kapatmak istediğinizden emin misiniz?"><input type="hidden" name="job_id" value={id}/><input type="hidden" name="status" value="closed"/><button className="btn danger">İlanı Kapat</button></ActionForm>}
      </div>
    </section>}
  </main>
}
