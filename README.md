# WEONDU Core — Faz 1 Uygulama Paketi

WEONDU; tek marka, tek hesap, iki kokpit ve ortak işlem çekirdeği üzerinde çalışan modüler küresel iş ağıdır.

- **WEONDU Business:** şirketler, sağlayıcılar, ticari talepler, sunumlar, teklifler ve işlemler.
- **WEONDU Work:** profesyonel profiller, iş ilanları ve başvurular.
- **WEONDU Akış:** içeriği doğrudan ticari fırsata veya iş ilanına bağlayan içerik katmanı.
- **Ortak çekirdek:** kimlik, rol, güven, doğrulama, bildirim, audit ve işlem kayıtları.

## Aktif Faz 1 kapsamı

### WEONDU Business

- açık kayıt, giriş, şifre sıfırlama, işletme onboarding ve rol bazlı erişim
- Talep Merkezi: ürün/hizmet talebi ve yapılandırılmış ticari sunum
- SmartTag Lite: form verilerinden açıklanabilir etiket üretimi, kullanıcı ek etiketleri, Keşfet araması ve iç havuz eşleşmesi
- sunum türleri: ürün, hizmet, bayilik/distribütörlük, yatırım, teknoloji/patent, gayrimenkul, lojistik ve satın alma
- ticari model, fiyat, para birimi, minimum sipariş, termin, hedef pazar ve doğrulama notu
- kayıt başına en fazla 8 görsel/video/PDF içeren medya galerisi
- Keşfet: kompakt, gizlilik korumalı public fırsat akışı
- Sourcing Project, kayıtlı arama ve kısa liste
- yapılandırılmış teklif karşılaştırma ve BAFO
- kabul edilen teklif/BAFO koşullarının kilitli ticari kayıt olarak saklanması
- İşlem Odası Lite
- karşılıklı işlem checklist'i ve kontrollü işlem kapanışı
- Kabiliyet Pasaportu Lite
- İşlem Sonrası Performans Kartı Lite
- seçilmiş sektör / kategori / ürün sayfaları
- şirket doğrulama kayıt katmanı
- WEONDU Servis uçtan uca iş akışı
- WEONDU Kirala
- WEONDU Devir
- ortak `core_operations` işlem kimliği ve modül kataloğu

### WEONDU Akış

- şirket ve profesyonel kaynaklı değer odaklı gönderiler
- gönderi başına en fazla 8 görsel/video/PDF içeren sıralı medya galerisi
- içerik türleri: iş içgörüsü, nasıl yapılır, teknoloji, kariyer, fırsat, vaka/deneyim
- şirket içeriğini kendi Business fırsatına veya Work iş ilanına bağlama
- **Content Into Opportunity:** Akış → fırsat/ilan ve fırsat/ilan → ilgili Akış içeriği çift yönlü bağlantısı
- anonim okunabilir public akış
- kullanıcıya özel Kaydet / Kaydedilenler
- bağlı fırsat/ilan metadatasının Akış kartında gösterilmesi
- beğeni yarışı veya algoritmik dikkat optimizasyonu yok; amaç içeriği işe/fırsata dönüştürmektir

### WEONDU Work

- ayrı `professional` kullanıcı rolü
- profesyonel profil
- şirket tarafından yapılandırılmış iş ilanı yayınlama
- public iş ilanı keşfi ve ilan detayı
- profesyonelin kendi profilinde gördüğü açıklanabilir ilan uyum sinyali
- profesyonel başvuru / geri çekme
- işverenin adayları görmesi, inceleme, kısa liste, kabul ve sonuçlandırma
- işveren tarafında yetkinlik örtüşmesi, deneyim ve konum sinyalleri
- başvuru durum geçmişi
- profesyonel için “Başvurularım”
- şirket için “İlanlarım”
- kapatılmış ilana başvuru sahibinin kontrollü erişimi
- Work ve Business arasında üst kokpit geçişi

WEONDU Work Faz 1'de sistem aday adına karar vermez, aday sıralamaz ve otomatik işe alım/eleme yapmaz. Karar taraflara aittir.

## Arayüz ve navigasyon standardı

- üst seviye çalışma alanları: **BUSINESS / WORK**
- BUSINESS: Merkez / Ticaret / Modüller / Hesap
- WORK: İş İlanları / Profesyonel / İşveren
- altın buton: ana işlem başlatma / yayınlama / kabul
- lacivert buton: süreci ilerletme / çalışma ekranına geçiş
- beyaz ikincil buton: yardımcı işlem
- kırmızı buton: iptal / geri çekme / reddetme
- durum etiketleri ortak `StatusBadge` sistemi üzerinden Türkçe ve semantik gösterilir
- legacy KÖPRÜ/kitap arayüz bileşenleri uygulamadan kaldırılmıştır

## Kimlik ve yönlendirme

Giriş sonrası rol bazlı yönlendirme:

- `professional` → WEONDU Work
- `admin` → Yönetim / Çekiş
- `customer` ve `provider` → WEONDU Business

Profesyonel hesap şirket onboarding RPC'lerini kullanamaz. Admin ve profesyonel roller işletme onboarding akışına düşmez.

## Teknik temel

- Next.js 16.3.8
- React 19.3
- TypeScript 6
- Supabase / PostgreSQL
- RLS + güvenlik tanımlı RPC katmanı
- GitHub Actions kalite kapısı
- responsive PWA kabuğu

## Kurulum ve doğrulama

Node.js 22.18 veya üstü gerekir.

```bash
npm ci
cp .env.example .env.local
npm run check:env
npm run typecheck
npm run check:syntax
npm test
npm run build
npm run test:http
npm audit --audit-level=high
```

Projede ayrı lint scripti yoktur. TypeScript strict kontrolü, production build, PostgreSQL/RLS testleri, HTTP smoke ve dependency audit kalite kapısıdır.

## Veritabanı

Yeni bir Supabase ortamında `supabase/migrations` klasöründeki migration dosyalarını **dosya adına göre eksiksiz ve sıralı** uygulayın. Güncel zincir `001_weondu_servis.sql` ile başlayıp **`045_foreign_key_covering_indexes.sql`** dosyasına kadar devam eder.

Historical migration dosyalarını değiştirmeyin. Yeni schema değişikliklerini yeni migration ile ekleyin.

Önemli güvenlik sınırları:

- `professional` kullanıcı şirket onboarding RPC'lerini kullanamaz.
- Profesyonel profil yalnız sahibine doğrudan görünür; işveren aday verisini yalnız kendi ilanına yapılan başvuru üzerinden görür.
- Public feed/detail RPC'leri yalnız kasıtlı public yüzeyler için anonim çalışır.
- İç helper SECURITY DEFINER RPC'lerde `PUBLIC/anon EXECUTE` kapalı tutulur.
- Fırsat ve Akış medyası ile Servis/Devir/İşlem Odası dosyaları binary payload olarak Server Action'a taşınmaz; tarayıcıdan doğrudan Storage'a yüklenir. Yol/sahiplik, MIME, gerçek dosya imzası ve boyut sunucuda yeniden doğrulanır.
- kabul edilen Business teklif koşulları ayrı kilitli kayda yazılır; İşlem Odası kapanışı karşılıklı adım onaylarına bağlıdır.

`supabase/seed.sql` yalnız staging içindir. Normal kayıt admin rolü üretemez. Admin işlemleri TOTP MFA / `aal2` gerektirir.

## Test ve teslim

GitHub Actions her push/PR'da dependency kurulumu, typecheck, service-worker syntax, PostgreSQL/RLS iş akışı testleri, production build, HTTP smoke ve `npm audit --audit-level=high` çalıştırır.

- Teknik teslim: `DEVELOPER_HANDOFF.md`
- Güncel kalite durumu: `FINAL_QA_REPORT.md`
- Production'a çıkış sırası: `PRODUCTION_READINESS.md`
- Güvenlik incelemesi: `SECURITY_REVIEW.md`
