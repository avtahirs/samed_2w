import ActionForm from '@/components/ActionForm'
import {createClient} from '@/lib/supabase/server'
import {startEkycVerification,cancelEkycVerification} from '@/app/actions/ekyc'

function statusLabel(status?:string|null){
  if(status==='clear')return 'Kimlik doğrulandı'
  if(status==='review')return 'İncelemede'
  if(status==='blocked')return 'Doğrulama başarısız / kısıtlı'
  if(status==='expired')return 'Doğrulama süresi doldu'
  return 'Henüz doğrulanmadı'
}
function ekycLabel(status?:string|null){
  if(status==='verified')return 'Doğrulandı'
  if(status==='failed')return 'Başarısız'
  if(status==='processing')return 'İşleniyor'
  if(status==='started')return 'Başlatıldı'
  if(status==='redirect_ready')return 'Hazır'
  if(status==='created')return 'Oturum oluşturuldu'
  if(status==='cancelled')return 'İptal edildi'
  if(status==='expired')return 'Süresi doldu'
  return null
}
function fmt(value?:string|null){
  if(!value)return null
  try{return new Intl.DateTimeFormat('tr-TR',{dateStyle:'medium',timeStyle:'short'}).format(new Date(value))}
  catch{return value}
}

export default async function IdentityVerificationPanel(){
  const supabase=await createClient()
  const {data:rows,error}=await supabase.rpc('my_identity_verification_status')
  if(error)return null
  const row=(rows as any[])?.[0]||{}
  const verified=row.status==='clear'&&(!row.expires_at||new Date(row.expires_at)>new Date())
  const inProgress=['created','redirect_ready','started','processing'].includes(row.latest_ekyc_status||'')
  const ekycAvailable=!!row.ekyc_enabled&&!!row.ekyc_integration_ready

  return <section className="identity-verification-panel">
    <div className="identity-verification-head">
      <div>
        <span>KİMLİK DOĞRULAMA</span>
        <h3>{statusLabel(row.status)}</h3>
      </div>
      <span className={'identity-status-badge '+(verified?'verified':row.status||'unverified')}>
        {verified?'✓ Doğrulandı':row.status==='review'?'İncelemede':'Doğrulanmadı'}
      </span>
    </div>

    <div className="identity-verification-facts">
      <div><span>Yöntem</span><b>{row.source_mode==='licensed_api'?'Otomatik e-KYC':row.source_provider||'—'}</b></div>
      <div><span>Kaynak</span><b>{row.source_provider||row.ekyc_provider_label||'—'}</b></div>
      <div><span>Son kontrol</span><b>{fmt(row.checked_at)||'—'}</b></div>
      <div><span>Geçerlilik</span><b>{fmt(row.expires_at)||'—'}</b></div>
    </div>

    {verified&&<p className="identity-verification-note success">Kimlik doğrulamanız Güven Profilinizde doğrulanmış kimlik sinyali olarak kullanılır.</p>}

    {!verified&&<>
      {ekycAvailable
        ?<div className="identity-verification-action">
            <div>
              <b>{row.ekyc_provider_label||'Otomatik kimlik doğrulama'}</b>
              <small>NFC kimlik kartı, canlılık ve yüz eşleştirme kontrolleri sağlayıcı akışında tamamlanır.</small>
            </div>
            {inProgress
              ?<ActionForm action={cancelEkycVerification}>
                  <input type="hidden" name="session_id" value={row.latest_ekyc_id||''}/>
                  <button className="btn ghost">Doğrulamayı İptal Et</button>
                </ActionForm>
              :<ActionForm action={startEkycVerification}>
                  <button className="btn gold">Kimliğimi Doğrula</button>
                </ActionForm>}
          </div>
        :<p className="identity-verification-note">
            Otomatik e-KYC altyapısı hazır; lisanslı sağlayıcı entegrasyonu etkinleştirildiğinde burada “Kimliğimi Doğrula” işlemi açılacak.
          </p>}

      {row.latest_ekyc_status&&<p className="muted identity-verification-last">
        Son e-KYC oturumu: <b>{ekycLabel(row.latest_ekyc_status)}</b>{row.latest_ekyc_created_at?' · '+fmt(row.latest_ekyc_created_at):''}
      </p>}
    </>}
  </section>
}
