export const PRICING = {
  earlyAccess:{
    active:true,
    label:'ÖZEL AÇILIŞ DÖNEMİ',
    title:'WEONDU erişimi Kasım sonuna kadar ücretsiz',
    description:'WEONDU, özel açılış döneminde Faz 1 kapsamındaki platform özelliklerini Kasım sonuna kadar ücretsiz sunar. Ücretlendirmeye geçiş tarihi ve koşulları önceden, açık ve şeffaf biçimde duyurulur.'
  },
  buyerPersonal:{
    name:'Buyer / Personal',
    monthlyUsd:0,
    description:'Keşfetmek, içerik ve profesyonel ağ içinde yer almak için düşük sürtünmeli giriş katmanı.'
  },
  businessAccess:{
    name:'Business Access',
    monthlyUsd:29,
    yearlyUsd:290,
    includedUsers:2,
    description:'Şirketler için WEONDU Business çekirdeğine sürekli erişim.'
  },
  unlimitedDigital:{
    name:'Unlimited Digital',
    monthlyUsd:299,
    yearlyUsd:2990,
    includedUsers:4,
    description:'Yoğun dijital kullanım için aylık veya yıllık sınırsız platform paketi.'
  },
  credit:{
    label:'WEONDU Credit',
    listValueUsd:1,
    typicalMin:10,
    typicalMax:250,
    highValueCap:250,
    description:'Krediye bağlı ticari aksiyonlarda kullanılan şeffaf kullanım birimi. İşlemden önce gerekli kredi miktarı gösterilir.'
  }
} as const
