# WEONDU — Production Release Checklist

## Kod ve Veritabanı

- [x] main branch CI yeşil
- [x] typecheck başarılı
- [x] migration zinciri eksiksiz (`045_foreign_key_covering_indexes.sql` dahil; staging'e uygulandı)
- [x] RLS kapalı public tablo yok (staging: 62/62 public tablo RLS açık)
- [x] legacy RPC EXECUTE yüzeyi kontrol edildi
- [x] Security Advisor incelendi
- [x] npm audit high/critical temiz
- [x] health endpoint HTTP smoke içinde doğrulandı

## Auth

- [ ] production Site URL doğru
- [ ] redirect allowlist yalnız gerekli domainleri içeriyor
- [ ] leaked password protection açık
- [ ] signup confirmation çalışıyor
- [ ] password reset çalışıyor
- [ ] admin TOTP/AAL2 çalışıyor
- [ ] pasif hesap giriş yapamıyor

## E-posta

- [ ] gerçek SMTP bağlı
- [ ] SPF/DKIM/DMARC doğrulandı
- [ ] signup mail teslim edildi
- [ ] reset mail teslim edildi
- [ ] bounce/reputation izlemesi mevcut
- [ ] gönderen adı WEONDU

## Storage

- [x] content-media 25 MB / MIME allowlist
- [x] opportunity-media 25 MB / MIME allowlist
- [x] transaction-room-docs private / 20 MB
- [x] provider-docs private
- [x] request-media private
- [x] transfer-media private
- [x] yetkisiz signed URL testi başarısız oluyor (DB/RLS regresyon testi)

## Operasyon

- [ ] GitHub main branch protection / required CI checks
- [ ] WAF / edge rate limit
- [ ] auth brute-force rate limit
- [ ] monitoring
- [ ] error alerting
- [ ] backup
- [ ] PITR
- [ ] secret rotation prosedürü
- [ ] incident response sahibi
- [ ] restore tatbikatı

## UX / Pilot

- [x] binary dosyalar Server Action üzerinden taşınmıyor; doğrudan Storage yükleme kullanılıyor
- [x] desktop (Playwright public smoke)
- [x] tablet (820 px horizontal-overflow smoke)
- [x] mobile (390 px horizontal-overflow smoke)
- [x] uzun arama/metin yatay taşma smoke
- [x] uzun içerik başlığı/kart metni yatay taşma browser smoke
- [x] boş durum
- [x] hata/validation durumu
- [ ] loading durumu
- [x] double submit koruması (`ActionForm` submit lock)
- [x] media 1–8 (adet/toplam boyut sınırı otomatik test)
- [x] JPG / PNG / WEBP / MP4 / PDF (imza/MIME otomatik test)
- [x] destructive action teyidi
- [x] Business / Work navigasyon tutarlılığı
- [x] browser geri/ileri navigasyon tutarlılığı

## Kritik İş Akışları

- [ ] Business: Talep → Teklif → BAFO → Kabul → İşlem Odası → Kapanış
- [ ] Akış → Business fırsatı
- [ ] Work: İlan → Başvuru → İnceleme → Kısa Liste → Sonuç
- [ ] Akış → Work ilanı
- [ ] Servis uçtan uca
- [ ] Kirala: teklif → İşlem Odası → teslim → iade → karşılıklı kapanış
- [ ] Devir: teklif → İşlem Odası → karşılıklı kapanış

## Release Kararı

Production açılışı için:

- P0 = 0
- P1 = 0
- açık güvenlik uyarıları açıklanmış ve kabul edilmiş
- external production ayarları tamamlanmış
- staging E2E turu tamamlanmış

