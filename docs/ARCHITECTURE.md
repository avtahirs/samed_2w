# Teknik Mimari

- Next.js App Router, TypeScript, cookie tabanlı Supabase SSR
- Supabase Auth, PostgreSQL RLS ve private Storage bucket'ları
- `customer`, `provider`, `admin` rolleri; admin işlemlerinde AAL2/TOTP
- Uygulama rol kontrolleri kullanıcı deneyimi içindir; asıl yetki sınırı RLS, kolon ACL'leri ve güvenli RPC'lerdir.
- Kritik durum değişiklikleri doğrudan tablo update'iyle yapılamaz.
- WEONDU Core ortak işlem katmanı, domain tablolarını silmeden modül genişlemesi sağlar.
- Public PWA kabuğu yalnız ana sayfayı önbelleğe alır; oturumlu ekranlar, RSC/API yanıtları ve imzalı dosyalar cache'e girmez.
