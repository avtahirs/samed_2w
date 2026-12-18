# WEONDU Core — Developer Handoff

## 1. Kurulum

1. Node.js 22.18+ kullanın.
2. `npm ci` çalıştırın.
3. `.env.example` değerlerini hosting secret store üzerinden doldurun; service-role veya başka secret anahtarı browser'a koymayın.
4. Yeni staging Supabase projesinde `supabase/migrations` altındaki tüm SQL dosyalarını dosya adına göre sırayla uygulayın.
5. Güncel son migration: **`045_foreign_key_covering_indexes.sql`**.
6. Historical migration dosyalarını değiştirmeyin; her yeni schema değişikliğini yeni migration ile yapın.

## 2. Zorunlu kalite kapısı

Deploy öncesi:

```bash
npm run check:env
npm run typecheck
npm run check:syntax
npm test
npm run build
npm run test:http
npm audit --audit-level=high
```

GitHub Actions aynı zinciri otomatik çalıştırır. Kırmızı CI ile deploy yapılmamalıdır.

## 3. Aktif uygulama alanları

### WEONDU Business

- Talep Merkezi ve yapılandırılmış ticari sunumlar
- 8 dosyaya kadar görsel/video/PDF medya galerisi
- Keşfet
- sourcing / kayıtlı arama / kısa liste
- teklif karşılaştırma ve BAFO
- kabul edilen ticari koşullar snapshot'ı
- İşlem Odası Lite
- karşılıklı işlem checklist'i ve kontrollü kapanış
- Kabiliyet Pasaportu Lite
- Performans Kartı Lite
- sektör/kategori/ürün dizini
- doğrulama katmanı
- Servis
- Kirala — aktif; kabul sonrası İşlem Odası ve karşılıklı kontrollü kapanış
- Devir — aktif; kabul sonrası İşlem Odası ve karşılıklı kontrollü kapanış

Fırsat/sunum medyaları `opportunity-media` bucket'ına tarayıcıdan doğrudan yüklenir; Server Action yalnız Storage referansı alır. Kullanıcı kökü/sahiplik, MIME, gerçek dosya imzası, dosya boyutu ve toplam medya sınırı sunucuda yeniden doğrulanır.

### WEONDU Akış

- public değer odaklı içerik akışı
- şirket/profesyonel gönderileri
- 8 dosyaya kadar görsel/video/PDF medya galerisi
- kullanıcıya özel Kaydet / Kaydedilenler
- şirket içeriğinden kendi Business fırsatına veya Work ilanına geçiş
- çift yönlü `Content Into Opportunity` bağlantısı
- bağlı fırsat/ilan metadata'sı ve ilgili içerik sorgusu

Medya `content-media` bucket'ında kullanıcı kök klasörü ve sahiplik kontrolüyle yüklenir.

### WEONDU Work

- `professional` rolü
- profesyonel profil
- yapılandırılmış iş ilanı
- public ilan keşfi
- açıklanabilir profil–ilan uyum sinyali
- başvuru / geri çekme
- başvuru durum geçmişi
- şirket “İlanlarım”
- profesyonel “Başvurularım”
- işveren aday inceleme ekranı
- yetkinlik/deneyim/konum sinyalleri

Kritik kural: Work uyum sinyalleri karar mekanizması değildir; aday sıralaması veya otomatik eleme yapılmaz.

## 4. Kimlik, rol ve yönlendirme

- `customer`: Business
- `provider`: Business + Servis/Sağlayıcı
- `professional`: Work
- `admin`: Yönetim

Giriş sonrası rol bazlı yönlendirme uygulanır. `professional` kullanıcı hiçbir şirket onboarding RPC'si üzerinden firma üyeliği oluşturmamalıdır. Hem yeni profil RPC'si hem legacy `create_company_for_current_user` bu rolü reddeder.

## 5. Navigasyon / UI standardı

- global kokpit: BUSINESS / WORK
- Business nav: Merkez / Ticaret / Modüller / Hesap
- Work nav: İş İlanları / Profesyonel / İşveren
- ortak durum gösterimi: `StatusBadge`
- altın CTA: ana/yayın/kabul
- lacivert CTA: ilerletme
- secondary: yardımcı işlem
- danger: iptal/geri çek/reddet
- legacy KÖPRÜ ve kitap UI katmanları kaldırılmıştır

## 6. Güvenlik / operasyon

- Admin: canlı profil + TOTP `aal2`.
- RLS bütün public tablolar için zorunludur.
- Private Storage ve imzalı URL akışları kullanıcı/işlem kapsamıyla sınırlandırılır.
- Public SECURITY DEFINER RPC'ler yalnız kasıtlı feed/detail/dizin uçları için anonim çalışmalıdır.
- İç helper RPC'lerde `PUBLIC/anon EXECUTE` kapalı tutulmalıdır.
- Supabase Auth leaked-password protection production öncesi etkinleştirilmelidir.
- Auth redirect allowlist, SMTP, domain/HTTPS, WAF/rate limit, monitoring, loglama ve backup/PITR production checklist'ine dahildir.
- `.env.e2e.example` ile gerçek Supabase canlı testleri yalnız disposable staging üzerinde ve `E2E_ALLOW_WRITE=true` ile çalıştırılmalıdır.

## 7. Marka

Kullanıcı tarafından onaylanmış gerçek WEONDU logo dosyasını aynen kullanın. Logo yeniden çizilmez, stilize edilmez, oran/renk değiştirilmez.

AI/OCR, SMS, online ödeme/escrow ve kargo gibi dış sağlayıcı özellikleri gerçek sağlayıcı implementasyonu ve ayrı güvenlik testi olmadan açılmamalıdır.
