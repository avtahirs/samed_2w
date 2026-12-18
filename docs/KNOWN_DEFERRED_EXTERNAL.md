# Production ortamı veya işletmeci girdisi gerektirenler

- Gerçek Supabase URL/publishable key ve boş, izole staging projesi
- Auth redirect allowlist, transactional SMTP ve gerçek e-posta teslimi
- Hosting, domain, HTTPS, WAF/rate limit, monitoring ve yedek/PITR hesabı
- AI açılacaksa API anahtarı ve seçilmiş vision model; SMS/ödeme/kargo açılacaksa ilgili ticari hesaplar
- KVKK sayfası için kesin işletmeci unvanı, adresi, MERSİS/VKN ve başvuru kanalı
- Onaylı gerçek WEONDU logo/PWA ikon kaynağı
- Gerçek mobil cihazlarda PWA kurulum kabulü ve farklı tarayıcı matrisi

Kod, bu değerleri kaynak dosyaya gömmez. `.env.example` sözleşmesi kullanılır. Canlı Supabase testi bilerek `E2E_ALLOW_WRITE=true` ve disposable proje anahtarları olmadan çalışmaz.
