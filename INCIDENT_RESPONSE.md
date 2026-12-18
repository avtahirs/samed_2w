# WEONDU — Incident Response

## 1. Önceliklendirme

**P0:** veri sızıntısı, tenant izolasyonu ihlali, admin yetki yükseltme, veri kaybı veya sistem genelinde kritik erişim problemi.  
**P1:** ana Business/Work işlem zincirinin kullanılamaması.  
**P2:** modül bazlı fonksiyon kaybı.  
**P3:** görsel veya düşük etkili hata.

## 2. İlk 15 Dakika

1. olayı P0–P3 olarak sınıflandır
2. etkilenen endpoint/RPC/tablo/rolü belirle
3. yeni deploy ile ilişkiliyse son yeşil sürüme dönmeyi değerlendir
4. veri güvenliği şüphesi varsa ilgili kullanıcı/feature erişimini geçici olarak kapat
5. log ve audit kanıtlarını koru
6. production verisinde toplu silme/temizleme yapma

## 3. Güvenlik Olayı

- ilgili secret'ları rotate et
- etkilenen kullanıcı oturumlarını iptal et
- Supabase Auth / Postgres / Storage loglarını koru
- RLS ve RPC EXECUTE grant'lerini karşılaştır
- `audit_logs` kayıtlarını değiştirilemez delil olarak koru
- olası veri kapsamını kullanıcı/şirket/işlem bazında çıkar
- gerekiyorsa hukuki bildirim yükümlülüklerini ayrıca değerlendir

## 4. Veri Bütünlüğü Olayı

- yazma trafiğini gerekirse sınırla
- en son güvenilir backup/PITR noktasını tespit et
- restore işlemini doğrudan production üzerine uygulamadan önce izole ortamda doğrula
- accepted terms, core_operations, transaction room ve audit kayıtlarını çapraz kontrol et

## 5. Kapanış

Olay kapanışı için:

- kök neden
- etkilenen kapsam
- kalıcı düzeltme
- test
- geri dönüş riski
- kullanıcı etkisi
- gerekiyorsa süreç değişikliği

dokümante edilir.

Geçici yama ile olay kapatılmaz; kalıcı düzeltme production'a alınmadan kapanış yapılmaz.
