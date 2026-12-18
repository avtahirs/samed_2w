import Link from 'next/link'
import {requireUser} from '@/lib/auth'
import {setActingContext} from '@/app/actions/context'
import IdentityName from '@/components/IdentityName'
import {ProfileDocumentManager} from '@/components/ProfileDocuments'
import IdentityVerificationPanel from '@/components/IdentityVerificationPanel'

function roleLabel(role:string){
  if(role==='admin')return 'Yönetim kullanıcısı'
  return 'Kullanıcı'
}

export default async function Dashboard(){
  const {supabase,user,profile}=await requireUser()
  const [
    {data:identityRows},
    {data:mediaRows},
    {data:contexts},
    {count:unreadNotifications},
    {data:messageThreads},
    {data:adminRows},
    {data:professionalProfile},
    {count:applicationCount}
  ]=await Promise.all([
    supabase.rpc('my_weondu_identity'),
    supabase.rpc('public_identity_media',{p_target_type:'user',p_target:user.id}),
    supabase.rpc('my_acting_contexts'),
    supabase.from('notifications').select('id',{count:'exact',head:true}).eq('user_id',user.id).is('read_at',null),
    supabase.from('admin_message_threads').select('last_user_message_at,last_admin_message_at,last_user_read_at,last_admin_read_at').order('updated_at',{ascending:false}).limit(250),
    supabase.rpc('current_platform_admin_access'),
    supabase.from('professional_profiles').select('headline,experience_years,skills,open_to_work,remote_ok').eq('user_id',user.id).maybeSingle(),
    supabase.from('work_applications').select('id',{count:'exact',head:true}).eq('applicant_id',user.id)
  ])

  const identity=(identityRows as any[])?.[0]||null
  const media=(mediaRows as any[])?.[0]||null
  const imageUrl=media?.image_path
    ?supabase.storage.from('profile-media').getPublicUrl(media.image_path).data.publicUrl
    :null
  const companies=((contexts||[]) as any[]).filter(x=>x.context_type==='company')
  const companyIds=companies.map((x:any)=>x.company_id).filter(Boolean)
  const {data:companyMediaRows}=companyIds.length
    ?await supabase.rpc('public_identity_media_batch',{p_user_ids:[],p_company_ids:companyIds})
    :{data:[] as any[]}
  const companyMedia=new Map<string,string>(((companyMediaRows||[]) as any[]).filter(x=>x.image_path).map(x=>[
    x.entity_id,
    supabase.storage.from('profile-media').getPublicUrl(x.image_path).data.publicUrl
  ]))
  const adminAccess=(adminRows as any[])?.[0]||{}
  const adminPermissions=(adminAccess.permissions||[]) as string[]
  const canManageMessages=!!adminAccess.is_owner||(
    !!adminAccess.is_delegate&&(adminPermissions.includes('*')||adminPermissions.includes('messages.view'))
  )
  const messageHref=canManageMessages?'/admin/mesajlar':'/admin-mesajlari'
  const unreadMessages=(messageThreads||[]).filter((row:any)=>canManageMessages
    ?row.last_user_message_at&&(!row.last_admin_read_at||new Date(row.last_user_message_at)>new Date(row.last_admin_read_at))
    :row.last_admin_message_at&&(!row.last_user_read_at||new Date(row.last_admin_message_at)>new Date(row.last_user_read_at))
  ).length

  return <main className="wrap account-center-page">
    <section className="account-center-profile">
      <div className="account-center-profile-main">
        <span className="platform-kicker">KİŞİSEL HESABIM</span>
        <h1><IdentityName name={profile.full_name||user.email||'WEONDU kullanıcısı'} imageUrl={imageUrl} kind="person" className="large"/></h1>
        <div className="account-center-profile-facts">
          <div><span>WEONDU ID</span><b>{identity?.weondu_id||'—'}</b></div>
          <div><span>Kısa ad</span><b>{identity?.weondu_handle||'—'}</b></div>
          <div><span>Hesap türü</span><b>{roleLabel(profile.role)}</b></div>
          <div><span>E-posta</span><b>{user.email||'—'}</b></div>
        </div>
      </div>
    </section>

    {!!companies.length&&<section className="account-company-switcher">
      <div>
        <span>ŞİRKET HESAPLARIM</span>
        <h2>Şirket hesabına geç</h2>
        <p>Şirketle ilgili yönetim, profil, yetki, ticaret, işlemler, Work ve faturalama tek şirket hesabında toplanır.</p>
      </div>
      <div className="account-company-list">
        {companies.map((ctx:any)=><form action={setActingContext} key={ctx.company_id}>
          <input type="hidden" name="company_id" value={ctx.company_id}/>
          <input type="hidden" name="return_to" value="/firma"/>
          <button type="submit">
            <IdentityName name={ctx.display_name||'Şirket'} imageUrl={companyMedia.get(ctx.company_id)} kind="company" className="compact"/>
            <small className="account-company-open">Şirket Hesabını Aç →</small>
          </button>
        </form>)}
      </div>
    </section>}

    {!companies.length&&<section className="account-company-empty">
      <div><span>ŞİRKET HESABI</span><h2>Henüz bağlı şirket yok</h2><p>Şirket oluşturduğunuzda veya bir şirkete davet edildiğinizde burada görünecek.</p></div>
      <Link className="btn gold" href="/onboarding">Şirket Oluştur / Daveti Tamamla</Link>
    </section>}

    <section className="account-section-list" aria-label="Kişisel hesap bölümleri">
      <details>
        <summary><span>01</span><div><b>Profil & Kimlik</b><small>Fotoğraf, ad-soyad, WEONDU ID, kısa ad ve herkese açık profil</small></div><em>+</em></summary>
        <div className="account-section-body">
          <p>Kişisel kimliğinizi ve WEONDU'da dışarıdan görünen profilinizi yönetin.</p>
          <div className="account-section-actions">
            <Link href="/settings" className="account-section-link"><b>Profil ve kimlik bilgilerini düzenle</b><small>Fotoğraf, iletişim ve WEONDU kısa adı</small></Link>
            <Link href={'/kullanici/'+user.id} className="account-section-link"><b>Dışarıdan görünen profilimi aç</b><small>Diğer kullanıcıların gördüğü görünüm</small></Link>
          </div>
          <IdentityVerificationPanel/>
        </div>
      </details>

      <details>
        <summary><span>02</span><div><b>WEONDU Work</b><small>Profesyonel bilgileriniz, başvurularınız ve iş fırsatları</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-work-summary">
            <div><span>Profesyonel başlık</span><b>{professionalProfile?.headline||profile.job_title||'Henüz eklenmedi'}</b></div>
            <div><span>Deneyim</span><b>{professionalProfile?.experience_years!=null?professionalProfile.experience_years+' yıl':'—'}</b></div>
            <div><span>Yetkinlik</span><b>{professionalProfile?.skills?.length||0}</b></div>
            <div><span>İş fırsatları</span><b>{professionalProfile?.open_to_work?'Açık':'Kapalı'}</b></div>
            <div><span>Uzaktan çalışma</span><b>{professionalProfile?.remote_ok?'Uygun':'Belirtilmedi'}</b></div>
            <div><span>Başvuru</span><b>{applicationCount||0}</b></div>
          </div>
          <div className="account-section-actions">
            <Link href="/work/profile/edit" className="account-section-link"><b>Profesyonel Bilgilerimi Düzenle</b><small>Başlık, deneyim, yetkinlik, görünürlük ve çalışma tercihleri</small></Link>
            <Link href="/work/applications" className="account-section-link"><b>Başvurularım</b><small>Gönderdiğiniz başvuruların durumunu takip edin</small></Link>
            <Link href="/work" className="account-section-link"><b>İş İlanlarını İncele</b><small>Açık ilanları arayın ve uygun ilanlara başvurun</small></Link>
            <Link href={'/kullanici/'+user.id} className="account-section-link"><b>Güven Profilimi Gör</b><small>Dışarıdan görünen tek profesyonel/güven profili</small></Link>
          </div>
        </div>
      </details>

      <details>
        <summary><span>03</span><div><b>Belgeler & Sertifikalar</b><small>Diploma, ustalık, yeterlilik, sertifika, kurs ve diğer belgeler</small></div><em>+</em></summary>
        <div className="account-section-body">
          <ProfileDocumentManager ownerKind="person"/>
        </div>
      </details>

      <details>
        <summary><span>04</span><div><b>İçeriklerim</b><small>Akışta paylaştığınız ve kaydettiğiniz içerikler</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-section-actions">
            <Link href="/akis" className="account-section-link"><b>Akışı aç</b><small>Gönderilerinizi ve ilişki ağınızı yönetin</small></Link>
            <Link href="/kaydedilenler" className="account-section-link"><b>Kaydedilenler</b><small>Daha sonra bakmak için sakladığınız içerikler</small></Link>
          </div>
        </div>
      </details>

      <details>
        <summary><span>05</span><div><b>Mesajlar & Bildirimler</b><small>{unreadMessages} okunmamış mesaj · {unreadNotifications||0} okunmamış bildirim</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-section-actions">
            <Link href={messageHref} className="account-section-link"><b>Mesajlar</b><small>{unreadMessages?unreadMessages+' yeni mesaj':'Yeni mesaj yok'}</small></Link>
            <Link href="/notifications" className="account-section-link"><b>Bildirimler</b><small>{unreadNotifications?unreadNotifications+' yeni bildirim':'Yeni bildirim yok'}</small></Link>
          </div>
        </div>
      </details>

      <details>
        <summary><span>06</span><div><b>Cüzdan & Faturalama</b><small>Kişisel Credit, fatura bilgileri ve ödeme geçmişi</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-section-actions">
            <Link href="/cuzdan" className="account-section-link"><b>Cüzdan & Faturalama</b><small>Credit ve fatura profilinizi yönetin</small></Link>
            <Link href="/ucretlendirme" className="account-section-link"><b>Ücretlendirme</b><small>Güncel paket ve vergi kurallarını görün</small></Link>
          </div>
        </div>
      </details>

      <details>
        <summary><span>07</span><div><b>Tercihler & Hesap Ayarları</b><small>Kişisel bilgiler, ilgi alanları, dil ve kullanım tercihleri</small></div><em>+</em></summary>
        <div className="account-section-body">
          <div className="account-section-actions">
            <Link href="/settings" className="account-section-link"><b>Hesap ayarlarını aç</b><small>Kişisel bilgi ve tercihlerinizi yönetin</small></Link>
          </div>
        </div>
      </details>
    </section>
  </main>
}
