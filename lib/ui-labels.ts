export const statusLabels:Record<string,string>={
  active:'Aktif',
  open:'Açık',
  offered:'Teklif Alıyor',
  quotes_received:'Teklif Alıyor',
  submitted:'Gönderildi',
  requested:'Talep Edildi',
  reviewing:'İnceleniyor',
  shortlisted:'Kısa Liste',
  matched:'Eşleşti',
  accepted:'Kabul Edildi',
  offer_accepted:'Teklif Kabul Edildi',
  awaiting_approval:'Onay Bekliyor',
  diagnosis:'Teşhis',
  repairing:'Tamirde',
  testing:'Testte',
  in_transit:'Yolda',
  delivered:'Teslim Edildi',
  return_transit:'Geri Gönderimde',
  completed:'Tamamlandı',
  returned:'İade Edildi',
  published:'Yayında',
  pending:'İnceleme Bekliyor',
  approved:'Onaylandı',
  verified:'Doğrulandı',
  rejected:'Reddedildi',
  cancelled:'İptal Edildi',
  withdrawn:'Geri Çekildi',
  closed:'Kapalı',
  filled:'Pozisyon Doldu',
  draft:'Taslak',
  failed:'Başarısız'
}

export const urgencyLabels:Record<string,string>={
  normal:'Normal',
  urgent:'Acil',
  production_stopped:'Üretim Durdu'
}

export function statusLabel(status?:string|null){
  if(!status)return '—'
  return statusLabels[status]||status
}

export function urgencyLabel(value?:string|null){
  if(!value)return '—'
  return urgencyLabels[value]||value
}

export function statusTone(status?:string|null){
  if(!status)return 'neutral'
  if(['completed','accepted','approved','verified','published'].includes(status))return 'success'
  if(['pending','requested','reviewing','shortlisted','awaiting_approval','quotes_received','offered','testing','diagnosis','in_transit','delivered','return_transit','returned','offer_accepted'].includes(status))return 'warning'
  if(['rejected','cancelled','withdrawn','failed'].includes(status))return 'danger'
  return 'neutral'
}
