import ActionForm from '@/components/ActionForm'
import {saveUserPersonalization,updateAccountSettings} from '@/app/actions/core'
import {updateMyWeonduHandle,updateIdentityImage} from '@/app/actions/identity'
import HelpSettingsToggle from '@/components/HelpSettingsToggle'
import IdentityImagePicker from '@/components/IdentityImagePicker'
import {requireUser} from '@/lib/auth'

const weightOptions=[
  [0,'Etkisiz'],
  [1,'Çok düşük'],
  [2,'Düşük'],
  [3,'Orta'],
  [4,'Yüksek'],
  [5,'Çok yüksek']
] as const

export default async function Settings(){
  const {user,profile,supabase}=await requireUser()
  const [{data:personalization},{data:identityRows},{data:imageRow}]=await Promise.all([
    supabase
    .from('user_personalization_preferences')
    .select('business_interests,hobbies,favorite_topics,business_weight,hobby_weight,favorite_weight')
    .eq('user_id',user.id)
    .maybeSingle(),
    supabase.rpc('my_weondu_identity'),
    supabase.from('profiles').select('profile_image_path').eq('id',user.id).maybeSingle()
  ])
  const identity=(identityRows as any[])?.[0]||null
  const imagePath=(imageRow as any)?.profile_image_path||null
  const imageUrl=imagePath?supabase.storage.from('profile-media').getPublicUrl(imagePath).data.publicUrl:null

  return <main className="wrap">
    <div className="pagehead"><div><div className="eyebrow">KİŞİSEL HESABIM</div><h1>Profil & Hesap Ayarları</h1><p className="muted">Kişisel kimliğinizi, iletişim bilgilerinizi ve WEONDU tercihlerinizi yönetin.</p></div><a className="btn ghost" href="/dashboard">← Hesabıma Dön</a></div>
    <div className="card identity-media-card">
      <div className="section-heading"><span>PROFİL FOTOĞRAFI</span><h2>Şahıs Profil Görseli</h2></div>
      <p className="muted">Bu fotoğraf görünür şahıs ve profesyonel profillerinizde kullanılır.</p>
      <ActionForm className="form identity-media-form" action={updateIdentityImage}>
        <IdentityImagePicker kind="person" currentPath={imagePath} currentUrl={imageUrl}/>
        <button className="btn gold">Profil Fotoğrafını Kaydet</button>
      </ActionForm>
    </div>

    <div className="card weondu-identity-card">
      <div className="section-heading"><span>WEONDU KİMLİĞİ</span><h2>{identity?.weondu_id||'Kimlik hazırlanıyor'}</h2></div>
      <p className="muted">WEONDU ID kalıcıdır. Kısa adınız aramada ve profil paylaşımında kullanılır; büyük/küçük harf fark etmez.</p>
      <ActionForm className="form identity-handle-form" action={updateMyWeonduHandle}>
        <label>WEONDU kısa adı
          <div className="weondu-handle-input"><span>W:</span><input name="weondu_handle" minLength={3} maxLength={32} defaultValue={String(identity?.weondu_handle||'').replace(/^W:/i,'')} placeholder="tahirsonmez"/></div>
        </label>
        <button className="btn gold">Kısa Adı Kaydet</button>
      </ActionForm>
    </div>

    <div className="card">
      <ActionForm className="form" action={updateAccountSettings}>
        <h3>Kişisel Bilgiler</h3>
        <div className="grid2">
          <label>Ad Soyad<input name="full_name" defaultValue={profile.full_name||''} required/></label>
          <label>Görev / Ünvan<input name="job_title" defaultValue={(profile as any).job_title||''}/></label>
          <label>Telefon<input name="phone" defaultValue={profile.phone||''}/></label>
          <label>E-posta<input value={user.email||''} disabled/></label>
        </div>
        <button className="btn navy">Değişiklikleri Kaydet</button>
      </ActionForm>
    </div>

    <HelpSettingsToggle/>

    <div className="card personalization-card">
      <ActionForm className="form" action={saveUserPersonalization}>
        <div>
          <div className="eyebrow">SANA ÖZEL</div>
          <h3>İlgi Alanlarım ve Hobilerim</h3>
          <p className="muted">Bu bölüm zorunlu değildir. Yazdıklarınız Akış ve Keşfet sıralamasını etkiler. Hobiler de iş ilgi alanları kadar, hatta seçtiğiniz ağırlığa göre daha güçlü etki edebilir.</p>
        </div>

        <div className="grid2 personalization-grid">
          <label>
            İş ilgi alanları
            <textarea name="business_interests" defaultValue={(personalization?.business_interests||[]).join(', ')} placeholder="Yapay zekâ, yatırım, ihracat, hukuk, makine, gayrimenkul..."/>
            <small>Virgül veya satır sonuyla ayırabilirsiniz.</small>
          </label>
          <label>
            Hobiler
            <textarea name="hobbies" defaultValue={(personalization?.hobbies||[]).join(', ')} placeholder="Kitap, otomobil, seyahat, tarih, fotoğraf, spor..."/>
            <small>Hobileriniz de öneri sıralamasında aktif olarak kullanılır.</small>
          </label>
          <label>
            Sevdiğim / takip etmek istediğim konular
            <textarea name="favorite_topics" defaultValue={(personalization?.favorite_topics||[]).join(', ')} placeholder="Yeni teknolojiler, girişim hikâyeleri, klasik otomobiller, şehirler, tasarım..."/>
            <small>İş ve özel hayat ayrımı olmadan özellikle görmek istediğiniz konular.</small>
          </label>
          <div className="personalization-weights">
            <strong>Önerilere etkisi</strong>
            <label>İş ilgi alanları
              <select name="business_weight" defaultValue={String(personalization?.business_weight??3)}>
                {weightOptions.map(([value,label])=><option key={value} value={value}>{label}</option>)}
              </select>
            </label>
            <label>Hobiler
              <select name="hobby_weight" defaultValue={String(personalization?.hobby_weight??4)}>
                {weightOptions.map(([value,label])=><option key={value} value={value}>{label}</option>)}
              </select>
            </label>
            <label>Sevdiğim konular
              <select name="favorite_weight" defaultValue={String(personalization?.favorite_weight??4)}>
                {weightOptions.map(([value,label])=><option key={value} value={value}>{label}</option>)}
              </select>
            </label>
          </div>
        </div>

        <div className="personalization-note">
          <strong>Örnek:</strong> Hobiler için “Çok yüksek”, iş ilgi alanları için “Orta” seçerseniz; hobilerinizle ilgili güçlü içerikler “Sana Özel” sıralamasında iş içeriklerinin önüne geçebilir.
        </div>
        <button className="btn gold">İlgi Alanlarımı Kaydet</button>
      </ActionForm>
    </div>
  </main>
}
