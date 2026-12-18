import ActionForm from '@/components/ActionForm'
import WorkNav from '@/components/WorkNav'
import WorkVideoPicker from '@/components/WorkVideoPicker'
import { createWorkJob } from '@/app/actions/work'
import { requireRole } from '@/lib/auth'

export default async function NewWorkJob(){
  const {supabase,user,profile}=await requireRole('customer','provider')
  const [{data:m},{data:permRows}]=await Promise.all([
    supabase.from('company_members').select('companies(city)').eq('user_id',user.id).maybeSingle(),
    supabase.rpc('current_work_company_permissions')
  ])
  const permissions=(permRows as any[])?.[0]||null
  if(!permissions?.can_publish)return <main className="wrap work-shell"><WorkNav role={profile.role} permissions={permissions}/><div className="error">Bu hesap için iş ilanı yayınlama yetkisi tanımlı değil.</div></main>
  const company=(m as any)?.companies
  return <main className="wrap work-shell">
    <WorkNav role={profile.role} permissions={permissions}/>
    <div className="pagehead"><div><div className="eyebrow">WEONDU Work</div><h1>İş İlanı Yayınla</h1><p className="muted">Pozisyonu ve temel kriterleri açık yazın. WEONDU kriterleri karşılaştırır; aday yerine karar vermez ve otomatik eleme yapmaz.</p></div></div>
    <div className="card">
      <ActionForm className="form" action={createWorkJob}>
        <div className="grid2">
          <label>Pozisyon<input name="title" required placeholder="İhracat Satış Uzmanı"/></label>
          <label>Kategori<input name="category" required placeholder="Satış, mühendislik, finans..."/></label>
          <label>Çalışma türü<select name="employment_type"><option value="full_time">Tam zamanlı</option><option value="part_time">Yarı zamanlı</option><option value="contract">Sözleşmeli</option><option value="internship">Staj</option><option value="freelance">Freelance</option></select></label>
          <label>Çalışma modeli<select name="workplace_type"><option value="onsite">İş yerinde</option><option value="hybrid">Hibrit</option><option value="remote">Uzaktan</option></select></label>
          <label>Şehir<input name="city" defaultValue={company?.city||'İstanbul'}/></label>
          <label>Ülke<input name="country" defaultValue="TÜRKİYE" required/></label>
          <label>Asgari deneyim (yıl)<input name="minimum_experience_years" type="number" min="0" max="70" placeholder="Örn. 3"/></label>
          <label>Başvuru son tarihi<input name="application_deadline" type="date"/></label>
        </div>
        <label>Temel yetkinlikler<input name="required_skills" placeholder="B2B satış, ihracat, Arapça, SAP"/><small className="muted">Virgülle ayırın. Bunlar otomatik eleme ölçütü değildir; açıklanabilir uyum sinyali için kullanılır.</small></label>
        <label>İşin kapsamı<textarea name="description" required placeholder="Rolün amacı, temel sorumluluklar, ekip ve iş bağlamı..."/></label>
        <label>Aranan nitelikler<textarea name="requirements" placeholder="Deneyim, teknik bilgi, dil, eğitim veya zorunlu koşullar..."/></label>
        <WorkVideoPicker bucket="work-job-media" label="İlan / işyeri tanıtım videosu" hint="Pozisyonu, ekibi, çalışma ortamını veya şirketi kısa biçimde tanıtabilirsiniz."/>
        <div className="notice"><b>Video zorunlu değildir.</b> İş ilanı değerlendirmesinde video bulunması WEONDU tarafından bir üstünlük veya sıralama ölçütü olarak kullanılmaz.</div>
        <button className="btn gold">İlanı Yayınla</button>
      </ActionForm>
    </div>
  </main>
}
