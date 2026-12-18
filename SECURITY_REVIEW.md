# WEONDU — Production Security Review

**Denetim tarihi:** 2 Ekim 2026  
**Kapsam:** Supabase public schema, RPC EXECUTE yüzeyi, RLS ve Storage  
**Güncel migration:** 045_foreign_key_covering_indexes.sql

## 1. RLS

Canlı Supabase üzerinde public schema içindeki normal tablolar tarandı.

**Sonuç:** Staging üzerinde public schema içindeki **62/62 normal tabloda RLS açık**; RLS kapalı public tablo bulunmuyor.

## 2. Anonymous SECURITY DEFINER yüzeyi

Migration 042 sonrası anonim çalıştırılabilen SECURITY DEFINER fonksiyon sayısı 10'dan 9'a indirildi. Kaldırılan fonksiyon eski `public_work_job_detail(uuid)` idi; uygulama `public_work_job_detail_v2(uuid)` kullanıyor.

Kalan 9 fonksiyon bilinçli public read yüzeyidir:

- `directory_capability_count` — directory sayfasında yalnız toplu kabiliyet sayısı
- `directory_market_feed` — aktif public ticari kayıt özeti
- `public_content_feed` — yayınlanmış Akış içeriği
- `public_discovery_feed` — Keşfet public feed
- `public_market_post_detail` — aktif public fırsat/sunum detayı
- `public_related_content` — yayınlanmış bağlı içerik özeti
- `public_transfer_listing_detail` — yayınlanmış Devir ilan detayı
- `public_work_job_detail_v2` — yayınlanmış ve süresi geçmemiş Work ilanı detayı
- `public_work_job_feed` — yayınlanmış ve süresi geçmemiş Work ilanları

Bu fonksiyonlar public ürün yüzeyinin parçasıdır. Anon erişimlerinin kapatılması Keşfet/Akış/Work/devir public keşfini bozacaktır. Yeni public SECURITY DEFINER eklenmesi ayrıca güvenlik incelemesi gerektirir.

## 3. Authenticated SECURITY DEFINER yüzeyi

Advisor uyarısı genel sınıftır; authenticated RPC kullanımı WEONDU'nun kontrollü işlem tasarımının önemli parçasıdır. Fonksiyon içi yetki kontrolleri RLS ile birlikte kullanılmaktadır.

Migration 043 ile kullanılmayan/eski authenticated RPC yüzeyi 129'dan 119'a düşürüldü. EXECUTE kaldırılan legacy fonksiyonlar:

- `create_company_for_current_user`
- `create_content_post`
- `create_content_post_v2`
- `create_job_posting`
- `create_market_post`
- `create_market_post_v2`
- `create_market_post_v3`
- `create_repair_request`
- `update_account_settings`
- `work_job_applicants`

Aktif uygulama ve testler güncel RPC sürümlerine taşındı. Test setine legacy fonksiyonların authenticated EXECUTE alamadığını doğrulayan regresyon testi eklendi.

## 4. Admin sınırı

`is_admin()` yalnız:

- aktif admin profili
- JWT assurance level = `aal2`

birlikte sağlandığında true döner.

Admin mutation RPC'leri `is_admin()` üzerinden bu sınırı kullanır. Uygulama tarafında admin sayfaları da TOTP/AAL2 zorunluluğuna yönlendirilir.

## 5. Storage

### Public-read medya bucket'ları

`content-media` ve `opportunity-media` public-read'dir; bu seçim Akış ve Keşfet'in anonim medya gösterebilmesi için bilinçlidir.

Upload/delete yetkisi authenticated kullanıcı, kullanıcı kök klasörü ve `owner_id` ile sınırlandırılır.

Migration 042 ile bucket seviyesinde:

- maksimum dosya: 25 MB
- MIME allowlist: JPG, PNG, WEBP, MP4, PDF

uygulandı.

### Private bucket'lar

- `provider-docs` — private
- `request-media` — private
- `transaction-room-docs` — private
- `transfer-media` — private

`transaction-room-docs` için migration 042 ile 20 MB limit ve JPG/PNG/WEBP/MP4/PDF allowlist eklendi. Erişim transaction room + şirket + shared/internal katmanına göre Storage RLS ile sınırlandırılmıştır.

### Bucket envanteri

Staging doğrulamasında altı ana bucket kontrol edildi: **2 public** (`content-media`, `opportunity-media`) ve **4 private** (`provider-docs`, `request-media`, `transaction-room-docs`, `transfer-media`). Upload/read politikaları bucket, kullanıcı/şirket/işlem kapsamı ve gerekli yerlerde klasör sahipliği üzerinden sınırlandırılmıştır.

## 6. Açık external production ayarı

Supabase Security Advisor şu anda **Leaked Password Protection Disabled** uyarısı veriyor.

Bu SQL migration ile değil Supabase Auth proje ayarıyla açılmalıdır. Production'a geçmeden önce zorunludur.

## 7. Advisor sayıları

Migration 045 sonrası:

- anonymous SECURITY DEFINER executable: **9** — bilinçli public read yüzeyi
- authenticated SECURITY DEFINER executable: **120** — aktif işlem/RLS helper yüzeyi; yeni fonksiyonlarda allowlist kuralı uygulanmalı
- leaked password protection: **1 açık uyarı**

## 8. Performance Advisor

Migration 045 ile Supabase Performance Advisor tarafından bildirilen **42 adet unindexed foreign key** bulgusu için covering index eklendi. Yeniden kontrolde `unindexed_foreign_keys` bulgusu **0** oldu. Taze staging ortamındaki `unused_index` kayıtları kullanım geçmişi oluşmadığı için release blocker olarak değerlendirilmez; gerçek trafik sonrası yeniden incelenmelidir.

## 9. Sonuç

Kod/veritabanı tarafında bu güvenlik turunda bulunan somut gereksiz RPC yüzeyleri kaldırıldı; Storage limitleri database seviyesine taşındı ve public/private bucket sınırları doğrulandı.

Bölüm 2'nin platform paneli gerektiren kalan maddesi leaked-password protection'ın açılmasıdır. SMTP/domain/redirect gibi diğer external ayarlar Production Readiness'in ayrı bölümünde ele alınacaktır.
