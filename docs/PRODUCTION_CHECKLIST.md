# Production Kabul Listesi

## Altyapı ve kimlik

- [ ] Gerçek Supabase projesinde `001`–`007` migration'ları sırayla uygulanmış ve yedek/PITR doğrulanmış.
- [ ] `.env.local` yalnız hosting secret store içinde; client bundle'da secret/service-role key yok.
- [ ] Auth redirect allowlist, domain, HTTPS, SMTP ve parola politikası doğrulanmış.
- [ ] Admin TOTP MFA zorunlu; en az iki denetlenen admin hesabı var.
- [ ] Hosting WAF/rate limit, log, alarm ve hata izleme bağlı.

## Güvenlik ve kabul

- [ ] `npm ci`, typecheck, test, build, HTTP ve dependency audit temiz.
- [ ] Disposable gerçek Supabase projesinde `npm run test:live` geçti.
- [ ] Başka müşteri/şirket, rakip servis, kaybeden servis ve private dosya negatif testleri geçti.
- [ ] Servis belgesi, doğrulama, teklif yarışı, kesin fiyat revizyonu ve test sonrası yeniden tamir doğrulandı.
- [ ] Audit ve ticari kanıt kayıtlarının saklama/silme prosedürü onaylandı.

## Hukuk ve marka

- [ ] İşletmeci unvanı, adresi, MERSİS/VKN ve KVKK başvuru kanalı ortam değişkenlerinde girildi.
- [ ] KVKK, B2B şartları, servis esasları ve garanti politikası son hukuk kontrolünden geçti.
- [ ] Ticari ileti izni hizmet şartından ayrı tutuldu; gerekiyorsa ayrıca kaydediliyor.
- [ ] Yalnız onaylı gerçek WEONDU logo dosyasından PWA ikonları üretildi.

## Cihaz ve tarayıcı

- [ ] Masaüstü Chrome/Edge, mobil Chrome ve Safari ile gerçek staging kabulü yapıldı.
- [ ] PWA kurulum, güncelleme ve çevrimdışı ekran gerçek cihazlarda geçti.
- [ ] Müşteri, servis ve admin için en az birer tam işlem staging'de kapatıldı.
