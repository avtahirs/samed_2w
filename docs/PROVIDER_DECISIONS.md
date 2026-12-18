# WEONDU Servis — Sabit Sağlayıcı ve Operasyon Kararları

## Pilot kararları
- Pazar: B2B-only. Pilot süresince tüketici hesabı kabul edilmez.
- Veritabanı/Auth/Storage: Supabase.
- Web/PWA: Next.js + TypeScript.
- Bildirim: Uygulama içi bildirim zorunlu; e-posta Supabase Auth SMTP ile. SMS pilotta kapalı, gerektiğinde Netgsm.
- AI/OCR: OpenAI görüntü girdisi; özellik bayrağı ile açılır. AI kesin teşhis vermez.
- Monitoring: Sentry; DSN oluşturulana kadar uygulama çalışır.
- Ödeme: Pilot `manual`. Marketplace tahsilatı aktive edilince iyzico Pazaryeri adaptörü.
- Kargo: Pilot manuel anlaşmalı kargo/kurye. API entegrasyonu işlem hacmi kanıtlandıktan sonra.
- Harita: MVP çekirdeğinde zorunlu değil.

## Neden bu seçimler?
1. B2B-only, ilk ürünün tüketici hukukuna ilişkin gereksiz karmaşıklığını azaltır.
2. Manuel ödeme/kargo, gerçek servis ağı ve işlem ekonomisi doğrulanmadan pahalı entegrasyon yapılmasını önler.
3. In-app bildirim ürünün çekirdeğidir; SMS yalnız kritik üretim-duruşu gibi olaylarda sonradan açılır.
4. AI yardımcı katmandır; marka/model/hata kodu okuma ve sınıflandırma yapar, teknik servis sorumluluğunu devralmaz.

## Canlıya geçişte hesap sahibi tarafından yapılacak dış işlemler
- Supabase production projesi açılması ve env anahtarlarının girilmesi.
- Domain/DNS tanımlanması.
- Transactional e-posta SMTP doğrulaması.
- Sentry projesi/DSN.
- AI açılacaksa OpenAI API anahtarı.
- Online ödeme açılacaksa iyzico işyeri/pazaryeri onboarding ve anahtarları.
- SMS açılacaksa Netgsm hesap/başlık/API bilgileri.

Bunlar kod eksikliği değil; üçüncü taraf hesap sahipliği ve gerçek kimlik doğrulaması gerektiren production işlemleridir.
