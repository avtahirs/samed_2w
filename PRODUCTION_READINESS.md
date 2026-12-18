# WEONDU — Production Readiness Sıralı Çalışma Planı

Bu belge yeni özellik listesi değildir. Faz 1 çekirdeğini production'a çıkarılabilir seviyeye getirmek için uygulanacak **sıralı kapanış planıdır**.

## Bölüm 1 — Kaynak ve Dokümantasyon Senkronu

**Durum: TAMAMLANDI**

- README güncel mimariye göre yenilendi.
- Developer handoff ve migration referansları 045'e kadar güncellendi.
- QA raporu Business / Work / Akış son durumuna göre güncellendi.
- Production bağımlılıkları ayrı listelendi.
- UI/navigation standardı dokümante edildi.

**Çıkış ölçütü:** Dokümanlarda eski migration, eski marka hiyerarşisi veya kaldırılmış fonksiyon akışı bulunmaması.

---

## Bölüm 2 — Supabase Production Güvenlik Denetimi

**Durum: KOD/VERİTABANI TARAFI TAMAMLANDI — PLATFORM AYARI BEKLİYOR**

Yapılacaklar:

1. Security Advisor bulgularını yeniden çek.
2. Kalan SECURITY DEFINER fonksiyonlarını şu sınıflara ayır:
   - bilinçli public
   - authenticated-only
   - internal helper
   - düzeltilmesi gereken
3. `anon` / `authenticated` EXECUTE izinlerini gerçek allowlist ile karşılaştır.
4. RLS olmayan veya gevşek tablo/politika var mı kontrol et.
5. Storage bucket public/private politikasını tablo bazında doğrula.
6. Auth leaked-password protection production ayarını kontrol et.
7. Admin AAL2/TOTP sınırını doğrula.
8. Bulguları kodla çözülebiliyorsa migration ile kapat.

Tamamlananlar:
- Staging üzerinde 62/62 public tablo için RLS açık olduğu doğrulandı.
- Eski public Work detail RPC kaldırıldı.
- Legacy authenticated RPC EXECUTE yüzeyi 10 fonksiyon azaltıldı.
- Public medya ve İşlem Odası bucket limit/MIME allowlist'leri database seviyesine taşındı.
- Storage envanteri doğrulandı: 2 public ve 4 private bucket; private read politikaları kullanıcı/şirket/işlem kapsamıyla sınırlı.
- Kalan 9 anonim SECURITY DEFINER public read yüzeyi olarak sınıflandırıldı.
- Ayrıntılı sonuç `SECURITY_REVIEW.md` içine yazıldı.

Ek tamamlanan performans sertleştirmesi:
- Performance Advisor'daki 42 adet foreign key index eksiği migration 045 ile kapatıldı.
- Yeniden kontrolde `unindexed_foreign_keys` bulgusu kalmadı.

Kalan external ayar:
- Supabase Auth **Leaked Password Protection** etkinleştirilmeli.

**Çıkış ölçütü:** Açıklanamayan security advisor bulgusu ve gereksiz anonim RPC erişimi kalmaması.

---

## Bölüm 3 — Gerçek Staging E2E Turu

**Durum: TEST HARNESS HAZIR — DISPOSABLE STAGING BRANCH BEKLİYOR**

Ayrı disposable staging üzerinde gerçek:

- GoTrue
- PostgREST
- Storage
- Auth redirect
- browser session/cookie

kullanılarak test edilir.

Roller:

- Business müşteri
- Servis / sağlayıcı
- Work profesyonel
- Admin

Kritik zincirler:

- signup / e-posta doğrulama / login / logout
- şifre sıfırlama
- onboarding
- Talep → Teklif → BAFO → Kabul → İşlem Odası → Kapanış
- Akış → Fırsat
- Akış → Work ilanı
- İş ilanı → Başvuru → İnceleme → Kısa Liste → Sonuç
- Servis temel uçtan uca akış
- Kirala: teklif kabulü → İşlem Odası → teslim → iade → karşılıklı kapanış
- Devir: teklif kabulü → İşlem Odası → karşılıklı kapanış

Hazırlanan otomasyon:
- `tests/live-supabase.mjs` güncel RPC sürümlerine taşındı.
- Gerçek GoTrue login, TOTP/AAL2, Storage, Servis, Business ve Work çekirdek akışları aynı disposable run içinde doğrulanacak.
- Legacy RPC kullanımına bağımlılık kaldırıldı.
- CI, live E2E dosyasının JavaScript syntax kontrolünü de yapıyor.

Branch oluşturulmadan önce Supabase branch maliyeti kullanıcı tarafından ayrıca onaylanmalıdır.

**Çıkış ölçütü:** Kritik yol P0/P1 hata olmadan tamamlanmalı.

---

## Bölüm 4 — Production Auth / E-posta / Domain

**Durum: KOD TARAFI HAZIR — EXTERNAL PLATFORM AYARLARI BEKLİYOR**

- production domain
- HTTPS
- Supabase Site URL
- redirect allowlist
- gerçek SMTP
- signup confirmation
- password reset mail
- e-posta şablonları
- bounce/delivery takibi
- leaked-password protection

Kod tarafında tamamlananlar:
- role göre login yönlendirmesi
- signup confirmation callback
- password reset callback
- aktif olmayan hesabın girişinin reddedilmesi
- production HTTPS environment validation
- auth ekranlarında ortak WEONDU kabuğu
- robots/sitemap ile private alanların crawler dışı tutulması

External kalanlar:
- Supabase Site URL / redirect allowlist
- gerçek SMTP ve deliverability
- leaked password protection
- production domain/HTTPS DNS/hosting bağlantısı

**Çıkış ölçütü:** Gerçek bir dış e-posta adresi ile kayıt, doğrulama ve reset zinciri başarıyla tamamlanmalı.

---

## Bölüm 5 — Operasyonel Güvenlik

**Durum: RUNBOOK VE KOD KORUMALARI HAZIR — ALTYAPI AYARLARI BEKLİYOR**

- WAF/rate limit
- uygulama ve auth rate limit
- monitoring
- error alerting
- audit/log retention
- backup
- PITR
- secret rotation planı
- incident response temel prosedürü

Kod/doküman tarafında tamamlananlar:
- HTTP güvenlik başlıkları güçlendirildi
- HSTS production'da etkin
- CSP / frame / referrer / permissions / COOP başlıkları tanımlı
- health endpoint standardize edildi
- `OPERATIONS_RUNBOOK.md`
- `INCIDENT_RESPONSE.md`
- `RELEASE_CHECKLIST.md`

External kalanlar:
- GitHub `main` branch protection / required status checks etkinleştirilmeli.
- WAF/rate limit
- monitoring/error alerting
- backup/PITR ayarları
- restore tatbikatı
- secret rotation'ın deployment secret store üzerinde uygulanması

**Çıkış ölçütü:** Production olayına müdahale ve geri dönüş mekanizması tanımlı ve test edilmiş olmalı.

---

## Bölüm 6 — Son UX / Responsive / Pilot Kabul

**Durum: OTOMATİK KONTROLLER HAZIR — GERÇEK CİHAZ/PİLOT TURU BEKLİYOR**

- desktop
- tablet
- mobile
- boş durumlar
- uzun metinler
- 1–8 medya
- JPG/PNG/WEBP/MP4/PDF
- upload başarısızlığı
- çift tıklama / tekrar submit
- geri/ileri navigasyon
- hata mesajları
- loading durumları
- destructive action görünürlüğü
- Business / Work menü tutarlılığı
- pilot kullanıcı kabul turu

Kod tarafında ayrıca tamamlananlar:
- CI superseded run'ları iptal edecek concurrency kuralına alındı ve GitHub Actions Node 24 tabanlı güncel action sürümlerine geçirildi.
- Business, Akış, Servis talep medyası, sağlayıcı doğrulama belgeleri, Devir medyası ve İşlem Odası belgelerinde binary dosyalar Server Action üzerinden taşınmıyor; tarayıcıdan doğrudan Supabase Storage'a yükleniyor.
- Server Action gövde sınırı 2 MB'a indirildi; action katmanı yalnız küçük form verisi ve Storage referanslarını taşır.
- Doğrudan yüklenen dosyalar sunucuda sahiplik/yol, MIME, gerçek dosya imzası ve boyut açısından yeniden doğrulanır.
- Business/Akış medya yayınında en fazla 8 dosya, dosya başına 25 MB ve toplam 80 MB sınırı hem istemci hem sunucu tarafında uygulanır.
- Kirala ve Devir modülleri `active` statüsüne taşındı.
- Kirala `returned` durumu artık İşlem Odasını erken kapatmıyor; ayrı `completed` kapanışı eklendi.
- Kirala ve Devir kapanışı İşlem Odası'ndaki üç zorunlu adımın iki tarafça onaylanmasına bağlandı.
- Kabul sonrası taraflar doğrudan İşlem Odasına yönlendiriliyor.

Hazır otomatik kontroller:
- environment doğrulaması
- typecheck
- production build
- HTTP smoke
- browser auth/cockpit smoke
- mobil/tablet yatay taşma smoke
- boş durum ve validation hata görünürlüğü smoke
- destructive action teyidi
- hızlı çift gönderim koruması
- DB/RLS regresyon testleri
- live Supabase E2E harness

Gerçek cihaz/pilot üzerinde tamamlanacaklar:
- desktop/tablet/mobile görsel tur
- medya 1–8 dosya
- uzun metin ve boş durum
- double-submit ve geri/ileri navigasyon
- kullanıcı kabul turu

**Çıkış ölçütü:** P0 hata = 0, P1 hata = 0; kalan P2/P3 maddeler dokümante edilmiş olmalı.

---

## Faz 1 Dışında Tutulabilecek Entegrasyonlar

Aşağıdakiler pilot çekirdeği açmak için zorunlu değildir:

- AI/OCR
- SMS
- online ödeme / escrow
- kargo API'leri
- ileri müzayede
- VR/360
- doğal dil / sesli talep
- WEONDU Connect

Bu özellikler ayrı provider, güvenlik ve veri akışı tasarımıyla sonraki fazlarda açılmalıdır.
