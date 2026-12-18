import ActionForm from '@/components/ActionForm'
import DirectFileField from '@/components/DirectFileField'
import {createClient} from '@/lib/supabase/server'
import {
  saveProfileDocument,
  setProfileDocumentVisibility,
  deleteProfileDocument
} from '@/app/actions/profile-documents'

const DOC_MIME=['application/pdf','image/jpeg','image/png','image/webp'] as const

const typeLabels:Record<string,string>={
  trade_registry:'Ticaret Sicili Gazetesi',
  activity_certificate:'Faaliyet Belgesi',
  signature_circular:'İmza Sirküleri',
  tax_certificate:'Vergi Levhası',
  capacity_report:'Kapasite Raporu',
  company_license:'Şirket Ruhsatı / Lisansı',
  company_certificate:'Şirket Sertifikası',
  diploma:'Diploma',
  graduation:'Mezuniyet Belgesi',
  mastership:'Ustalık Belgesi',
  journeyman:'Kalfalık Belgesi',
  vocational_qualification:'Mesleki Yeterlilik Belgesi',
  professional_license:'Mesleki Ruhsat / Lisans',
  course:'Kurs Belgesi',
  participation:'Katılım Belgesi',
  certificate:'Sertifika',
  other:'Diğer'
}

const personTypes=['diploma','graduation','mastership','journeyman','vocational_qualification','professional_license','course','participation','certificate','other']
const companyTypes=['trade_registry','activity_certificate','signature_circular','tax_certificate','capacity_report','company_license','company_certificate','certificate','other']

const verificationLabels:Record<string,string>={
  unverified:'Kullanıcı tarafından sunuldu',
  pending:'Doğrulama bekliyor',
  verified:'WEONDU tarafından doğrulandı',
  rejected:'Doğrulanamadı',
  expired:'Süresi doldu'
}

function fmtDate(value?:string|null){
  if(!value)return '—'
  try{return new Intl.DateTimeFormat('tr-TR').format(new Date(value))}
  catch{return value}
}

export async function ProfileDocumentManager({
  ownerKind,companyId,canManage=true
}:{
  ownerKind:'person'|'company'
  companyId?:string|null
  canManage?:boolean
}){
  const supabase=await createClient()
  const {data:{user}}=await supabase.auth.getUser()
  if(!user)return null

  const {data:rows}=await supabase.rpc('my_profile_documents',{
    p_owner_kind:ownerKind,
    p_company:ownerKind==='company'?companyId||null:null
  })
  const docs=(rows||[]) as any[]
  const signed=await Promise.all(docs.map(async d=>{
    const {data}=await supabase.storage.from('profile-documents').createSignedUrl(d.storage_path,600)
    return {...d,url:data?.signedUrl||null}
  }))

  const prefix=ownerKind==='person'
    ?user.id+'/person'
    :user.id+'/company/'+companyId

  const types=ownerKind==='person'?personTypes:companyTypes

  return <div className="profile-documents-manager">
    {canManage&&<section className="card profile-document-upload-card">
      <div className="section-heading">
        <span>BELGE YÜKLE</span>
        <h3>{ownerKind==='company'?'Şirket Belgesi Ekle':'Belge / Sertifika Ekle'}</h3>
      </div>
      <p className="muted">
        Belge yüklemek belgenin WEONDU tarafından doğrulandığı anlamına gelmez.
        Doğrulama durumu ayrıca gösterilir.
      </p>
      <ActionForm className="form profile-document-form" action={saveProfileDocument}>
        <input type="hidden" name="owner_kind" value={ownerKind}/>
        {ownerKind==='company'&&<input type="hidden" name="company_id" value={companyId||''}/>}
        <div className="grid2">
          <label>Belge türü
            <select name="document_type" required defaultValue={types[0]}>
              {types.map(type=><option key={type} value={type}>{typeLabels[type]}</option>)}
            </select>
          </label>
          <label>Belge adı
            <input name="title" required maxLength={180} placeholder={ownerKind==='company'?'Örn. 2026 Faaliyet Belgesi':'Örn. Kaynak Ustalık Belgesi'}/>
          </label>
          <label>Düzenleyen kurum
            <input name="issuer" maxLength={180} placeholder="Kurum / kuruluş"/>
          </label>
          <label>Belge / sertifika no
            <input name="document_number" maxLength={100}/>
          </label>
          <label>Düzenlenme tarihi
            <input name="issued_on" type="date"/>
          </label>
          <label>Geçerlilik sonu
            <input name="expires_on" type="date"/>
          </label>
        </div>
        <DirectFileField
          bucket="profile-documents"
          prefix={prefix}
          maxBytes={15*1024*1024}
          allowedMime={DOC_MIME}
          label="Belge dosyası (PDF, JPG, PNG veya WEBP)"
        />
        <label className="inline-check profile-document-public-check">
          <input type="checkbox" name="show_on_profile"/>
          <span>
            <b>Belgeyi profilimde göster</b>
            <small>İşaretlerseniz bu belge dışarıdan görünen Güven Profilinizde listelenir ve görüntülenebilir.</small>
          </span>
        </label>
        <button className="btn gold">Belge Yükle</button>
      </ActionForm>
    </section>}

    <section className="profile-document-list">
      <div className="section-heading"><span>BELGELER</span><h3>Yüklenen Belgeler</h3></div>
      {!signed.length&&<p className="muted">Henüz yüklenmiş belge yok.</p>}
      {signed.map((d:any)=><article className="profile-document-row" key={d.id}>
        <div className="profile-document-main">
          <span className={'document-verification '+d.verification_status}>{verificationLabels[d.verification_status]||d.verification_status}</span>
          <b>{d.title}</b>
          <small>{typeLabels[d.document_type]||d.document_type}{d.issuer?' · '+d.issuer:''}</small>
          <small>{d.issued_on?'Tarih: '+fmtDate(d.issued_on):''}{d.expires_on?' · Son: '+fmtDate(d.expires_on):''}</small>
        </div>
        <div className="profile-document-actions">
          {d.url&&<a className="btn ghost" href={d.url} target="_blank" rel="noreferrer">Belgeyi Aç</a>}
          {canManage&&<>
            <ActionForm action={setProfileDocumentVisibility}>
              <input type="hidden" name="document_id" value={d.id}/>
              <input type="hidden" name="owner_kind" value={ownerKind}/>
              {ownerKind==='company'&&<input type="hidden" name="company_id" value={companyId||''}/>}
              <label className="inline-check compact">
                <input type="checkbox" name="show_on_profile" defaultChecked={d.show_on_profile}/>
                Profilde göster
              </label>
              <button className="btn secondary">Görünürlüğü Kaydet</button>
            </ActionForm>
            <ActionForm action={deleteProfileDocument} confirmMessage="Bu belgeyi ve dosyasını kalıcı olarak silmek istediğinizden emin misiniz?">
              <input type="hidden" name="document_id" value={d.id}/>
              <input type="hidden" name="owner_kind" value={ownerKind}/>
              {ownerKind==='company'&&<input type="hidden" name="company_id" value={companyId||''}/>}
              <button className="btn danger">Sil</button>
            </ActionForm>
          </>}
        </div>
      </article>)}
    </section>
  </div>
}

export async function PublicProfileDocuments({
  ownerKind,ownerId
}:{
  ownerKind:'person'|'company'
  ownerId:string
}){
  const supabase=await createClient()
  const {data:rows}=await supabase.rpc('public_profile_documents',{
    p_owner_kind:ownerKind,
    p_owner:ownerId
  })
  const docs=(rows||[]) as any[]
  if(!docs.length)return null

  const signed=await Promise.all(docs.map(async d=>{
    const {data}=await supabase.storage.from('profile-documents').createSignedUrl(d.storage_path,600)
    return {...d,url:data?.signedUrl||null}
  }))

  return <section className="trust-profile-detail public-profile-documents">
    <div className="section-heading">
      <span>BELGELER & KANITLAR</span>
      <h2>{ownerKind==='company'?'Şirket Belgeleri':'Belge ve Sertifikalar'}</h2>
    </div>
    <div className="public-document-grid">
      {signed.map((d:any)=><article className="public-document-card" key={d.id}>
        <span className={'document-verification '+d.verification_status}>{verificationLabels[d.verification_status]||d.verification_status}</span>
        <h3>{d.title}</h3>
        <p>{typeLabels[d.document_type]||d.document_type}{d.issuer?' · '+d.issuer:''}</p>
        <small>{d.issued_on?'Düzenlenme: '+fmtDate(d.issued_on):''}{d.expires_on?' · Geçerlilik: '+fmtDate(d.expires_on):''}</small>
        {d.url&&<a className="btn secondary" href={d.url} target="_blank" rel="noreferrer">Belgeyi Gör</a>}
      </article>)}
    </div>
  </section>
}
