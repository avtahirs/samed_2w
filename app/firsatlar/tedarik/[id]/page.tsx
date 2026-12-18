import Link from 'next/link'
import { notFound } from 'next/navigation'
import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import StatusBadge from '@/components/StatusBadge'
import IdentityNameServer from '@/components/IdentityNameServer'
import {
  addSourcingShortlist,
  removeSourcingShortlist,
  setSourcingProjectMemberAccess,
  setSourcingProjectStatus,
  setSourcingShortlistStage,
  updateSourcingProject
} from '@/app/actions/core'
import { requireCompanyUser } from '@/lib/auth'

const stageLabel:Record<string,string>={saved:'Kısa Listede',contacted:'Temas Edildi',responded:'Yanıt Verdi',selected:'Seçildi',rejected:'Elendi'}

export default async function SourcingDetail({params}:{params:Promise<{id:string}>}){
  const {id}=await params
  const {supabase,profile,companyId}=await requireCompanyUser()

  const {data:project}=await supabase.from('sourcing_projects').select('*').eq('id',id).eq('company_id',companyId).maybeSingle()
  if(!project)notFound()

  const [{data:permissionRows},{data:candidates},{data:shortlist}]=await Promise.all([
    supabase.rpc('sourcing_project_my_permissions',{p_project:id}),
    supabase.rpc('sourcing_project_candidates',{p_project:id,p_limit:60}),
    supabase.from('sourcing_shortlist').select('id,stage,note,candidate_post_id,market_posts(title,category,city,kind,status)').eq('project_id',id).order('created_at',{ascending:false})
  ])
  const access=(permissionRows as any[])?.[0]||{}
  const {data:teamAccess}=access.can_manage_access
    ?await supabase.rpc('sourcing_project_team_access',{p_project:id})
    :{data:[] as any[]}

  const saved=new Set((shortlist||[]).map((x:any)=>x.candidate_post_id))
  const canProgress=!!access.can_shortlist
  const canDecide=!!access.can_decide
  const canEdit=!!access.can_edit
  const canChangeStatus=canDecide||(canEdit&&project.status!=='completed')

  return <main className="wrap sourcing-project-page">
    <RoleNav role={profile.role}/>
    <div className="pagehead">
      <div>
        <div className="eyebrow">SOURCING PROJECT</div>
        <h1>{project.name}</h1>
        <p className="muted">{project.category||'Tüm kategoriler'} · {project.city||'Tüm şehirler'} · {project.query_text||'Geniş arama'}</p>
        <div className="project-access-badges">
          <span>Görüntüleme</span>
          {canEdit&&<span>Düzenleme</span>}
          {canProgress&&<span>Kısa Liste</span>}
          {canDecide&&<span>Karar</span>}
          {access.can_manage_access&&<span>Yetki Yönetimi</span>}
        </div>
      </div>
      <StatusBadge status={project.status}/>
    </div>

    <section className="card">
      <div className="section-heading inline">
        <div><span>PROJE KONTROLÜ</span><h2>Arama Durumu</h2></div>
        {canChangeStatus&&<ActionForm action={setSourcingProjectStatus}>
          <input type="hidden" name="project_id" value={project.id}/>
          <div className="actions">
            <select name="status" defaultValue={project.status}>
              {(canEdit&&(project.status!=='completed'||canDecide))&&<><option value="active">Aktif</option><option value="paused">Beklemede</option></>}
              {canDecide&&<option value="completed">Tamamlandı</option>}
            </select>
            <button className="btn secondary">Durumu Güncelle</button>
          </div>
        </ActionForm>}
      </div>
      {project.notes&&<p>{project.notes}</p>}
      {project.source_post_id&&<Link className="btn secondary" href={'/firsatlar/'+project.source_post_id}>Kaynak Talebi İncele</Link>}
      {canEdit&&<details className="project-editor">
        <summary>Proje ölçütlerini düzenle</summary>
        <ActionForm className="form" action={updateSourcingProject}>
          <input type="hidden" name="project_id" value={project.id}/>
          <label>Proje adı<input name="name" required defaultValue={project.name}/></label>
          <div className="grid2">
            <label>Arama ifadesi<input name="query" defaultValue={project.query_text||''}/></label>
            <label>Kategori<input name="category" defaultValue={project.category||''}/></label>
            <label>Şehir<input name="city" defaultValue={project.city||''}/></label>
          </div>
          <label>Proje notu<textarea name="notes" defaultValue={project.notes||''}/></label>
          <button className="btn navy">Proje Ölçütlerini Kaydet</button>
        </ActionForm>
      </details>}
    </section>

    {access.can_manage_access&&<section className="card project-access-manager" style={{marginTop:18}}>
      <div className="section-heading"><span>PROJE BAZLI YETKİ</span><h2>Proje Ekibi ve Yetkiler</h2></div>
      <p className="muted">Şirket üyeliği bu projeye otomatik erişim vermez; görüntüleme, düzenleme, kısa liste, karar ve yetki yönetimi proje özelinde tanımlanır.</p>
      <div className="project-access-list">{(teamAccess||[]).map((member:any)=><article className="project-access-row" key={member.user_id}>
        <div>
          <b><IdentityNameServer name={member.full_name||'Şirket kullanıcısı'} entityType="user" entityId={member.user_id} className="compact"/></b>
          <small>{member.job_title||'Görev belirtilmedi'}{member.function_roles?.length?' · '+member.function_roles.join(', '):''}</small>
          <div className="project-access-badges">
            {member.is_creator&&<span>Proje Sahibi</span>}
            {member.is_company_admin&&<span>Şirket Yöneticisi</span>}
          </div>
        </div>
        {(member.is_creator||member.is_company_admin)
          ?<div className="project-access-fixed">Tam proje yetkisi</div>
          :<ActionForm className="project-access-form" action={setSourcingProjectMemberAccess}>
            <input type="hidden" name="project_id" value={project.id}/>
            <input type="hidden" name="user_id" value={member.user_id}/>
            <label><input type="checkbox" name="can_view" defaultChecked={member.can_view}/> Gör</label>
            <label><input type="checkbox" name="can_edit" defaultChecked={member.can_edit}/> Düzenle</label>
            <label><input type="checkbox" name="can_shortlist" defaultChecked={member.can_shortlist}/> Kısa Liste</label>
            <label><input type="checkbox" name="can_decide" defaultChecked={member.can_decide}/> Karar</label>
            <label><input type="checkbox" name="can_manage_access" defaultChecked={member.can_manage_access}/> Yetki Yönet</label>
            <button className="btn secondary">Yetkileri Kaydet</button>
          </ActionForm>}
      </article>)}</div>
    </section>}

    <section className="card" style={{marginTop:18}}>
      <h2>Kısa Liste</h2>
      {!shortlist?.length&&<p className="muted">Henüz aday eklenmedi. Yetkiniz varsa aşağıdaki adaylardan uygun olanları kısa listeye alın.</p>}
      {!!shortlist?.length&&<table className="table"><thead><tr><th>Aday</th><th>Kategori / Şehir</th><th>Aşama</th><th>İşlem</th></tr></thead><tbody>
        {shortlist.map((s:any)=><tr key={s.id}>
          <td><Link href={'/firsatlar/'+s.candidate_post_id}><b>{s.market_posts?.title}</b></Link></td>
          <td>{s.market_posts?.category} · {s.market_posts?.city}</td>
          <td>{((s.stage==='selected'||s.stage==='rejected')?canDecide:(canProgress||canDecide))
            ?<ActionForm action={setSourcingShortlistStage}>
              <input type="hidden" name="project_id" value={project.id}/>
              <input type="hidden" name="shortlist_id" value={s.id}/>
              <div className="actions">
                <select name="stage" defaultValue={s.stage}>
                  {Object.entries(stageLabel).map(([v,l])=>{
                    const decisionStage=v==='selected'||v==='rejected'
                    return (!decisionStage||canDecide)?<option key={v} value={v}>{l}</option>:null
                  })}
                </select>
                <button className="btn secondary">Aşamayı Kaydet</button>
              </div>
            </ActionForm>
            :stageLabel[s.stage]||s.stage}</td>
          <td>{((s.stage==='selected'||s.stage==='rejected')?canDecide:canProgress)
            ?<ActionForm action={removeSourcingShortlist}>
              <input type="hidden" name="project_id" value={project.id}/>
              <input type="hidden" name="shortlist_id" value={s.id}/>
              <button className="btn danger">Kısa Listeden Çıkar</button>
            </ActionForm>
            :<span className="muted">Salt okunur</span>}</td>
        </tr>)}
      </tbody></table>}
    </section>

    <section className="card" style={{marginTop:18}}>
      <div className="section-heading"><span>AÇIKLANABİLİR EŞLEŞME</span><h2>Aday Sunumlar</h2></div>
      <p className="muted">Adaylar kategori, şehir, SmartTag ve arama ifadesi uyumuna göre puanlanır; WEONDU karar vermez, eşleşme sinyallerini görünür kılar.</p>
      {!candidates?.length&&<div className="empty-premium"><b>Şu an uygun aktif sunum bulunamadı.</b><span>Arama ölçütlerini genişletebilir veya Keşfet üzerinden alternatif adayları inceleyebilirsiniz.</span></div>}
      {!!candidates?.length&&<div className="operation-list">{(candidates as any[]).map(c=><div className="operation-row" key={c.candidate_post_id}>
        <span className="operation-module">%{c.relevance_score} UYUM</span>
        <b><Link href={'/firsatlar/'+c.candidate_post_id}>{c.title}</Link></b>
        <small>{c.category} · {c.city}{c.quantity!=null?' · '+c.quantity+' '+(c.unit||''):''}</small>
        {saved.has(c.candidate_post_id)
          ?<em>Kısa listede</em>
          :canProgress
            ?<ActionForm action={addSourcingShortlist}>
              <input type="hidden" name="project_id" value={project.id}/>
              <input type="hidden" name="candidate_post_id" value={c.candidate_post_id}/>
              <button className="btn gold">Kısa Listeye Al</button>
            </ActionForm>
            :<span className="muted">Kısa liste yetkisi gerekli</span>}
      </div>)}</div>}
    </section>
  </main>
}
