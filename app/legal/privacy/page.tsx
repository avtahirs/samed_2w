import {legalIdentity} from '@/lib/legal'
import {getLocale} from '@/lib/i18n-server'

export default async function Privacy(){
  const legal=legalIdentity()
  const locale=await getLocale()
  if(locale==='en')return <main className="wrap"><article className="card">
    <h1>WEONDU Privacy Notice</h1>
    {!legal.complete&&<div className="notice">Before publication, the data controller identity, address, registration information and privacy application channel must be fully configured in the environment.</div>}
    <h2>1. Data controller</h2><p>{legal.operator||'Platform operator'}, {legal.address||'operator address'}, {legal.registry||'registry/tax number'}.</p>
    <h2>2. Categories of personal data</h2><p>WEONDU may process account and identity information; contact information; company and authority information; WEONDU Work profile, job listing and application data; WEONDU Business request, presentation, offer, sourcing and transaction records; WEONDU Feed posts and saved-content data; message, notification and support records; verification and trust records; security and audit records; and documents, media and transaction data uploaded according to the module selected by the user.</p>
    <h2>3. Purposes of processing</h2><p>Data is processed to operate membership and role-based access, manage company and professional profiles, publish opportunities and job listings, enable matching and communication between parties, conduct offer and transaction processes, perform verification and abuse prevention, manage support and disputes, maintain information security, and comply with legal and regulatory obligations.</p>
    <h2>4. Legal grounds</h2><p>Depending on the processing activity, processing may rely on the establishment or performance of a contract, the data controller’s legal obligations, the establishment, exercise or protection of a right, and legitimate interests provided that fundamental rights are not harmed. Explicit consent is obtained separately only where required by law.</p>
    <h2>5. Transfers and international transfers</h2><p>To the extent required by the transaction, data may be transferred to counterparties; hosting, communications, security, verification, payment, logistics or similar service providers; competent public authorities; and legally authorized persons or organizations. Where infrastructure or services require an international transfer, the applicable transfer mechanism under Turkish data-protection law is applied separately.</p>
    <h2>6. Retention and security</h2><p>Data is retained only for periods justified by the relevant processing purpose, contractual need, limitation periods and statutory retention obligations. It is protected through access controls, audit trails, row-level data-access controls and appropriate technical and administrative safeguards.</p>
    <h2>7. Data-subject rights</h2><p>Rights available under applicable Turkish data-protection law may be exercised through {legal.contact||'the privacy application channel announced by the operator'}.</p>
    <p><b>This privacy notice is not explicit consent.</b> Marketing, commercial electronic communications and other activities requiring separate consent are managed through separate choices.</p>
  </article></main>

  return <main className="wrap"><article className="card">
    <h1>WEONDU KVKK Aydınlatma Metni</h1>
    {!legal.complete&&<div className="notice">Yayın öncesi veri sorumlusu kimliği, adresi, kayıt bilgisi ve KVKK başvuru kanalı ortam değişkenlerinden eksiksiz tanımlanmalıdır.</div>}
    <h2>1. Veri sorumlusu</h2><p>{legal.operator||'Platform işletmecisi'}, {legal.address||'işletmeci adresi'}, {legal.registry||'MERSİS/VKN'}.</p>
    <h2>2. İşlenen veri grupları</h2><p>Hesap ve kimlik bilgileri; iletişim bilgileri; şirket ve yetki bilgileri; WEONDU Work profil, iş ilanı ve başvuru verileri; WEONDU Business talep, sunum, teklif, sourcing ve işlem kayıtları; WEONDU Akış gönderi ve kayıt verileri; mesaj, bildirim ve destek kayıtları; doğrulama ve güven kayıtları; güvenlik/audit kayıtları; kullanıcının seçtiği modüle göre yüklenen belge, medya ve işlem verileri işlenebilir.</p>
    <h2>3. İşleme amaçları</h2><p>Üyeliğin ve rol bazlı erişimin yürütülmesi, şirket/profesyonel profillerinin işletilmesi, fırsat ve iş ilanlarının yayınlanması, tarafların eşleşmesi ve iletişim kurması, teklif ve işlem süreçlerinin yürütülmesi, doğrulama ve kötüye kullanım önleme, destek/uyuşmazlık yönetimi, bilgi güvenliği, mevzuat ve hukuki yükümlülüklerin yerine getirilmesi amaçlarıyla veri işlenir.</p>
    <h2>4. Hukuki sebepler</h2><p>Somut işleme faaliyetine göre sözleşmenin kurulması veya ifası, veri sorumlusunun hukuki yükümlülüğü, bir hakkın tesisi/kullanılması/korunması ve temel haklara zarar vermemek kaydıyla meşru menfaat hukuki sebeplerine dayanılır. Açık rıza yalnız kanunen gerekli olduğu ayrı faaliyetlerde ayrıca alınır.</p>
    <h2>5. Aktarım ve yurt dışı aktarım</h2><p>Veriler, işlemin gerektirdiği ölçüde karşı tarafa; barındırma, iletişim, güvenlik, doğrulama, ödeme, lojistik veya benzeri hizmet sağlayıcılara; yetkili kamu kurumlarına ve hukuken yetkili kişi/kuruluşlara aktarılabilir. Yurt dışı aktarımı gereken altyapı veya hizmetlerde KVKK m.9 kapsamındaki uygun aktarım mekanizması ayrıca uygulanır.</p>
    <h2>6. Saklama ve güvenlik</h2><p>Veriler ilgili işleme amacı, sözleşmesel ihtiyaç, hak düşürücü/zamanaşımı süreleri ve yasal saklama yükümlülükleriyle sınırlı süre tutulur. Erişim yetkileri, kayıt izleri, satır seviyesinde veri erişim kontrolleri ve uygun teknik/idari tedbirlerle korunur.</p>
    <h2>7. İlgili kişi hakları</h2><p>KVKK m.11 kapsamındaki haklar {legal.contact||'işletmecinin ilan edilen KVKK başvuru kanalı'} üzerinden kullanılabilir.</p>
    <p><b>Aydınlatma metni açık rıza değildir.</b> Pazarlama, ticari elektronik ileti veya ayrıca rıza gerektiren diğer işlemler ayrı tercihlerle yönetilir.</p>
  </article></main>
}
