export type HelpConcept={
  key:string
  title:string
  body:string
  actionLabel?:string
  actionHref?:string
}

export type RouteGuide={
  match:(pathname:string)=>boolean
  title:string
  summary:string
  steps:string[]
  concepts:string[]
}

export const HELP_CONCEPTS:Record<string,HelpConcept>={
  discover:{key:'discover',title:'Keşfet',body:'Ürün, hizmet, şirket, profesyonel ve iş fırsatlarını bulduğunuz değerlendirme alanıdır. İlk bakış ve kısa liste burada yapılır.',actionLabel:'Keşfet’e Git',actionHref:'/kesfet'},
  feed:{key:'feed',title:'Akış',body:'İçerik, uzmanlık, ilişki ve görünürlük alanıdır. Ticari teklif verilmez; içerikten fırsata geçiş yapılabilir.',actionLabel:'Akış’a Git',actionHref:'/akis'},
  trade:{key:'trade',title:'Ticaret Merkezi',body:'Talep, sunum, teklif, BAFO ve ticari kararların yürütüldüğü alandır. Kabulden sonraki icra İşlemler’e geçer.',actionLabel:'Ticaret Merkezine Git',actionHref:'/firsatlar'},
  transaction:{key:'transaction',title:'İşlem Odası',body:'Kabul edilen tek bir işlemin belge, onay, aşama, kanıt ve kapanış sürecinin yürütüldüğü güvenli çalışma alanıdır. İşlem Odası yalnız kabul edilmiş bir işlem için açılır.'},
  operations:{key:'operations',title:'Kabul Sonrası İşlemler',body:'Kabul edilmiş işlemlerin açık ve tamamlanmış İşlem Odalarını topluca gördüğünüz merkezdir.',actionLabel:'İşlemler Merkezine Git',actionHref:'/islemler'},
  connect:{key:'connect',title:'Connect',body:'Bir fırsat veya başvuru bağlamında tarafların yapılandırılmış görüşme başlatmasını sağlar. Bağlamdan kopuk serbest mesajlaşma değildir.'},
  bafo:{key:'bafo',title:'BAFO',body:'“Best and Final Offer” — Son ve En İyi Teklif turudur. Alıcı mevcut tekliflerden sonra nihai ticari koşulları ister.'},
  smarttag:{key:'smarttag',title:'SmartTag Lite',body:'Formdaki yapılandırılmış bilgilerden açıklanabilir etiketler üretir. Arama ve eşleşmeyi güçlendirir; tek başına doğrulama anlamına gelmez.'},
  capability:{key:'capability',title:'Kabiliyet Pasaportu',body:'Şirketin ne üretebildiğini veya hangi hizmeti verebildiğini; kapasite, makine, proses, sertifika ve hizmet alanlarıyla yapılandırır.'},
  billing:{key:'billing',title:'Faturalama Yönetimi',body:'Şirket Credit bakiyesi ve fatura bilgilerini yönetme yetkisidir. Şirket admini tam yetkilidir; diğer üyelerde Finans rolü üzerinden verilir.',actionLabel:'Yetki Verme Adımları',actionHref:'/firma#faturalama-yetkisi'},
  wallet:{key:'wallet',title:'Cüzdan & Faturalama',body:'Kişisel ve şirket Credit bakiyesi, ödeme yöntemleri, Credit yükleme ve fatura bilgileri bu alanda yönetilir.',actionLabel:'Cüzdana Git',actionHref:'/cuzdan'},
  credit:{key:'credit',title:'WEONDU Credit',body:'WEONDU içindeki ölçümlü kullanım birimidir. Credit bakiyesi kişisel veya şirket cüzdanında tutulur. Ücretsiz dönemde nominal kullanım ölçülebilir fakat gerçek tahsilat yapılmaz.'},
  work:{key:'work',title:'WEONDU Work',body:'Profesyonel profil, iş ilanı, başvuru ve aday değerlendirme alanıdır. Business ile aynı hesap altında ayrı çalışma kokpitidir.',actionLabel:'WEONDU Work’e Git',actionHref:'/work'},
  moderation:{key:'moderation',title:'Moderasyon & Güvenlik',body:'Küfür, hakaret, tehdit, şiddet, nefret söylemi ve ağır tacizi merkezi olarak denetleyen güvenlik katmanıdır.'},
  sponsorship:{key:'sponsorship',title:'Tanıtım & Görünürlük',body:'Öne Çıkar, Hedefli Tanıtım ve Sponsorluk seçeneklerinin yönetildiği görünürlük alanıdır. Görünürlük güven veya doğrulama satın almak değildir.',actionLabel:'Tanıtım & Görünürlük Merkezine Git',actionHref:'/tanitim'},
  permissions:{key:'permissions',title:'Ekip & Yetki Matrisi',body:'Şirket içindeki kullanıcıların hangi işlemleri görebileceğini ve yapabileceğini fonksiyonel roller üzerinden belirler.',actionLabel:'Ekip & Yetki Matrisine Git',actionHref:'/firma#ekip'},
  demand:{key:'demand',title:'Talep Oluşturma',body:'Ürün veya hizmet ihtiyacınızı yapılandırılmış biçimde yayınlar. Ürün ve hizmet talebi türleri Ticaret Merkezinden seçilir.',actionLabel:'Ticaret Merkezine Git',actionHref:'/firsatlar'},
  goodsDemand:{key:'goodsDemand',title:'Ürün Arıyorum',body:'Satın almak veya tedarik etmek istediğiniz ürünü yapılandırılmış talep olarak yayınlar.',actionLabel:'Ürün Arıyorum',actionHref:'/firsatlar/yeni?kind=goods_demand'},
  serviceDemand:{key:'serviceDemand',title:'Hizmet Arıyorum',body:'İhtiyacınız olan kurumsal veya profesyonel hizmeti yapılandırılmış talep olarak yayınlar.',actionLabel:'Hizmet Arıyorum',actionHref:'/firsatlar/yeni?kind=service_demand'},
  supply:{key:'supply',title:'Sunum Oluşturma',body:'Satabileceğiniz ürün, hizmet veya kapasiteyi yapılandırılmış biçimde yayınlar. Ürün ve hizmet sunumu türleri Ticaret Merkezinden seçilir.',actionLabel:'Ticaret Merkezine Git',actionHref:'/firsatlar'},
  goodsSupply:{key:'goodsSupply',title:'Sunum Oluştur',body:'Satabileceğiniz ürün veya kapasiteyi yapılandırılmış sunum olarak yayınlar.',actionLabel:'Sunum Oluştur',actionHref:'/firsatlar/yeni?kind=goods_supply'},
  serviceSupply:{key:'serviceSupply',title:'Hizmet Sunuyorum',body:'Verebildiğiniz kurumsal veya profesyonel hizmeti yapılandırılmış sunum olarak yayınlar.',actionLabel:'Hizmet Sunuyorum',actionHref:'/firsatlar/yeni?kind=service_supply'},
  applicant:{key:'applicant',title:'Adayları Gör',body:'Şirket ilanına gelen başvuruları ve aday profil sinyallerini görme yetkisidir. Yalnız yetkili işe alım kullanıcılarına açılır.',actionLabel:'Yetki Matrisi',actionHref:'/firma#ekip'}
}

export const ROUTE_GUIDES:RouteGuide[]=[
  {match:p=>p==='/dashboard',title:'Business Ana Panel',summary:'Burada bütün modülleri öğrenmek zorunda değilsiniz. Önce yapmak istediğiniz işi seçin; WEONDU sizi doğru bölüme götürür.',steps:['Bir ürün veya hizmet arıyorsanız Talep Açın.','Bir ürün veya hizmet sunuyorsanız Sunum Oluşturun.','Gelen ve verdiğiniz teklifleri Ticaret alanında yönetin.','Kabul edilmiş işlerde İşlem Odasını kullanın.'],concepts:['demand','supply','trade','transaction']},
  {match:p=>p.startsWith('/kesfet'),title:'Keşfet',summary:'Bulma ve değerlendirme alanı. Önce uygun fırsatı veya profili bulun; işlem başlatmak için ilgili karta geçin.',steps:['Arama veya filtre ile ihtiyacınızı daraltın.','Kartları karşılaştırın ve detayını açın.','Uygun kayıtta teklif, Connect veya ilgili aksiyona geçin.'],concepts:['discover','connect','smarttag','capability']},
  {match:p=>p.startsWith('/akis'),title:'Akış',summary:'İçerik ve ilişki alanı. Değerli içerikleri takip edin; uygun olduğunda içerikten fırsata geçin.',steps:['İçerikleri inceleyin veya gönderi oluşturun.','İlgili gönderiyi kaydedin, paylaşın veya yorumlayın.','Ticari fırsata dönüşecekse bağlı fırsata geçin.'],concepts:['feed','trade','moderation']},
  {match:p=>p==='/firsatlar/yeni',title:'Talep / Sunum Oluşturma',summary:'Ürün veya hizmet için aradığınızı ya da sunduğunuzu yapılandırılmış kayıt olarak oluşturduğunuz alandır.',steps:['Kayıt türünü seçin.','İhtiyaç veya kapasite bilgilerini doldurun.','Gerekirse medya ve ticari koşulları ekleyin.','Kaydı yayınlayın.'],concepts:['demand','supply','smarttag']},
  {match:p=>p.startsWith('/firsatlar')||p.startsWith('/teklifler'),title:'Ticaret Merkezi',summary:'Talep, sunum, teklif ve ticari karar alanı. Kabulden sonra süreç İşlem Odasına taşınır.',steps:['Talep veya sunumu inceleyin.','Teklif/ilgi gönderin ya da gelen teklifleri karşılaştırın.','Gerekirse BAFO turu başlatın.','Kabul sonrası İşlem Odasına geçin.'],concepts:['trade','bafo','connect','transaction','smarttag']},
  {match:p=>p.startsWith('/islemler'),title:'Kabul Sonrası İşlemler',summary:'Kabulden sonraki icra ve kapanış alanı. Belge, onay ve aşama takibi burada yapılır.',steps:['İşlem durumunu ve tarafları kontrol edin.','Gerekli belge ve onay adımlarını tamamlayın.','Aşamaları kanıtlarıyla kapatın.','Sonucu ve kapanışı kaydedin.'],concepts:['operations','transaction','permissions']},
  {match:p=>p.startsWith('/work'),title:'WEONDU Work',summary:'İş ve profesyonel alanı. Profil, ilan, başvuru ve aday değerlendirme aynı akışta yürütülür.',steps:['Profesyonelseniz profilinizi tamamlayın.','İş arıyorsanız ilanları inceleyip başvurun.','Şirketseniz ilan yayınlayın ve adayları yetki çerçevesinde değerlendirin.'],concepts:['work','applicant','permissions','moderation']},
  {match:p=>p.startsWith('/cuzdan'),title:'Cüzdan & Faturalama',summary:'Kişisel ve şirket Credit bakiyesi, ödeme yöntemleri ve fatura bilgileri bu alanda yönetilir.',steps:['Kişisel veya şirket cüzdanınızı seçin.','Şirket cüzdanı için Faturalama Yönetimi yetkinizi kontrol edin.','Credit yükleme, ödeme yöntemi ve fatura bilgilerini buradan yönetin.'],concepts:['wallet','credit','billing','permissions']},
  {match:p=>p.startsWith('/ucretlendirme'),title:'WEONDU Ücretlendirme',summary:'WEONDU’nun paket, Credit ve ücretsiz dönem modelini bu sayfada görebilirsiniz.',steps:['Özel açılış dönemi koşullarını inceleyin.','Paket ve Credit yapısını karşılaştırın.','Ücretli dönem başladığında güncel koşulları buradan kontrol edin.'],concepts:['credit','wallet','billing']},
  {match:p=>p.startsWith('/tanitim'),title:'Tanıtım & Görünürlük',summary:'Öne Çıkar, Hedefli Tanıtım ve Sponsorluk seçeneklerini bu merkezden yönetin.',steps:['Tanıtılacak kaydı seçin.','Tanıtım ürününü ve hedefi belirleyin.','Süre, yerleşim ve hedeflemeyi ayarlayın.','Kampanya performansını takip edin.'],concepts:['sponsorship','credit']},
  {match:p=>p.startsWith('/firma'),title:'Şirket Merkezi',summary:'Şirket bilgileri, ekip, roller, yetkiler, politikalar ve finansal sınırlar tek merkezde yönetilir.',steps:['Şirket profilini tamamlayın.','Ekip üyelerini ve rollerini belirleyin.','Gerekirse işlem politikaları ve parasal yetki sınırlarını tanımlayın.'],concepts:['permissions','billing','capability']},
  {match:p=>p.startsWith('/admin'),title:'WEONDU Yönetim',summary:'Platform yönetim alanıdır. Yalnız size verilen yönetim yetkileri görünür; kritik işlemler denetim kaydına alınır.',steps:['İlgili yönetim alanını seçin.','Görüntüleme ve işlem yetkisi ayrımını koruyun.','Kritik değişikliklerde audit kaydını kontrol edin.'],concepts:['moderation','sponsorship','permissions']}
]

export function routeGuide(pathname:string){
  return ROUTE_GUIDES.find(g=>g.match(pathname))||{
    match:()=>true,title:'WEONDU Rehberi',
    summary:'WEONDU çok fonksiyonlu bir sistemdir; yalnız yapmak istediğiniz işle ilgili alanı kullanmanız yeterlidir.',
    steps:['Önce hedefinizi belirleyin.','İlgili bölüme geçin.','Teknik kavramlarda bilgi işaretini kullanın.'],
    concepts:['discover','feed','trade','transaction','work']
  }
}
