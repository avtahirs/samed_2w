import type {Locale} from '@/lib/i18n'

const EN:Record<string,string>={
  // Global / common
  'Ana menü':'Main navigation',
  'WEONDU ana sayfa':'WEONDU home',
  'Giriş':'Sign In','Giriş Yap':'Sign In','Çıkış':'Sign Out','Hesap Aç':'Create Account',
  'Kullanıcı Menüsü':'User Menu','Ana Panel':'Dashboard','Hesap':'Account','Hesap Ayarları':'Account Settings',
  'Şirket Bilgileri':'Company Information','Profesyonel Profil':'Professional Profile','Profesyonel Profilim':'My Professional Profile',
  'Tanıtım & Görünürlük':'Promotion & Visibility','Cüzdan & Faturalama':'Wallet & Billing','Yönetime Mesaj':'Message Management',
  'Mesaj Merkezi':'Message Center','Yönetim Merkezi':'Management Center','Bildirimler':'Notifications',
  'Keşfet':'Discover','Akış':'Feed','Ticaret':'Trade','İşlemler':'Transactions','İşlem':'Transaction','Connect':'Connect',
  'İş İlanları':'Jobs','İlanlar':'Listings','Profilim':'My Profile','Ayarlar':'Settings','Onaylar':'Approvals',
  'Kaydet':'Save','Kaydedildi':'Saved','Kaydı kaldır':'Remove saved','Kaydı Kaldır':'Remove Saved',
  'Gönder':'Send','Kopyalandı':'Copied','İncele':'Review','Başvur':'Apply','Ara':'Search',
  'Geri dön':'Go back','Geri Dön':'Go Back','Değişiklikleri Kaydet':'Save Changes','Durumu Güncelle':'Update Status',
  'İptal':'Cancel','Onayla':'Approve','Reddet':'Reject','Sil':'Delete','Düzenle':'Edit','Kapat':'Close',
  'Aktif':'Active','Pasif':'Inactive','Açık':'Open','Kapalı':'Closed','Tamamlandı':'Completed','Bekliyor':'Pending',
  'Yayında':'Published','Taslak':'Draft','Reddedildi':'Rejected','İptal Edildi':'Cancelled','Geri Çekildi':'Withdrawn',
  'İnceleniyor':'Under Review','Kısa Liste':'Shortlist','Kabul Edildi':'Accepted','Gönderildi':'Submitted',
  'İnceleme Bekliyor':'Pending Review','Doğrulandı':'Verified','Başarısız':'Failed','Eşleşti':'Matched',
  'Acil':'Urgent','Normal':'Normal','Üretim Durdu':'Production Stopped',
  'Şirket':'Company','Firma':'Company','Profesyonel':'Professional','Kullanıcı':'User','Yetkili':'Authorized User',
  'Şehir':'City','Ülke':'Country','Adres':'Address','Telefon':'Phone','Kategori':'Category','Sektör':'Sector',
  'Başlık':'Title','Açıklama':'Description','Durum':'Status','Tarih':'Date','Tür':'Type','Tutar':'Amount',
  'Fiyat':'Price','Bütçe':'Budget','Termin':'Lead time','Süre':'Duration','Gündem':'Agenda','Yanıt':'Response',
  'Diğer':'Other','Belirtilmedi':'Not specified','İsteğe bağlı':'Optional','Zorunlu':'Required',
  'Tümü':'All','Küresel':'Global','Yükleniyor':'Loading','Hazır':'Ready','Hata':'Error',
  'Türkçe':'Türkçe','English':'English','Kullanım Şartları':'Terms of Use','KVKK':'Privacy',
  'Yasal bağlantılar':'Legal links','İlgili Alana Git':'Go to Related Area','Nasıl yapılır?':'How does it work?',
  'Ağaç':'Tree','Görünüm':'View','HIZLI ERİŞİM':'QUICK ACCESS',
  'Yardım':'Help','Yardımı Aç':'Open Help','Yardımı kapat':'Close help','Açıklamaları Aç':'Enable Explanations',
  'Açıklamaları Kapat':'Disable Explanations','Açıklamalar açık':'Explanations enabled','Açıklamalar kapalı':'Explanations disabled',

  // Auth
  'WEONDU HESABI':'WEONDU ACCOUNT','HESAP GÜVENLİĞİ':'ACCOUNT SECURITY',
  'Şifreyi Yenile':'Reset Password','Yeni Şifre Belirle':'Set New Password',
  'E-posta':'Email','Şifre':'Password','Yeni şifre':'New password','Yeni şifre tekrar':'Repeat new password',
  'Hesabınız yok mu?':'Don’t have an account?','Zaten hesabınız var mı?':'Already have an account?',
  'Giriş ekranına dön':'Return to sign in','Hesap Oluştur':'Create Account','Şifreyi Güncelle':'Update Password',
  'Yenileme Bağlantısı Gönder':'Send Reset Link','Giriş Tanımı':'Sign-in Type','Admin / Yönetim':'Admin / Management',
  'E-postama Giriş Bağlantısı Gönder':'Send Sign-in Link to My Email','Bağlantı gönderiliyor…':'Sending link…',
  'E-postayı Değiştir':'Change Email','Bağlantıyı Yeniden Gönder':'Resend Link',
  'Giriş bağlantısı gönderilemedi.':'Sign-in link could not be sent.',
  'Hesabınız oluşturuldu. Giriş bağlantısı isteyebilirsiniz.':'Your account has been created. You can request a sign-in link.',
  'Şifre yenileme bağlantısı gönderildi. E-posta kutunuzu kontrol edin.':'Password reset link sent. Check your inbox.',
  'Hesap e-postanıza güvenli bir şifre yenileme bağlantısı göndeririz.':'We will send a secure password reset link to your account email.',
  'En az 8 karakterden oluşan yeni şifrenizi iki kez girin.':'Enter your new password of at least 8 characters twice.',
  'Business ve Work tek WEONDU hesabı altında, farklı çalışma alanları olarak çalışır.':'Business and Work operate as separate workspaces under one WEONDU account.',
  'E-posta adresinize gelen güvenli bağlantı ile giriş yapın.':'Sign in using the secure link sent to your email address.',
  'Yeni hesap kaydı şu anda kapalı':'New account registration is currently closed',
  'Mevcut kullanıcılar giriş yapmaya devam edebilir. Yeni kayıtlar yönetim panelinden yeniden açılabilir.':'Existing users can continue signing in. New registrations can be reopened from the management panel.',

  // Discover
  'Sizin İçin':'For You','Ürünler':'Products','İş Fırsatları':'Business Opportunities','Sunumlar':'Presentations',
  'Yatırım':'Investment','Lojistik':'Logistics','Patent / Teknoloji':'Patent / Technology','Gayrimenkul':'Real Estate',
  'Bayilik':'Distributorship','Aktif Fırsatlar':'Active Opportunities','Aktif Talepler':'Active Requests',
  'Ne arıyorsunuz / Ne sunuyorsunuz?':'What are you looking for / offering?',"Keşfet'te ara":'Search Discover',
  'Keşfet özeti':'Discover summary','Keşfet kategorileri':'Discover categories','Keşfet fırsatları':'Discover opportunities',
  'Henüz yayında kayıt yok.':'No published records yet.','İlk fırsatlar, sunumlar ve iş ilanları yayınlandığında burada görünecek.':'New opportunities, presentations and jobs will appear here when published.',
  'Bu seçimde kayıt bulunamadı.':'No records found for this selection.','Aramayı genişletin veya “Sizin İçin” akışına dönün.':'Broaden your search or return to the “For You” feed.',
  'Bazı Keşfet kaynakları geçici olarak yüklenemedi; erişilebilen kayıtlar gösteriliyor.':'Some Discover sources are temporarily unavailable; available records are shown.',
  'Detayları görüntülemek için kartı açın.':'Open the card to view details.','İş ilanını aç':'Open job','Fırsatı incele':'Review opportunity',
  'WEONDU Kaydı':'WEONDU Record','İlgileniyorum':'Interested','İlgiyi kaldır':'Remove interest',
  'Keşfet açık, hassas işlem bilgileri kapalı.':'Discover is open; sensitive transaction information stays private.',
  'Firma adı, tam adres, telefon ve işlem içi belgeler yalnız yetkili eşleşme ve işlem aşamasında açılır.':'Company name, exact address, phone number and transaction documents are revealed only during authorized matching and transaction stages.',
  'WEONDU ana uygulama menüsü':'WEONDU main application navigation',
  'Sektör, kategori ve ürün keşfi':'Discover sectors, categories and products',
  'WEONDU Faz 1 için seçilmiş dikeylerden başlayın; aktif talep, sunum ve kabiliyet sinyallerini aynı bağlamda görün.':'Start with the verticals selected for WEONDU Phase 1 and view active requests, presentations and capability signals in the same context.',

  // Feed
  'İş İçgörüsü':'Business Insight','Nasıl Yapılır':'How-to','Teknoloji':'Technology','Kariyer':'Career','Fırsat':'Opportunity','Vaka / Deneyim':'Case / Experience',
  'Sana Özel':'For You','Takip Ettiklerin':'Following','Sektörüm':'My Sector','Popüler':'Popular','Video':'Video',
  'İş dünyasında neler oluyor?':'What is happening in the business world?',
  'İçerik, bilgi, deneyim ve görünürlük burada yaşar. Ticari karar ve işlem ise Keşfet, Ticaret ve İşlemler alanlarında devam eder.':'Content, knowledge, experience and visibility live here. Commercial decisions and transactions continue in Discover, Trade and Transactions.',
  '＋ Gönderi Oluştur':'＋ Create Post','Gönderilerim':'My Posts','Kaydedilenler':'Saved','WEONDU’ya Katıl':'Join WEONDU',"WEONDU'ya Katıl":'Join WEONDU',
  'Konu, şirket, profesyonel veya anahtar kelime ara':'Search topic, company, professional or keyword',
  'Tüm İçerikler':'All Content','Akış filtreleri':'Feed filters','Akış şu anda yüklenemedi. Lütfen daha sonra yeniden deneyin.':'The Feed is currently unavailable. Please try again later.',
  'Bu görünümde henüz içerik yok.':'There is no content in this view yet.','Farklı bir filtre seçebilir veya ilk nitelikli gönderiyi oluşturabilirsiniz.':'Choose a different filter or create the first useful post.',
  'İlgili fırsat ↗':'Related opportunity ↗','Beğen':'Like','Beğenildi':'Liked','Beğeniyi kaldır':'Unlike',
  'Gönderiyi paylaş':'Share post','Yorum yapmak için giriş yapın.':'Sign in to comment.','Henüz yorum yok. İlk yorumu siz yazabilirsiniz.':'No comments yet. You can write the first comment.',
  'Yorumunuzu yazın…':'Write your comment…','Düzenle / Sil':'Edit / Delete','Yorumu Güncelle':'Update Comment',
  'WEONDU İÇİNDE GÖNDER':'SEND WITHIN WEONDU','Kullanıcıya veya şirkete gönder':'Send to a user or company','Alıcı seçin':'Select recipient',
  'İsterseniz kısa bir not ekleyin.':'Add a short note if you wish.','Gönderilebilecek başka aktif kullanıcı veya şirket bulunamadı.':'No other active user or company is available to receive this.',
  'Gönderiyi bildir':'Report post','Neden seçin':'Select reason','Yanıltıcı içerik':'Misleading content','Diğer uygunsuz içerik':'Other inappropriate content',
  'Dolandırıcılık şüphesi':'Suspected fraud','İsterseniz açıklama ekleyin.':'Add details if you wish.',
  'Gönderi Oluştur':'Create Post','Bilgi verin, deneyim aktarın veya bir yöntemi anlatın. Şirket hesabındaysanız içeriği doğrudan kendi fırsatınıza ya da iş ilanınıza bağlayabilirsiniz.':'Share knowledge, experience or a practical method. If you have a company account, you can link the content directly to your opportunity or job listing.',
  'İçerik türü':'Content type','İçerikten sonraki adım':'Next step after content','Bağlantı yok':'No link','İçerik':'Content',
  'Medya':'Media','Akış standardı:':'Feed standard:','Gönderiyi Yayınla':'Publish Post','Yeni Gönderi':'New Post','Gönderiyi Geri Çek':'Withdraw Post',
  'Daha sonra işinize yarayacak değerli içerikleri burada tutun.':'Keep valuable content here for later use.','Henüz kaydettiğiniz içerik yok.':'You have not saved any content yet.',
  'Akışta önemli bulduğunuz gönderileri kaydedebilirsiniz.':'You can save posts you find valuable in the Feed.','Akışa Git':'Go to Feed',

  // Work
  'Tam Zamanlı':'Full-time','Yarı Zamanlı':'Part-time','Sözleşmeli':'Contract','Staj':'Internship','Freelance':'Freelance',
  'İş Yerinde':'On-site','İş yerinde':'On-site','Hibrit':'Hybrid','Uzaktan':'Remote',
  'Yeteneği işe, işi doğru yeteneğe bağlayan profesyonel ağ.':'A professional network connecting talent to work and work to the right talent.',
  'Yalın ve güvenli iş ilanı–başvuru akışı: şirket ilanı yayınlar, profesyonel profilini oluşturur ve doğrudan başvurur. Kararı WEONDU değil taraflar verir.':'A simple and secure job-posting and application flow: companies publish jobs, professionals build profiles and apply directly. The parties—not WEONDU—make the decision.',
  '＋ İş İlanı Yayınla':'＋ Publish Job','WEONDU Hesabı Aç':'Create WEONDU Account','WEONDU Work İlkesi':'WEONDU Work Principle',
  'Basit ilan. Net profil. Doğrudan başvuru.':'Simple job post. Clear profile. Direct application.',
  'Ağır işe alım otomasyonu, algoritmik karar ve aday eleme yok. Tarafların kriterleri görünür; son karar insanda.':'No heavy recruitment automation, algorithmic decisions or automatic candidate elimination. Criteria are visible; the final decision remains human.',
  'İlanlarda ara':'Search jobs','Pozisyon, uzmanlık, şirket veya şehir...':'Position, expertise, company or city...','Aramayı Temizle':'Clear Search',
  'GÜNCEL FIRSATLAR':'CURRENT OPPORTUNITIES','Aramanıza uygun açık ilan bulunamadı.':'No open jobs matched your search.',
  'Farklı bir anahtar kelime deneyin veya daha sonra tekrar kontrol edin.':'Try another keyword or check again later.','İlanı İncele →':'Review Job →',
  'Başvurularım':'My Applications','Henüz başvurunuz yok.':'You have no applications yet.','İş ilanlarını inceleyerek ilk başvurunuzu oluşturabilirsiniz.':'Review jobs to create your first application.',
  'İlanlara Git':'Go to Jobs','İlanı İncele':'Review Job','Başvuruyu Geri Çek':'Withdraw Application',
  'İş İlanı Yayınla':'Publish Job','Pozisyon':'Position','Çalışma türü':'Employment type','Çalışma modeli':'Work model',
  'Asgari deneyim (yıl)':'Minimum experience (years)','Başvuru son tarihi':'Application deadline','Temel yetkinlikler':'Core skills',
  'İşin kapsamı':'Role scope','Aranan nitelikler':'Requirements','İlan / işyeri tanıtım videosu':'Job / workplace intro video',
  'Video zorunlu değildir.':'Video is optional.','İlanı Yayınla':'Publish Job','İlanlarım':'My Jobs','＋ Yeni İlan':'＋ New Job',
  'Henüz iş ilanınız yok.':'You have no job listings yet.','İlk pozisyonunuzu yayınlayarak WEONDU Work iş akışını başlatın.':'Publish your first position to start the WEONDU Work workflow.',
  'İlan Yayınla':'Publish Job','Başvurular':'Applications',
  'İşverenlere yalnızca başvurduğunuz ilan kapsamında görünür olacak profesyonel bilgilerinizi düzenleyin.':'Edit the professional information that employers can see only in the context of jobs you apply to.',
  'Profesyonel başlık':'Professional headline','Deneyim (yıl)':'Experience (years)','Yetkinlikler':'Skills','Portföy / web':'Portfolio / website',
  'Profesyonel özet':'Professional summary','İş fırsatlarına açığım':'Open to work','Uzaktan çalışabilirim':'Available for remote work','Profili Kaydet':'Save Profile',
  'İş fırsatlarına açık':'Open to work','Profesyonel profil':'Professional profile','PROFESYONEL ÖZET':'PROFESSIONAL SUMMARY','Deneyim ve Yetkinlikler':'Experience and Skills',
  'WEONDU görünürlük ilkesi':'WEONDU visibility principle',
  'Öne çıkarılmış veya sponsorlu profesyonel profil, yetkinlik ya da uygunluk garantisi anlamına gelmez.':'A promoted or sponsored professional profile does not guarantee skill or suitability.',
  'İş ilanlarına dön':'Back to jobs','VİDEOLU İLAN':'VIDEO JOB POST','Pozisyon / İş Yeri Tanıtımı':'Position / Workplace Introduction',
  'Pozisyon Bilgileri':'Position Information','Çalışma:':'Work arrangement:','Asgari deneyim:':'Minimum experience:','Son başvuru:':'Application deadline:',
  'WEONDU eşleşmeyi ve başvuru akışını kolaylaştırır; işe alım kararını otomatik vermez, adayları sizin yerinize elemez.':'WEONDU facilitates matching and applications; it does not automate hiring decisions or eliminate candidates on your behalf.',
  'AÇIKLANABİLİR UYUM':'EXPLAINABLE FIT','Profiliniz ile ilanın kriterleri':'Your profile and the job criteria','Yetkinlik Örtüşmesi':'Skill Match',
  'Deneyim Sinyali':'Experience Signal','Konum Sinyali':'Location Signal','Uygun':'Match','Eksik':'Missing','Uyumlu':'Matched','Farklı':'Different',
  'İşin Kapsamı':'Role Scope','Aranan Nitelikler':'Requirements','Başvurunuz':'Your Application','Bu ilana başvur':'Apply to this job',
  'Önce Work profilinizi tamamlayın.':'Complete your Work profile first.','Profesyonel Profil Oluştur':'Create Professional Profile',
  'Kısa başvuru notu':'Short application note','Kısa tanıtım videosu':'Short introduction video','Başvuruyu Gönder':'Submit Application',
  'Başvuru yapmak için WEONDU hesabı açın.':'Create a WEONDU account to apply.','İŞVEREN ALANI':'EMPLOYER AREA',
  'Henüz başvuru yok.':'No applications yet.','İlan yayında kaldıkça başvurular burada listelenecek.':'Applications will appear here while the job remains published.',
  'Deneyim uyumlu':'Experience matches','Deneyim eksik':'Experience gap','Konum uyumlu':'Location matches','Konum farklı':'Location differs',
  'Başvuru notu':'Application note','Aday tanıtım videosu':'Candidate introduction video','Pozisyon Dolu':'Position Filled','İlanı Kapat':'Close Job',

  // Trade
  'TİCARET MERKEZİ':'TRADE CENTER','Ürün Talebi':'Product Request','Ürün Sunumu':'Product Presentation','Hizmet Talebi':'Service Request','Hizmet Sunumu':'Service Presentation',
  '＋ Ürün Talebi Aç':'＋ Create Product Request','Hizmet Talebi Aç':'Create Service Request','Tekliflerim':'My Offers',
  'Talep / Sunum → Eşleşme → Teklif / BAFO → Kabul → İşlem':'Request / Presentation → Match → Offer / BAFO → Acceptance → Transaction',
  'Aktif Kayıt':'Active Records','Eşleşen / Tamamlanan':'Matched / Completed','Verdiğiniz Yanıt':'Your Responses','Tedarik Projesi':'Sourcing Project',
  'Ürün / Tedarik':'Product / Procurement','Teknik Bakım':'Technical Maintenance','Kiralama':'Rental','Devir & Tasfiye':'Transfer & Liquidation','Teklifler':'Offers',
  'TALEP VE SUNUM':'REQUESTS AND PRESENTATIONS','Ne arıyorsunuz?':'What are you looking for?','Ürün Arıyorum':'Looking for a Product','Hizmet Arıyorum':'Looking for a Service',
  'Talep Oluştur →':'Create Request →','Sunum Oluştur →':'Create Presentation →','YAPILANDIRILMIŞ TALEP':'STRUCTURED REQUEST',
  'Henüz talebiniz yok.':'You have no requests yet.','Talebi İncele':'Review Request','Talep Oluştur':'Create Request',
  'TEDARİKÇİ BULMA MOTORU':'SUPPLIER DISCOVERY ENGINE','Henüz sourcing projesi yok.':'No sourcing project yet.','Tedarik Projelerini Aç →':'Open Sourcing Projects →',
  'Talebi Paylaş':'Share Request','Yapılandır':'Structure','Adayları Bul':'Find Candidates','Karşılaştır':'Compare','İşleme Geç':'Move to Transaction',
  'Küresel Ağ':'Global Network','Doğrulama':'Verification','Açıklanabilir Eşleşme':'Explainable Matching','Ortak İşlem Çekirdeği':'Shared Transaction Core',
  'ŞİRKET KAYITLARI':'COMPANY RECORDS','Talep ve Sunumlar':'Requests and Presentations','＋ Sunum Oluştur':'＋ Create Presentation','Henüz kayıt yok.':'No records yet.',
  'Yeni Tedarik Projesi':'New Sourcing Project','Proje adı':'Project name','Aranan taraf':'Target party','Arama ifadesi':'Search query','Proje notu':'Project note',
  'Projeyi Oluştur ve Adayları Bul':'Create Project and Find Candidates','Tedarik Projeleri ve Kayıtlı Aramalar':'Sourcing Projects and Saved Searches',
  '＋ Tedarik Projesi Oluştur':'＋ Create Sourcing Project','Aramayı Kaydet':'Save Search','Arama adı':'Search name','Alarm sıklığı':'Alert frequency',
  'Anında':'Instant','Günlük özet':'Daily digest','Haftalık özet':'Weekly digest','Minimum eşleşme puanı':'Minimum match score',
  'Aramayı ve Alarmı Kaydet':'Save Search and Alert','Kayıtlı Aramalar':'Saved Searches','Henüz kayıtlı arama yok.':'No saved searches yet.',
  'Alarmı Güncelle':'Update Alert','Pasife Al':'Deactivate','Aktifleştir':'Activate','AKILLI FIRSAT ALARMI':'SMART OPPORTUNITY ALERT',
  'Son Eşleşmeler':'Recent Matches','Henüz alarm eşleşmesi yok.':'No alert matches yet.','Eşleşme':'Match',
  'PROJE BAZLI YETKİ':'PROJECT-BASED ACCESS','Proje Ekibi ve Yetkiler':'Project Team and Permissions','Proje Ölçütlerini Kaydet':'Save Project Criteria',
  'Yetkileri Kaydet':'Save Permissions','Aday Sunumlar':'Candidate Presentations','Kısa Listeye Al':'Add to Shortlist','Kısa Listeden Çıkar':'Remove from Shortlist',
  'Ürün / Fırsat Sunuyorum':'Offering a Product / Opportunity','Hizmet Sunuyorum':'Offering a Service','Sunum / Talep Türü':'Presentation / Request Type',
  'Fırsat türü':'Opportunity type','Sunum türü':'Presentation type','Temel Bilgiler':'Basic Information','Ticari Model':'Commercial Model',
  'Teklif Al':'Request Quote','Sabit Fiyat':'Fixed Price','Başlangıç Fiyatı':'Starting Price','Pazarlığa Açık':'Negotiable','Görüşerek':'Contact for Price',
  'Minimum sipariş / hacim':'Minimum order / volume','Minimum sipariş birimi':'Minimum order unit','Teklif son tarihi':'Offer deadline',
  'Asgari bütçe':'Minimum budget','Azami bütçe':'Maximum budget','Hedef pazarlar':'Target markets','Medya ve Doğrulama':'Media and Verification',
  'Dış Ticaret Veri Katmanı':'Foreign Trade Data Layer','Menşe ülkesi':'Country of origin','Doğrulama / belge notu':'Verification / document note',
  'Ek SmartTag’ler':'Additional SmartTags',"Ek SmartTag'ler":'Additional SmartTags','TALEP KALİTE PUANI':'REQUEST QUALITY SCORE',
  'Yayınla':'Publish','Doğrulamalar Tamamlanmalı':'Verifications Required','CANLI ÖNİZLEME':'LIVE PREVIEW','Yayın kontrolü':'Publishing checklist',

  // Offers / transaction
  'Teklif ve Yanıt Merkezi':'Offer and Response Center','Yeni Fırsat Bul →':'Find New Opportunity →','Fırsat Yanıtları':'Opportunity Responses',
  'BAFO İstendi':'BAFO Requested','BAFO Gönderildi':'BAFO Submitted',
  'TEKLİF KARŞILAŞTIRMA':'OFFER COMPARISON','Toplam Yanıt':'Total Responses','Aktif Teklif':'Active Offers','BAFO Süreci':'BAFO Process','Kabul':'Acceptance',
  'Henüz teklif yok.':'No offers yet.','İlk Teklif':'Initial Offer','BAFO / Güncel':'BAFO / Current','Fiyat değişimi':'Price change','Termin değişimi':'Lead-time change',
  'BAFO İste':'Request BAFO','BAFO Talep Et':'Request BAFO','BAFO İptal':'Cancel BAFO','BAFO’yu Kabul Et':'Accept BAFO','Teklifi Kabul Et':'Accept Offer',
  'KARŞILAŞTIRMA KURALI':'COMPARISON RULE','İlk teklif korunur; BAFO ayrı tur olarak kaydedilir.':'The initial offer is preserved; BAFO is recorded as a separate round.',
  'Kabul Sonrası İşlemler':'Post-Acceptance Transactions','Devam Eden İşlemler':'Ongoing Transactions','Tamamlanan İşlemler':'Completed Transactions',
  'Kabul sonrası devam eden işlem yok.':'There are no ongoing post-acceptance transactions.','Tamamlanan işlem yok.':'There are no completed transactions.',
  'İşlem Merkezine dön':'Back to Transaction Center','WEONDU İŞLEM ODASI LITE':'WEONDU TRANSACTION ROOM LITE','İşlem Odası':'Transaction Room',
  'Kaynak İşlemi Aç':'Open Source Transaction','İşlem Bağlantılı Görüşme':'Transaction-linked Meeting','Connect Merkezi':'Connect Center',
  'Yeni görüşme zamanı öner':'Suggest a new meeting time','İşlem Durumu':'Transaction Status','Açılış':'Opened',
  'Dört Göz Kuralı Nasıl Çalışır?':'How does the Four-Eyes Rule work?','Ekip & Yetki Matrisini Aç':'Open Team & Permission Matrix',
  'İŞLEM YÜRÜTME MOTORU':'TRANSACTION EXECUTION ENGINE','Milestone / Teslim / Onay Akışı':'Milestone / Delivery / Approval Flow',
  'Aşamayı Onayla':'Approve Milestone','Onayımı Geri Al':'Withdraw My Approval','Aşama koşullarını düzenle':'Edit milestone conditions','Koşulları Kaydet':'Save Conditions','Aşamaya belge ekle':'Add document to milestone',
  'KURUMSAL KARAR KUYRUĞU':'CORPORATE DECISION QUEUE','Onay Bekleyenler':'Pending Approvals','BENİM SIRAM':'MY TURN','Bekleyen Kurum İçi Onaylar':'Pending Internal Approvals',
  'Bekleyen kurum içi onayınız yok.':'You have no pending internal approvals.','İşlem Odasını Aç':'Open Transaction Room','Karar notu / ret gerekçesi':'Decision note / rejection reason',

  // Connect
  'Connect merkezine dön':'Back to Connect Center','İş Bağlantılı Görüşmeler':'Business-linked Meetings','Yanıt Bekleyen':'Awaiting Response','Planlanan':'Scheduled','Geçmiş':'History',
  'Yanıt bekleyen Connect talebi yok.':'There are no Connect requests awaiting response.','Planlanmış Connect görüşmesi yok.':'There are no scheduled Connect meetings.',
  'Kapanmış Connect kaydı yok.':'There are no closed Connect records.','Talep Eden':'Requested By','Önerilen Zaman':'Proposed Time','Kesin Zaman':'Confirmed Time',
  'Henüz belirlenmedi':'Not set yet','dakika':'minutes','Yanıt notu:':'Response note:','Bağlı Kaydı Aç':'Open Linked Record','Görüşmeye Katıl':'Join Meeting',
  'Görüşme Talebini Sonuçlandır':'Resolve Meeting Request','Planlanan Görüşme':'Scheduled Meeting',
  'Önerilen görüşme zamanı':'Proposed meeting time','Connect Görüşmesi İste':'Request Connect Meeting','Kesin görüşme zamanı':'Confirmed meeting time',
  'Görüşme bağlantısı':'Meeting link','Görüşmeyi Kabul Et':'Accept Meeting','Red notu':'Rejection note','Görüşme zamanı':'Meeting time',
  'Görüşme Bilgilerini Güncelle':'Update Meeting Details','Görüşmeyi İptal Et':'Cancel Meeting','Görüşme Tamamlandı':'Meeting Completed',

  // Wallet / billing / pricing
  'WEONDU CÜZDAN & FATURALAMA':'WEONDU WALLET & BILLING','KİŞİSEL CÜZDAN':'PERSONAL WALLET','ŞİRKET CÜZDANI':'COMPANY WALLET',
  'Kişisel Credit':'Personal Credits','Şirket Credit':'Company Credits','Şu anki ödeme':'Current payment','Ödeme yöntemi':'Payment method','Ödenecek toplam':'Total due',
  'Şirket Credit Al':'Get Company Credits','ÖDEME YÖNTEMLERİ':'PAYMENT METHODS','Hazır kanal mimarisi':'Payment channel architecture',
  'FATURA BİLGİLERİ':'BILLING INFORMATION','Kişisel':'Personal','Ad / Fatura unvanı':'Name / Billing title','Vergi / T.C. bilgisi':'Tax / ID information',
  'Vergi dairesi':'Tax office','Fatura e-postası':'Billing email','Fatura Bilgilerini Kaydet':'Save Billing Information','Şirket unvanı':'Company legal name',
  'Fatura adresi':'Billing address','Şirket Fatura Bilgilerini Kaydet':'Save Company Billing Information','ÖDEME & BELGE GEÇMİŞİ':'PAYMENT & DOCUMENT HISTORY',
  'Son işlemler':'Recent transactions','Henüz Credit alımı yok.':'No Credit purchase yet.','ŞİRKET':'COMPANY','KİŞİSEL':'PERSONAL',
  'Kasım sonuna kadar WEONDU’da her şey ücretsiz!':'Everything on WEONDU is free until the end of November!',
  'WEONDU ÜCRETLENDİRME':'WEONDU PRICING','Giriş kolay. Kullanım arttıkça ölçeklenen sade model.':'Easy to start. A simple model that scales with usage.',
  'TİCARİ DÖNEM':'COMMERCIAL PERIOD','Ücretsiz Hesap Aç':'Create Free Account','GİRİŞ':'ENTRY','temel erişim':'basic access','YOĞUN KULLANIM':'HIGH USAGE',
  'KULLANIM BİRİMİ':'USAGE UNIT','liste değeri':'list value','API çağrısı başına gizli ücret yok':'No hidden fee per API call',
  'Kredi tüketimi aksiyondan önce görünür':'Credit usage is shown before the action','Kullanılmayan özellik için zorunlu paket yükseltme yok':'No forced plan upgrade for unused features',
  'ŞEFFAFLIK':'TRANSPARENCY','Neler paket fiyatına dahil değildir?':'What is not included in the package price?','Üçüncü taraf giderleri':'Third-party costs',
  'İnsan emeği yoğun hizmetler':'Human-intensive services','Reklam ve görünürlük':'Advertising and visibility','Haricî ödeme':'External payment',
  'ŞU ANDA':'CURRENTLY','Özel açılış dönemi devam ediyor.':'The special launch period is ongoing.','Ticari ücretlendirme aktif.':'Commercial pricing is active.',

  // Settings / company
  'Kişisel Bilgiler':'Personal Information','Görev / Ünvan':'Role / Title','İlgi Alanlarım ve Hobilerim':'My Interests and Hobbies','SANA ÖZEL':'FOR YOU',
  'İş ilgi alanları':'Business interests','Hobiler':'Hobbies','Sevdiğim / takip etmek istediğim konular':'Topics I like / want to follow','Önerilere etkisi':'Impact on recommendations',
  'Etkisiz':'None','Çok düşük':'Very low','Düşük':'Low','Orta':'Medium','Yüksek':'High','Çok yüksek':'Very high','İlgi Alanlarımı Kaydet':'Save My Interests',
  'WEONDU BUSINESS · ŞİRKET':'WEONDU BUSINESS · COMPANY','ŞİRKET PROFİLİ':'COMPANY PROFILE',
  'Şirket web sitesini aç →':'Open company website →','WEONDU kaydı':'WEONDU record',

  // Promotion
  'Duraklatıldı':'Paused','Öne Çıkar':'Boost','Hedefli Tanıtım':'Targeted Promotion','Sponsorluk':'Sponsorship',
  'Tanıtılacak kayıt':'Item to promote','Seçin':'Select','Ürün':'Product','Kampanya adı':'Campaign name','Hedef':'Objective','Görünürlük':'Visibility',
  'Nitelikli ziyaret':'Qualified visit','Başvuru':'Application','Süre · gün':'Duration · days','Gösterim alanları':'Placements','Arama':'Search','Ülkeler':'Countries',
  'Şehirler':'Cities','Sektörler':'Sectors','Kategoriler':'Categories','Kampanyayı Oluştur':'Create Campaign','WEONDU TANITIM & GÖRÜNÜRLÜK':'WEONDU PROMOTION & VISIBILITY',
  'İş değerini hızlandırın.':'Accelerate business value.','Ücretsiz tanıtım dönemi aktif.':'Free promotion period is active.','Şirket Tanıtımı':'Company Promotion',
  'Profesyonel Tanıtım':'Professional Promotion','Henüz kampanyanız yok.':'You have no campaigns yet.','Sürdür':'Resume',

  // Files / media
  'Dosya':'File','Dosya yüklemesi tamamlanmadan devam edemezsiniz.':'You cannot continue until the file upload is complete.',
  'Dosya yüklemeden devam edemezsiniz.':'You cannot continue without uploading a file.','Dosya boyutu sınırı aşıldı.':'File size limit exceeded.',
  'Bu dosya türü desteklenmiyor.':'This file type is not supported.','Dosya içeriği ile dosya türü eşleşmiyor.':'The file content does not match the declared file type.',
  'Dosya yüklemek için yeniden giriş yapın.':'Sign in again to upload a file.','Dosya yüklenemedi.':'File could not be uploaded.',
  'Dosya güvenli depolamaya yükleniyor…':'Uploading file to secure storage…','Değiştir / Kaldır':'Change / Remove',
  'Görsel, video veya PDF seçin':'Choose an image, video or PDF','Yükleniyor…':'Uploading…','Medyayı Temizle':'Clear Media',
  'Video yüklemesi tamamlanmadan devam edemezsiniz.':'You cannot continue until the video upload is complete.',
  'Yalnız MP4 veya WEONDU kamera kaydı yüklenebilir.':'Only MP4 or WEONDU camera recordings can be uploaded.',
  'Video boyutu 50 MB sınırını aşıyor.':'Video exceeds the 50 MB limit.','Video yüklemek için yeniden giriş yapın.':'Sign in again to upload a video.',
  'Video yüklenemedi.':'Video could not be uploaded.','Telefondan / bilgisayardan video seçin':'Choose video from phone / computer','Tanıtım videosu':'Introduction video',
  'Videoyu Kaldır':'Remove Video','Video yükleniyor…':'Uploading video…','Yeni çekilen video':'New recording','Tekrar Çek':'Record Again',
  'Videoyu Şimdi Çek':'Record Video Now','Arka Kamerayı Aç':'Open Rear Camera','Ön Kamerayı Aç':'Open Front Camera','Kaydı Başlat':'Start Recording','Kaydı Bitir':'Stop Recording','Kamerayı Değiştir':'Switch Camera',

  // System/error
  'Bağlantı kesildi. Aynı işlem kimliği korunuyor; bağlantı gelir gelmez işlem güvenli biçimde yeniden denenecek.':'Connection lost. The same operation ID is preserved; the transaction will be retried safely when the connection returns.',
  'Kaydediliyor…':'Saving…','İşlem kaydedildi.':'Transaction saved.','Yönetim giriş şifresi':'Management sign-in password',
  'Bu şifre yalnız şimdi gösterilir. Yetkili kişiye güvenli kanaldan iletin.':'This password is shown only now. Share it with the authorized person through a secure channel.',
  'Sayfa bulunamadı':'Page not found','Aradığınız kayıt mevcut olmayabilir, kaldırılmış olabilir veya bu kayda erişim yetkiniz bulunmayabilir.':'The record you are looking for may not exist, may have been removed, or you may not have permission to access it.',
  'Keşfete Git':'Go to Discover','Sistem işlemi tamamlanamadı':'System operation could not be completed','İşlem tamamlanamadı':'Transaction could not be completed',
  'Beklenmeyen bir hata oluştu. Güvenli biçimde yeniden deneyebilirsiniz.':'An unexpected error occurred. You can safely try again.',
  'Beklenmeyen bir hata oluştu. Tekrar deneyin; sorun sürerse destek kaydı oluşturun.':'An unexpected error occurred. Try again; if the problem persists, create a support request.',
  'Tekrar Dene':'Try Again','İçerik ve işlem bilgileri hazırlanıyor.':'Preparing content and transaction information.',
  'WEONDU geçici olarak bazı işlemleri tamamlayamıyor.':'WEONDU is temporarily unable to complete some operations.',
  'Bazı arka plan işlemlerinde gecikme var.':'Some background operations are delayed.'
}

const PATTERNS:Array<[RegExp,(m:RegExpMatchArray)=>string]>=[
  [/^(\d+) gün$/,m=>`${m[1]} days`],
  [/^(\d+) dakika$/,m=>`${m[1]} minutes`],
  [/^(\d+) yıl$/,m=>`${m[1]} years`],
  [/^Son: (.+)$/,m=>`Deadline: ${m[1]}`],
  [/^Son başvuru: (.+)$/,m=>`Application deadline: ${m[1]}`],
  [/^Termin (\d+) gün$/,m=>`Lead time ${m[1]} days`],
  [/^Termin: (\d+) gün$/,m=>`Lead time: ${m[1]} days`],
  [/^(\d+) aktif fırsat buldum\.$/,m=>`I found ${m[1]} active opportunities.`],
  [/^(\d+) beğeni · (\d+) yorum · (\d+) kayıt$/,m=>`${m[1]} likes · ${m[2]} comments · ${m[3]} saves`],
  [/^Açılış: (.+)$/,m=>`Opened: ${m[1]}`],
  [/^Revizyon (\d+)$/,m=>`Revision ${m[1]}`],
  [/^(\d+) tamamlandı$/,m=>`${m[1]} completed`]
]

const MONTHS:Record<string,string>={
  'Ocak':'January','Şubat':'February','Mart':'March','Nisan':'April','Mayıs':'May','Haziran':'June',
  'Temmuz':'July','Ağustos':'August','Eylül':'September','Ekim':'October','Kasım':'November','Aralık':'December'
}

function preserveSpace(source:string,value:string){
  const lead=source.match(/^\s*/)?.[0]||''
  const tail=source.match(/\s*$/)?.[0]||''
  return lead+value+tail
}

export function translateUiText(locale:Locale,text:string){
  if(locale!=='en'||!text)return text
  const trimmed=text.trim()
  if(!trimmed)return text
  const exact=EN[trimmed]
  if(exact)return preserveSpace(text,exact)
  for(const [pattern,replace] of PATTERNS){
    const match=trimmed.match(pattern)
    if(match)return preserveSpace(text,replace(match))
  }
  let date=trimmed
  for(const [tr,en] of Object.entries(MONTHS)) date=date.replace(new RegExp('\\b'+tr+'\\b','g'),en)
  if(date!==trimmed)return preserveSpace(text,date)
  return text
}

export function hasEnglishUiTranslation(text:string){
  return translateUiText('en',text)!==text
}
