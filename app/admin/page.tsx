import Link from 'next/link'
import RoleNav from '@/components/RoleNav'
import {requirePlatformAdmin} from '@/lib/platform-admin'

export default async function AdminManagementCenter(){
  const {supabase,can,isOwner}=await requirePlatformAdmin()
  await supabase.rpc('record_platform_admin_panel_entry')
  const [
    {count:activeUsers},{count:suspendedUsers},{count:activeCompanies},
    {count:activeMarket},{count:openTransactions},
    {count:identityAttention},{count:complianceAttention},{count:authorityAttention},{count:categoryAttention},
    {count:openCases}
  ]=await Promise.all([
    supabase.from('profiles').select('*',{count:'exact',head:true}).eq('is_active',true),
    supabase.from('profiles').select('*',{count:'exact',head:true}).eq('is_active',false),
    supabase.from('companies').select('*',{count:'exact',head:true}).eq('is_active',true),
    supabase.from('market_posts').select('*',{count:'exact',head:true}).eq('status','active'),
    supabase.from('transaction_rooms').select('*',{count:'exact',head:true}).eq('status','open'),
    supabase.from('user_identity_checks').select('*',{count:'exact',head:true}).in('status',['review','expired']),
    supabase.from('company_compliance_checks').select('*',{count:'exact',head:true}).in('status',['review','expired']),
    supabase.from('company_member_authority_checks').select('*',{count:'exact',head:true}).in('status',['review','expired']),
    supabase.from('company_category_verifications').select('*',{count:'exact',head:true}).in('status',['pending','expired']),
    supabase.from('transaction_cases').select('*',{count:'exact',head:true}).in('status',['open','waiting_counterparty','under_review'])
  ])
  const approvalTotal=(identityAttention||0)+(complianceAttention||0)+(authorityAttention||0)+(categoryAttention||0)+(openCases||0)

  const areas=[
    {href:'/admin/onay-merkezi',permission:'approvals.view',code:'00',title:'Onay Merkezi',text:'Kimlik, KYB, temsil-imza, kategori ve uyuşmazlık kararlarını tek kuyrukta yönetin.',meta:String(approvalTotal)+' bekleyen'},
    {href:'/admin/users',permission:'users.view',code:'02',title:'Kullanıcı Yönetimi',text:'Kullanıcıları görüntüleyin, pilot davetleri oluşturun, hesapları aktifleştirin veya askıya alın.',meta:String(activeUsers||0)+' aktif'},
    {href:'/admin/uyum-risk',permission:'compliance.view',code:'03',title:'Uyum, Kimlik & Yetki',text:'KYB, kimlik, temsil ve imza yetkisi kayıtlarını inceleyin ve onaylayın.',meta:String((identityAttention||0)+(complianceAttention||0)+(authorityAttention||0))+' dikkat'},
    {href:'/admin/dogrulama',permission:'compliance.view',code:'04',title:'Kategori Doğrulama',text:'Firma kabiliyet ve kategori doğrulamalarını kanıt ve geçerlilik süresiyle yönetin.',meta:'Doğrulama'},
    {href:'/admin/firsatlar',permission:'trade.view',code:'05',title:'Ticaret & Fırsatlar',text:'Aktif ticari kayıtları, fırsat akışını ve platform ticaret davranışını yönetin.',meta:String(activeMarket||0)+' aktif'},
    {href:'/admin/cases',permission:'approvals.view',code:'06',title:'Uyuşmazlık & Garanti',text:'Açık işlem dosyalarını, uyuşmazlıkları ve yönetim kararlarını sonuçlandırın.',meta:String(openCases||0)+' açık'},
    {href:'/admin/traction',permission:'dashboard.view',code:'08',title:'Çekiş & KPI',text:'Kullanıcı, şirket, talep, teklif, eşleşme ve işlem davranışını canlı izleyin.',meta:'Faz 1 KPI'},
    {href:'/admin/ticaret-verisi',permission:'trade.view',code:'09',title:'Ticaret Verisi',text:'Ticari veri katmanını, sınıflandırmaları ve yapılandırılmış pazar verisini yönetin.',meta:'Veri'},
    {href:'/admin/reklam',permission:'advertising.view',code:'10',title:'Reklam & Sponsorluk',text:'Öne Çıkar, Hedefli Tanıtım ve Sponsorluk kampanyalarını; gelir ve dönüşüm verileriyle yönetin.',meta:'Gelir'},
    {href:'/admin/moderasyon',permission:'moderation.view',code:'11',title:'Moderasyon & Güvenlik',text:'Küfür, hakaret, tehdit, şiddet, nefret söylemi ve taciz ihlallerini merkezi olarak yönetin.',meta:'Güvenlik'},
    {href:'/admin/kuyruk',permission:'queue.view',code:'12',title:'Sistem Kuyruğu',text:'Bekleyen, yeniden denenen ve manuel incelemeye düşen sistem işlerini izleyin ve yönetin.',meta:'Dayanıklılık'},
    {href:'/admin/mesajlar',permission:'messages.view',code:'15',title:'Mesaj Merkezi',text:'Kişi ve şirketlerin yönetime gönderdiği mesajları okuyun, yanıtlayın ve kapatın.',meta:'İletişim'}
  ].filter((a:any)=>can(a.permission as any))
  if(isOwner)areas.unshift({href:'/admin/platform-sahibi',permission:'dashboard.view',code:'S',title:'Platform Sahibi Merkezi',text:'Mali, idari, yetkilendirme ve denetim sırlarına yalnız platform sahibi erişir.',meta:'GİZLİ'})

  return <main className="wrap admin-command-center">
    {isOwner&&<section className="admin-boundary-switch" aria-label="Yönetim erişim alanları">
      <Link href="/admin/platform-sahibi" className="admin-boundary-card owner">
        <span>01 · GİZLİ</span><h2>Platform Sahibi</h2><p>Mali bilgiler, fiyatlandırma, gelirler, yetkilendirme, giriş kayıtları, audit ve sistem sırları.</p><b>Platform Sahibi Alanını Aç →</b>
      </Link>
      <div className="admin-boundary-card delegated active">
        <span>02 · OPERASYONEL</span><h2>Yetki Verilen Yönetim</h2><p>Kullanıcı, onay, uyum, ticaret, mesaj ve yalnız açıkça yetki verilmiş operasyonel alanlar.</p><b>Şu an bu alandasınız</b>
      </div>
    </section>}

    <section className="admin-command-hero">
      <div>
        <span className="platform-kicker">WEONDU ADMIN · YÖNETİM KOKPİTİ</span>
        <h1>WEONDU'yu buradan yönetin.</h1>
        <p>Ücretler, Credit, kullanıcılar, şirketler, doğrulamalar, risk, uyuşmazlıklar, ticaret akışı ve sistem kayıtları tek yönetim merkezinde.</p>
        <div className="admin-management-switch"><Link className="btn gold" href="/kesfet">WEONDU Business’a Geç →</Link></div>
      </div>
      <div className="admin-command-alert">
        <span>YÖNETİM BEKLEYEN</span>
        <strong>{approvalTotal}</strong>
        <small>doğrulama / risk / uyuşmazlık kaydı</small>
        {can('approvals.view')&&<Link className="btn gold" href="/admin/onay-merkezi">Bekleyenleri İncele</Link>}
      </div>
    </section>

    <RoleNav role="admin"/>

    <section className="admin-command-kpis">
      {(can('dashboard.view')||can('users.view'))&&<div className="card admin-command-kpi"><span>Aktif Kullanıcı</span><strong>{activeUsers||0}</strong><small>{suspendedUsers||0} askıda</small></div>}
      {can('dashboard.view')&&<div className="card admin-command-kpi"><span>Aktif Şirket</span><strong>{activeCompanies||0}</strong><small>platform hesabı</small></div>}
      {(can('dashboard.view')||can('trade.view'))&&<div className="card admin-command-kpi"><span>Aktif Fırsat</span><strong>{activeMarket||0}</strong><small>ticaret kaydı</small></div>}
      {can('dashboard.view')&&<div className="card admin-command-kpi"><span>Açık İşlem</span><strong>{openTransactions||0}</strong><small>İşlem Odası</small></div>}
    </section>

    <section className="admin-attention-strip">
      {can('compliance.view')&&<Link href="/admin/uyum-risk"><b>{identityAttention||0}</b><span>Kimlik kaydı</span></Link>}
      {can('compliance.view')&&<Link href="/admin/uyum-risk"><b>{complianceAttention||0}</b><span>Şirket uyum kaydı</span></Link>}
      {can('compliance.view')&&<Link href="/admin/uyum-risk"><b>{authorityAttention||0}</b><span>Temsil / imza yetkisi</span></Link>}
      {can('compliance.view')&&<Link href="/admin/dogrulama"><b>{categoryAttention||0}</b><span>Kategori doğrulaması</span></Link>}
      {can('approvals.view')&&<Link href="/admin/cases"><b>{openCases||0}</b><span>Uyuşmazlık dosyası</span></Link>}
    </section>

    <section className="admin-management-grid">
      {areas.map(a=><Link className="admin-management-card" href={a.href} key={a.href}>
        <div className="admin-management-card-top"><span>{a.code}</span><em>{a.meta}</em></div>
        <h2>{a.title}</h2>
        <p>{a.text}</p>
        <b>Yönet →</b>
      </Link>)}
    </section>

    <section className="grid2 admin-command-bottom">
      <div className="card">
        <div className="section-heading"><span>KRİTİK KONTROLLER</span><h2>Yönetim Kısayolları</h2></div>
        <div className="admin-control-list">
          {can('compliance.view')&&<Link href="/admin/uyum-risk"><div><b>Kimlik ve şirket yetkilerini aç</b><small>KYB, temsil, imza ve risk kontrolleri</small></div><span>→</span></Link>}
          {can('approvals.view')&&<Link href="/admin/cases"><div><b>Uyuşmazlık dosyalarını aç</b><small>Açık işlem ve garanti dosyaları</small></div><span>→</span></Link>}
          {can('users.view')&&<Link href="/admin/users"><div><b>Kullanıcı erişimini aç</b><small>Hesaplar ve pilot davetleri</small></div><span>→</span></Link>}
          {can('messages.view')&&<Link href="/admin/mesajlar"><div><b>Yönetim mesajlarını aç</b><small>Kişi ve şirketlerden gelen doğrudan mesajlar</small></div><span>→</span></Link>}
          {isOwner&&<Link href="/admin/platform-sahibi"><div><b>Platform Sahibi Merkezini aç</b><small>Mali, idari, yetkilendirme ve denetim alanları</small></div><span>→</span></Link>}
        </div>
      </div>

    </section>
  </main>
}
