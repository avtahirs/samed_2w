import Link from 'next/link'
import ActionForm from '@/components/ActionForm'
import { completeOnboarding } from '@/app/actions/core'
import { respondCompanyMemberInvite } from '@/app/actions/company-team'
import { requireUser } from '@/lib/auth'
import {redirect} from 'next/navigation'
import IdentityNameServer from '@/components/IdentityNameServer'

export default async function Onboarding(){
  const {profile,supabase,user}=await requireUser()
  if(profile.role==='admin')redirect('/admin/traction')
  const {data:m}=await supabase.from('company_members').select('company_id,companies(name)').eq('user_id',user.id).limit(1)
  if(m&&m.length){
    const companyId=m[0].company_id
    const companyName=(m[0] as any).companies?.name||'Şirketiniz'
    return <main className="wrap onboarding-complete-page">
      <section className="card onboarding-complete-card">
        <div className="eyebrow">WEONDU BUSINESS</div>
        <h1><IdentityNameServer name={companyName} entityType="company" entityId={companyId} className="large"/></h1>
        <p className="muted">Bu şirket için kurulum tamamlanmış. Buradan doğrudan şirket yönetim alanına veya herkese açık şirket profiline geçebilirsiniz.</p>
        <div className="actions onboarding-complete-actions">
          <Link className="btn navy" href="/firma">Şirket Merkezine Git</Link>
          <Link className="btn gold" href={'/sirket/'+companyId}>Şirket Profilini Gör</Link>
          <Link className="btn secondary" href="/dashboard">Ana Panele Dön</Link>
        </div>
      </section>
    </main>
  }
  const {data:invites}=await supabase.rpc('my_pending_company_invites')
  return <main className="wrap">
    {!!invites?.length&&<section className="card" style={{maxWidth:760,margin:'40px auto 18px'}}>
      <div className="eyebrow">ŞİRKET EKİP DAVETİ</div>
      <h1>Mevcut Bir Şirkete Katıl</h1>
      <p className="muted">Bir şirket sizi WEONDU ekibine davet etmiş. Daveti kabul ederseniz yeni şirket kurulum formunu doldurmanız gerekmez.</p>
      <div className="operation-list">{invites.map((i:any)=><div className="operation-row" key={i.invite_id}>
        <span className="operation-module">DAVET</span>
        <b><IdentityNameServer name={i.company_name} entityType="company" entityId={i.company_id} className="compact"/></b>
        <small>Davet geçerlilik tarihi: {new Intl.DateTimeFormat('tr-TR',{dateStyle:'medium',timeStyle:'short'}).format(new Date(i.expires_at))}</small>
        <em><ActionForm action={respondCompanyMemberInvite}>
          <input type="hidden" name="invite_id" value={i.invite_id}/>
          <button className="btn navy" name="decision" value="accept">Kabul Et</button>
          <button className="btn ghost" name="decision" value="reject">Reddet</button>
        </ActionForm></em>
      </div>)}</div>
    </section>}
    <div className="card" style={{maxWidth:760,margin:'40px auto'}}>
      <div className="eyebrow">WEONDU BUSINESS</div><h1>İşletme Kurulumu</h1>
      <p className="muted">WEONDU Business şirket hesabınızı tamamlayın.</p>
      <ActionForm className="form" action={completeOnboarding}>
        <div className="grid2">
          <label>Firma adı<input name="company_name" required/></label>
          <label>Şehir<input name="city" required defaultValue="İstanbul"/></label>
          <label>Sektör<input name="sector" placeholder="Makine, otomotiv yan sanayi, ambalaj..."/></label>
          <label>Web sitesi<input name="website" type="url" placeholder="https://..."/></label>
          <label>VKN / Vergi No<input name="tax_number"/></label>
          <label>Yetkili / İlgili görevi<input name="job_title" placeholder="Bakım Müdürü, Satın Alma, İşletme Sahibi..."/></label>
          <label>Telefon<input name="phone" type="tel"/></label>
        </div>
        <label>Adres<textarea name="address"/></label>
        <button className="btn navy">Kurulumu Tamamla</button>
      </ActionForm>
    </div>
  </main>
}
