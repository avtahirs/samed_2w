import Link from 'next/link'
import BranchNavigator, {type BranchNavGroup} from '@/components/BranchNavigator'
import {requirePlatformOwner} from '@/lib/platform-admin'

export default async function PlatformOwnerCenter(){
  await requirePlatformOwner()

  const groups:BranchNavGroup[]=[
    {label:'Mali Yönetim',description:'Platform gelirleri, fiyatlandırma ve Credit.',items:[
      {href:'/admin/ucretlendirme',label:'Ücretlendirme & Credit',description:'Fiyatlar, planlar ve Credit değerleri.'},
      {href:'/admin/platform-sahibi/kampanyalar',label:'Kampanyalar & Teşvikler',description:'İndirim, ücretsiz dönem, Credit ödülü, teşvik ve telafi yönetimi.',emphasis:true},
      {href:'/admin/raporlar',label:'Finansal Raporlar & Gelir',description:'Abonelik, Credit satışı, gelir, iadeler ve platform mali hareketleri.'}
    ]},
    {label:'Yetki & Denetim',description:'Personel erişimi ve yönetim izleri.',items:[
      {href:'/admin/yetkiler',label:'Yetki Yönetimi',description:'Kime hangi yönetim yetkisinin verildiğini belirleyin.',emphasis:true},
      {href:'/admin/yetkiler/giris-kayitlari',label:'Yönetim Giriş Kayıtları',description:'Kim ne zaman girdi ve hangi işlemleri yaptı.'},
      {href:'/admin/audit',label:'Audit & Denetim',description:'Kritik sistem ve yönetim işlemlerinin tam izi.'}
    ]},
    {label:'Platform Ayarları',description:'WEONDU çalışma politikaları ve kurucu kimlik rezervleri.',items:[
      {href:'/admin/platform-sahibi/weondu-kimlikleri',label:'WEONDU ID Yönetimi',description:'K/C ilk 99 rezervi ve kurucuya özel kimlik atamaları.',emphasis:true},
      {href:'/admin/sistem-ayarlari',label:'Sistem Ayarları',description:'Kayıt politikası ve çalışma zamanı ayarları.'}
    ]}
  ]

  return <main className="wrap admin-command-center">
    <section className="platform-hero compact">
      <div>
        <span className="platform-kicker">PLATFORM SAHİBİ · GİZLİ ALAN</span>
        <h1>Platform Sahibi Merkezi</h1>
        <p>Mali, idari, yetkilendirme ve denetim bilgileri yalnız platform sahibine açıktır.</p>
      </div>
      <div className="hero-action-cluster"><Link className="btn ghost inverse" href="/kesfet">WEONDU Business’a Geç</Link><Link className="btn ghost" href="/admin">Yetki Verilen Yönetim Alanına Dön</Link></div>
    </section>

    <BranchNavigator title="Platform Sahibi Ağacı" groups={groups} variant="admin"/>
  </main>
}
