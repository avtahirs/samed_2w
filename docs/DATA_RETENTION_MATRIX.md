# Veri Saklama Matrisi — İşletmeci Tarafından Son Hukuki Kontrol Gerektirir

| Veri | İş amacı | MVP varsayılanı | Silme/anonimleştirme tetikleyicisi |
|---|---|---|---|
| Hesap/profil | Hesap ve yetkilendirme | Hesap aktif olduğu sürece | Hesap kapanış + hukuki saklama gereği sonrası |
| Şirket/servis doğrulama belgesi | Doğrulama/uyum | Doğrulama süresi + uyuşmazlık süresi | Süre dolumu/hukuki yükümlülük sonrası |
| Tamir talebi/teklif/iş kaydı | Sözleşme/işlem ispatı | Ticari/hukuki saklama gereğine göre | Süre sonunda anonimleştirme/silme |
| Mesajlar | İşlem ispatı/destek | İlgili işlem saklama süresiyle uyumlu | Süre sonunda |
| Foto/video/test raporu | Teşhis/işlem/garanti | İşlem + garanti + uyuşmazlık dönemi | Süre sonunda |
| Audit log | Güvenlik/ispat | En az güvenlik inceleme dönemi | Politika/hukuki süre sonunda |
| Pazarlama izni | İzin ispatı | Geri çekilene kadar + ispat süresi | İzin geri çekimi sonrası yasal ispat gereğine göre |

Not: Kesin yıl değerleri işletmecinin vergi/ticaret/sözleşme/KVKK envanteri ve somut belge türüne göre hukukçu tarafından sonlandırılmalıdır. Sistem süre bazlı silmeye uygun veri alanlarıyla tasarlanmıştır.
