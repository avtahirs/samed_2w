# WEONDU — Operations Runbook

## Amaç

Bu belge production ortamında WEONDU'nun günlük işletimi, olay tespiti, geri alma ve temel bakım adımlarını standartlaştırır.

## 1. Sağlık Kontrolü

Uygulama sağlık endpoint'i:

- `GET /api/health`
- başarı ölçütü: HTTP 200 ve `{"ok":true,"service":"weondu-core"}`
- response cache edilmez.

Kontrol sırası:

1. uygulama health endpoint
2. Supabase Auth giriş testi
3. public Keşfet feed
4. public Work feed
5. Storage upload/download
6. Business authenticated RPC
7. admin AAL2 işlemi

## 2. Deploy Öncesi

Zorunlu kalite kapısı:

```bash
npm ci
npm run check:env
npm run typecheck
npm run check:syntax
npm test
npm run build
npm run test:http
npm audit --audit-level=high
```

Kırmızı CI ile deploy yapılmaz.

Migration kuralı:

- eski migration değiştirilmez
- her schema değişikliği yeni migration ile yapılır
- production migration öncesi staging doğrulaması tercih edilir
- geri dönüş gerektiren migration'larda ayrıca rollback SQL'i hazırlanır

## 3. Production Environment

Zorunlu:

- `NEXT_PUBLIC_APP_URL`
- `NEXT_PUBLIC_SUPABASE_URL`
- `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`
- hukuki kimlik değişkenleri
- `PAYMENTS_MODE=manual`
- uygulanmamış feature flag'leri `false`

Browser ortamına service-role veya secret key konmaz.

## 4. Supabase Kontrolleri

Production öncesi ve her güvenlik değişikliği sonrası:

- Security Advisor
- RLS açık tablo kontrolü
- anon SECURITY DEFINER allowlist
- authenticated legacy RPC kontrolü
- Storage bucket public/private ve MIME/size kontrolü
- admin AAL2 sınırı
- leaked password protection

## 5. Log ve Alarm Sınıfları

### P0
- kullanıcılar giriş yapamıyor
- veri kaybı / veri sızıntısı
- yanlış tenant erişimi
- ödeme/finans kaydı bütünlük problemi
- kritik privilege escalation

### P1
- Business ana işlem zinciri çalışmıyor
- Work ilan/başvuru zinciri çalışmıyor
- Storage upload/download genel olarak bozuk
- admin işlemleri çalışmıyor

### P2
- tek modül veya ikincil akış arızası
- belirli dosya türünde sorun
- UI fonksiyon kaybı fakat veri bütünlüğü etkilenmiyor

### P3
- görsel/yerleşim/metin problemi

## 6. Rollback İlkesi

- uygulama kodu: son yeşil commit'e dön
- migration: destructive rollback yalnız veri kaybı riski değerlendirilerek
- yanlış yetki değişikliği: yeni migration ile düzelt
- Storage policy: eski policy'yi geri açmadan önce veri erişim etkisini kontrol et
- incident sırasında audit kayıtları silinmez

## 7. Backup / PITR

Production açılışından önce:

- otomatik backup etkinliği doğrulanır
- PITR plan kapsamındaysa etkinleştirilir
- en az bir restore tatbikatı yapılır
- restore sonrası Auth / RLS / Storage / İşlem Odası smoke turu çalıştırılır

## 8. Secret Rotation

- service-role, SMTP, harici provider ve deployment secret'ları secret store'da tutulur
- secret repo'ya yazılmaz
- şüpheli erişimde derhal rotate edilir
- rotate sonrası uygulama, background job ve webhook bağımlılıkları yeniden test edilir

## 9. Değişiklik Sonrası Kontrol

Her production deploy sonrası:

1. `/api/health`
2. public Keşfet
3. login
4. Business dashboard
5. Work public feed
6. bildirim ve mesaj görünürlüğü
7. hata/log paneli

