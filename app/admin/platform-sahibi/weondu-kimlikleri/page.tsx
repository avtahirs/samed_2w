import ActionForm from '@/components/ActionForm'
import Link from 'next/link'
import {ownerAssignReservedWeonduId} from '@/app/actions/identity'
import {requirePlatformOwner} from '@/lib/platform-admin'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function WeonduIdentityOwnerPage(){
  const {supabase}=await requirePlatformOwner()
  const [{data:registry,error:registryError},{data:candidates,error:candidateError}]=await Promise.all([
    supabase.rpc('owner_weondu_identity_registry'),
    supabase.rpc('owner_weondu_identity_candidates')
  ])
  if(registryError)throw registryError
  if(candidateError)throw candidateError

  const rows=(registry||[]) as any[]
  const choices=(candidates||[]) as any[]
  const reserved=rows.filter(x=>Number(String(x.weondu_id).slice(1))<=99)
  const automatic=rows.filter(x=>Number(String(x.weondu_id).slice(1))>=100)

  return <main className="wrap admin-command-center">
    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">PLATFORM SAHİBİ · WEONDU KİMLİKLERİ</span>
        <h1>WEONDU ID Yönetimi</h1>
        <p>K ve C serilerinin ilk 99 kimliği yalnız Platform Kurucusu tarafından atanabilir. Bu yetki delege edilemez.</p>
      </div>
      <div className="hero-action-cluster"><Link className="btn ghost inverse" href="/admin/platform-sahibi">Platform Sahibi Merkezine Dön</Link></div>
    </section>

    <section className="grid2 identity-owner-grid">
      <div className="card">
        <div className="section-heading"><span>REZERVE ALAN</span><h2>K/C 00000001–00000099</h2></div>
        <p className="muted">K00000001 Tahir SÖNMEZ, K00000002 KÖPRÜ, K00000003 WEONDU için sabittir. Diğer rezervleri yalnız siz atayabilirsiniz.</p>
        <ActionForm className="form" action={ownerAssignReservedWeonduId}>
          <label>WEONDU ID
            <input name="weondu_id" required pattern="[KC]000000(0[1-9]|[1-9][0-9])" placeholder="K00000004 veya C00000001"/>
          </label>
          <label>Atanacak hesap
            <select name="target" defaultValue="">
              <option value="">Şimdilik yalnız rezerve et</option>
              {choices.map((x:any)=><option key={x.target_type+':'+x.target_id} value={x.target_type+':'+x.target_id}>
                {x.display_label} · {x.current_weondu_id||'ID yok'} · {x.target_type==='user'?'Kullanıcı':'Şirket/Kurum'}
              </option>)}
            </select>
          </label>
          <label>Etiket<input name="label" maxLength={200} placeholder="Boşsa mevcut hesap adı kullanılır"/></label>
          <label>W: kısa adı<input name="weondu_handle" maxLength={32} placeholder="Örn. tahirsonmez"/></label>
          <button className="btn gold">Rezerve ID’yi Ata</button>
        </ActionForm>
      </div>

      <div className="card">
        <div className="section-heading"><span>ÖZEL KİMLİKLER</span><h2>Kurucu Rezervleri</h2></div>
        <div className="identity-registry-list">
          {reserved.map((x:any)=><div className="identity-registry-row" key={x.weondu_id}>
            <strong>{x.weondu_id}</strong>
            <span><IdentityNameServer name={x.display_label} entityType={x.entity_type==='user'?'user':'company'} entityId={x.entity_id} className="compact"/></span>
            <small>{x.weondu_handle||'Kısa ad yok'} · {x.assignment_kind==='automatic'?'Otomatik':'Kurucu rezervi'}</small>
          </div>)}
        </div>
      </div>
    </section>

    <section className="card">
      <div className="section-heading"><span>OTOMATİK KİMLİKLER</span><h2>Aktif WEONDU ID Kayıtları</h2></div>
      {!automatic.length?<p className="muted">Henüz otomatik atanmış kayıt yok.</p>:<div className="identity-registry-list">
        {automatic.map((x:any)=><div className="identity-registry-row" key={x.weondu_id}>
          <strong>{x.weondu_id}</strong>
          <span><IdentityNameServer name={x.display_label} entityType={x.entity_type==='user'?'user':'company'} entityId={x.entity_id} className="compact"/></span>
          <small>{x.weondu_handle||'Kısa ad yok'} · {x.entity_type==='user'?'Kullanıcı':'Şirket/Kurum'}</small>
        </div>)}
      </div>}
    </section>
  </main>
}
