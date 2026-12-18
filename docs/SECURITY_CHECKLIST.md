# Security / production checklist

Before public launch:
- Run migration on a fresh Supabase project and review every RLS policy.
- Use publishable key in browser; never expose secret/service-role key.
- Turn on MFA for admin accounts.
- Set email confirmation and password policy.
- Add rate limiting/WAF at hosting layer.
- Restrict uploads by MIME, extension and size; scan documents if possible.
- Keep storage buckets private and serve time-limited signed URLs.
- Add CSP, secure headers and Sentry/monitoring.
- Configure backups/PITR and restore test.
- Audit dependency vulnerabilities.
- Pen-test IDOR: request IDs, files, messages, quotes, invoices.
- Audit logs must not store passwords, tokens or full sensitive payloads.
- Payment is not considered complete until provider webhook is verified server-side.

## Zorunlu negatif yetki testleri
- Customer kendi `profiles.role` alanını `admin`/`provider` yapamamalı.
- Provider kendi `verification_status`, `platform_score`, `success_rate` alanlarını değiştirememeli.
- Customer veya provider başka bir şirketin `company_members` kaydına kendini ekleyememeli.
- Customer doğrudan `service_providers` kaydı açamamalı; servis profili yalnız provider onboarding RPC ile oluşmalı.
- Eşleşmiş ama seçilmemiş servis rakip servislerin tekliflerini görememeli.
- Eşleşmiş ama seçilmemiş servis müşteri-servis mesajlarını, support case veya transaction verisini görememeli.
- Eşleşmiş servis müşteri yüklemelerini silememeli.
- Provider kendi doğrulama belgesinin `status` alanını onaylayamamalı.
- Provider kabul edilmiş teklifin fiyatını sonradan değiştirememeli.
- Provider müşteri onayı olmadan `repairing` durumuna geçememeli.
- İş `completed` olmadan önce yapılan işlem kaydı ve PASS/conditional test raporu zorunlu olmalı.
- Askıya alınmış kullanıcı giriş yapsa bile uygulama oturumunu kapatmalı.
