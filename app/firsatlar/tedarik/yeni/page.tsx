import ActionForm from '@/components/ActionForm'
import RoleNav from '@/components/RoleNav'
import { createSourcingProject } from '@/app/actions/core'
import { requireCompanyUser } from '@/lib/auth'

export default async function NewSourcing({searchParams}:{searchParams:Promise<Record<string,string|undefined>>}){
  const q=await searchParams
  const {supabase,profile,companyId}=await requireCompanyUser()
  const {data:canCreate}=await supabase.rpc('current_company_has_permission',{p_permission:'trade.sourcing_create'})
  if(!canCreate)return <main className="wrap"><RoleNav role={profile.role}/><div className="error">Bu hesap için Tedarik Projesi oluşturma yetkisi tanımlı değil.</div></main>
  let source:any=null
  if(q.source){
    const {data}=await supabase.from('market_posts').select('id,kind,title,category,city').eq('id',q.source).eq('company_id',companyId).maybeSingle()
    source=data
  }
  const target=source?.kind==='service_demand'?'service_supply':'goods_supply'
  return <main className="wrap">
    <RoleNav role={profile.role}/>
    <div className="pagehead"><div><div className="eyebrow">WEONDU SOURCING PROJECT</div><h1>Yeni Tedarik Projesi</h1><p className="muted">Aranacak mal veya hizmeti yapılandırın. Sistem aktif sunumları filtreleyip aday kısa liste oluşturmanıza yardım eder.</p></div></div>
    <section className="card">
      {source&&<div className="notice">Bu proje <b>{source.title}</b> talebinden oluşturulacak.</div>}
      <ActionForm className="form" action={createSourcingProject}>
        <input type="hidden" name="source_post_id" value={source?.id||''}/>
        <label>Proje adı<input name="name" required defaultValue={source?source.title+' — Tedarik':'Yeni Tedarik Projesi'}/></label>
        <div className="grid2">
          <label>Aranan taraf<select name="target_kind" defaultValue={target}><option value="goods_supply">Mal / Tedarikçi</option><option value="service_supply">Hizmet Sunan</option></select></label>
          <label>Kategori<input name="category" defaultValue={source?.category||''} placeholder="Makine, ambalaj, lojistik..."/></label>
          <label>Arama ifadesi<input name="query" defaultValue={source?.title||''} placeholder="CNC işleme, plastik palet..."/></label>
          <label>Şehir<input name="city" defaultValue={source?.city||''} placeholder="Boşsa tüm şehirler"/></label>
        </div>
        <label>Proje notu<textarea name="notes" placeholder="Teknik ölçütler, öncelikler, teslim beklentisi, aday değerlendirme notları..."/></label>
        <button className="btn gold">Projeyi Oluştur ve Adayları Bul</button>
      </ActionForm>
    </section>
  </main>
}
