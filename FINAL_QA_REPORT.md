# WEONDU Core — Güncel QA Raporu

**Denetim tarihi:** 2 Ekim 2026  
**Kapsam:** WEONDU Business + WEONDU Work + WEONDU Akış + Servis/Kirala/Devir  
**Migration zinciri:** 001 → **045_foreign_key_covering_indexes.sql**  
**Durum:** Repository ve `weondu-staging` veritabanı migration 045'e kadar güncel. Kirala/Devir kapanış zinciri staging şemasına uygulanmıştır. Ana dal kalite kapısının güncel çalışması tamamlanana kadar release kararı beklemededir.

## Doğrulanan kalite kapısı

Her ana değişiklik sonrası GitHub Actions zinciri:

- `npm ci`
- `next typegen && tsc --noEmit`
- service-worker JavaScript syntax kontrolü
- PostgreSQL/PGlite migration + RLS/iş akışı testleri
- Next.js production build
- production HTTP smoke
- `npm audit --audit-level=high`

Son doğrulanan ana dal çalışması başarıyla tamamlandı.

## WEONDU Business doğrulaması

Doğrulanan ana zincir:

1. Business hesabı işletme onboarding tamamlar.
2. ürün/hizmet talebi veya yapılandırılmış sunum oluşturur.
3. sunuma en fazla 8 görsel/video/PDF bağlanabilir.
4. sunumda ticari model, fiyat, para birimi, minimum sipariş, termin, hedef pazar ve doğrulama notu saklanır.
5. kayıt public Keşfet feed'ine gizlilik korumalı biçimde çıkar.
6. karşı taraf teklif/ilgi yanıtı verebilir.
7. fırsat sahibi ilk teklifleri karşılaştırabilir.
8. BAFO talep edilebilir; BAFO açıkken teklif doğrudan kabul edilemez.
9. ilk teklif veya BAFO kabul edildiğinde kabul edilen koşullar `market_accepted_terms` içinde kilitlenir.
10. İşlem Odası Lite otomatik açılır.
11. belge / teslim-hizmet / kapanış adımları iki tarafça ayrı ayrı onaylanır.
12. tüm zorunlu adımlar karşılıklı tamamlanmadan Business işlemi kapanamaz.
13. kapanış sonrası Performans Kartı Lite kullanılabilir.

Ek bileşenler:

- sourcing project
- kayıtlı arama
- kısa liste
- Kabiliyet Pasaportu Lite
- doğrulama kayıt katmanı
- sektör/kategori/ürün dizini
- ortak `core_operations`
- audit kayıtları

## Kirala / Devir kapanış doğrulaması

Kod ve regresyon testi kapsamına eklenen zincir:

- Kirala ve Devir modülleri `active` durumundadır.
- Kirala teklif kabulünde İşlem Odası açılır.
- Kirala `returned` durumu İşlem Odasını kapatmaz; kapanış için ayrı `completed` adımı gerekir.
- Devir teklif kabulünde İşlem Odası açılır.
- Her iki modülde de `documents_ready`, `delivery_or_work` ve `completion_ready` adımları iki tarafça onaylanmadan kapanış reddedilir.
- Başarılı kapanışta ilgili modül kaydı, `core_operations` ve `transaction_rooms` birlikte `completed` durumuna taşınır.
- Kapanış sonrası Performans Kartı Lite akışı kullanılabilir.

## WEONDU Work doğrulaması

Otomatik test zinciri:

1. signup metadata'sından `professional` rolü oluşturulur.
2. profesyonel profil RPC'si ile profil kaydedilir.
3. profesyonelin şirket onboarding RPC'si kullanması reddedilir.
4. şirket hesabı yapılandırılmış iş ilanı oluşturur.
5. public ilan detayı anonim okunabilir.
6. profesyonel kendi açıklanabilir uyum sinyalini görebilir.
7. profesyonel ilana başvurur.
8. başka şirket başvuru verisini göremez.
9. ilan sahibi kendi ilanının aday karşılaştırma verisini görür.
10. yetkinlik örtüşmesi / eksik yetkinlik / deneyim / konum sinyalleri açıklanabilir olarak döner.
11. işveren başvuruyu inceleme / kısa liste / kabul / sonuç durumlarına taşıyabilir.
12. geçersiz durum geçişleri reddedilir.
13. başvuru olay geçmişi `job_application_events` içinde tutulur.
14. profesyonel aktif başvurusunu geri çekebilir.

Sistem aday sıralamaz ve otomatik işe alma/eleme kararı vermez.

## WEONDU Akış doğrulaması

- public içerik feed RPC'si anonim okunabilir.
- doğrudan tablo erişimi RLS ile sınırlandırılır.
- şirket hesabı kendi yayınlanmış fırsatına veya iş ilanına içerik bağlayabilir.
- profesyonel hesap şirket fırsatını sahiplenerek gönderiye bağlayamaz.
- aktif kullanıcı gönderiyi kaydedebilir ve Kaydedilenler akışında okuyabilir.
- gönderi sahibi içeriğini geri çekebilir; geri çekilen içerik public feed'den çıkar.
- admin kontrol rolünden içerik yayınlanmaz.
- gönderi başına en fazla 8 görsel/video/PDF desteklenir.
- Storage yükleme yolu kullanıcı kimliği ve nesne sahipliğiyle doğrulanır.
- Akış → Business fırsatı ve Akış → Work ilanı bağlantısı public metadata ile görünür.
- Business fırsatı / Work ilanı → ilgili Akış içerikleri ters yönde sorgulanabilir.
- Akış araması bağlı fırsat/ilan başlıklarını da kapsar.

## Medya yükleme mimarisi doğrulaması

- Business ve Akış medya yüklemeleri tarayıcıdan doğrudan public-read Storage bucket'larına gider; Server Action yalnız doğrulanmış Storage yolu ve medya tipini alır.
- Servis talep medyası, sağlayıcı doğrulama belgeleri, Devir medyası ve İşlem Odası belgeleri de doğrudan private Storage bucket'larına yüklenir.
- Private dosya referansları sunucuda yetkili signed URL üzerinden yeniden okunarak yol/prefix, MIME, gerçek dosya imzası ve boyut bakımından doğrulanır.
- Binary payload'ların Server Action'a geri dönmesini engelleyen regresyon testi vardır; `next.config.ts` Server Action sınırı 2 MB'dır.
- Business/Akış için 1–8 dosya, JPEG/PNG/WEBP/MP4/PDF, dosya başına 25 MB ve toplam 80 MB kuralları otomatik test kapsamındadır.
- Bu mimari, büyük video yüklemelerinin Vercel function request body sınırına takılmasını önler.

## UI / navigasyon doğrulaması

- BUSINESS / WORK üst kokpit ayrımı uygulanmıştır.
- Business navigasyonu Merkez / Ticaret / Modüller / Hesap olarak gruplanmıştır.
- Work navigasyonu İş İlanları / Profesyonel / İşveren olarak gruplanmıştır.
- ortak `StatusBadge` sistemiyle ham teknik durumların kullanıcıya sızması azaltılmıştır.
- ana / ikincil / ilerletici / destructive buton semantiği ayrıştırılmıştır.
- Keşfet kartları kompaktlaştırılmıştır.
- KÖPRÜ/kitap footer ve legacy UI bileşenleri kaldırılmıştır.
- giriş/kayıt/şifre ekranları ortak WEONDU auth kabuğuna alınmıştır.
- giriş sonrası yönlendirme role göre yapılmaktadır.

## Güvenlikte tamamlanan iyileştirmeler

- legacy Work şirket-onboarding yetki açığı kapatıldı.
- SECURITY DEFINER helper anonim EXECUTE yüzeyi daraltıldı.
- bazı RLS politikalarında per-row `auth.uid()` değerlendirmesi initplan biçimine alındı.
- pilot davet tablosuna deny-all direct access politikası eklendi.
- Work RLS çapraz özyinelemesi helper fonksiyonlarla ayrıştırıldı.
- medya Storage sahipliği RPC seviyesinde doğrulanıyor.
- kabul edilen Business teklif koşulları ayrı kilitli snapshot olarak saklanıyor.
- İşlem Odası kapanışı karşılıklı checklist'e bağlandı.

## Veritabanı performans doğrulaması

- Migration 045 ile Performance Advisor'daki 42 foreign key index eksiği kapatıldı.
- Yeniden kontrolde `unindexed_foreign_keys` bulgusu kalmadı.
- `unused_index` uyarıları taze staging kullanım geçmişi oluşmadığı için şu aşamada silme gerekçesi kabul edilmedi.

## Açık production bağımlılıkları

Bunlar kod hatası değildir; dış sistem/production konfigürasyonu gerektirir:

- production domain/HTTPS
- Supabase Auth redirect allowlist
- gerçek SMTP/e-posta teslimi
- Supabase Auth leaked-password protection
- WAF/rate limit
- monitoring / alerting
- backup / PITR
- production öncesi disposable staging üzerinde gerçek GoTrue/PostgREST/Storage canlı turu

AI/OCR, SMS, online ödeme/escrow ve kargo gibi dış sağlayıcı özellikleri Faz 1 çekirdeğinin çalışması için zorunlu değildir; açılacaksa ayrı provider implementasyonu ve güvenlik testi gerekir.

## Sonraki kontrol sırası

Production hazırlığı `PRODUCTION_READINESS.md` içindeki bölüm sırasıyla yürütülmelidir.
