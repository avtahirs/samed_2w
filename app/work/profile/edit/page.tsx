import {redirect} from 'next/navigation'
import ActionForm from '@/components/ActionForm'
import { saveProfessionalProfile } from '@/app/actions/work'
import {setProfessionalProfileVisibility} from '@/app/actions/trust'
import {updateIdentityImage} from '@/app/actions/identity'
import IdentityImagePicker from '@/components/IdentityImagePicker'
import { requireUser } from '@/lib/auth'

export default async function WorkProfileEdit(){
  const {supabase,user,profile}=await requireUser()
  if(profile.role==='admin')redirect('/admin')
  const [{data:p},{data:imageRow}]=await Promise.all([
    supabase.from('professional_profiles').select('*').eq('user_id',user.id).maybeSingle(),
    supabase.from('profiles').select('profile_image_path').eq('id',user.id).maybeSingle()
  ])
  const imagePath=(imageRow as any)?.profile_image_path||null
  const imageUrl=imagePath?supabase.storage.from('profile-media').getPublicUrl(imagePath).data.publicUrl:null
  return <main className="wrap work-shell">
    <div className="pagehead">
      <div><div className="eyebrow">WEONDU Work</div><h1>Profili Düzenle</h1><p className="muted">Profesyonel bilgilerinizi ve profil görünürlüğünüzü yönetin. Güven profili yalnız dayanaklı kayıtlarla oluşur.</p></div>
      {p&&<div className="actions"><a className="btn navy" href={'/kullanici/'+user.id}>Güven Profilimi Gör</a></div>}
    </div>
    <div className="card identity-media-card">
      <div className="section-heading"><span>PROFİL FOTOĞRAFI</span><h2>Profil Görseli</h2></div>
      <p className="muted">Fotoğrafınız şahıs kimlik profilinizde ve görünür profesyonel profilinizde kullanılır.</p>
      <ActionForm className="form identity-media-form" action={updateIdentityImage}>
        <IdentityImagePicker kind="person" currentPath={imagePath} currentUrl={imageUrl}/>
        <button className="btn gold">Profil Fotoğrafını Kaydet</button>
      </ActionForm>
    </div>

    {p&&<div className="card trust-visibility-card">
      <div className="section-heading"><span>GÖRÜNÜRLÜK</span><h2>Profilinizi Kimler Görebilir?</h2></div>
      <ActionForm className="form trust-visibility-form" action={setProfessionalProfileVisibility}>
        <label>Profil görünürlüğü
          <select name="visibility" defaultValue={p.visibility||'private'}>
            <option value="private">Yalnız ben</option>
            <option value="network">WEONDU kullanıcıları</option>
            <option value="public">Herkese açık</option>
          </select>
        </label>
        <button className="btn secondary">Görünürlüğü Kaydet</button>
      </ActionForm>
      <div className="trust-public-profile-link">
        <span>Görünür profil adresiniz</span>
        <code>{'/kullanici/'+user.id}</code>
        <a className="btn secondary" href={'/kullanici/'+user.id}>Güven Profilimi Gör</a>
      </div>
    </div>}
    <div className="card">
      <ActionForm className="form" action={saveProfessionalProfile}>
        <div className="grid2">
          <label>Profesyonel başlık<input name="headline" required defaultValue={p?.headline||profile.job_title||''} placeholder="İhracat Satış Uzmanı, Makine Mühendisi..."/></label>
          <label>Şehir<input name="city" defaultValue={p?.city||''}/></label>
          <label>Ülke<input name="country" required defaultValue={p?.country||'TÜRKİYE'}/></label>
          <label>Deneyim (yıl)<input name="experience_years" type="number" min="0" max="70" defaultValue={p?.experience_years??''}/></label>
          <label>Telefon<input name="phone" type="tel" defaultValue={profile.phone||''}/></label>
          <label>Yetkinlikler<input name="skills" defaultValue={(p?.skills||[]).join(', ')} placeholder="B2B satış, ihracat, Arapça, SAP..."/></label>
          <label>Portföy / web<input name="portfolio_url" type="url" defaultValue={p?.portfolio_url||''}/></label>
          <label>LinkedIn<input name="linkedin_url" type="url" defaultValue={p?.linkedin_url||''}/></label>
        </div>
        <label>Profesyonel özet<textarea name="summary" defaultValue={p?.summary||''} placeholder="Deneyiminizi, sektörlerinizi ve güçlü yönlerinizi kısa ve somut anlatın."/></label>
        <div className="work-checks">
          <label><input name="open_to_work" type="checkbox" defaultChecked={p?.open_to_work??true}/> İş fırsatlarına açığım</label>
          <label><input name="remote_ok" type="checkbox" defaultChecked={p?.remote_ok??false}/> Uzaktan çalışabilirim</label>
        </div>
        <button className="btn gold">Profili Kaydet</button>
      </ActionForm>
    </div>
  </main>
}
