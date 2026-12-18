# WEONDU Servis — 46 Senaryolu Pilot Kabul Testi

Her senaryo için Beklenen Sonuç / Gerçek Sonuç / PASS-FAIL / Ekran görüntüsü-ID tutulur.

1. Müşteri e-posta doğrulamasıyla kayıt olur.
2. Yanlış şifre ile giriş reddedilir.
3. Şifre sıfırlama bağlantısı çalışır.
4. Müşteri onboarding ile şirket oluşturur.
5. Servis onboarding oluşturur; pending kalır.
6. Pending servis müşteri işi göremez/teklif veremez.
7. Admin servisi verified yapar.
8. Müşteri cihaz + normal arıza oluşturur.
9. Müşteri production_stopped arıza oluşturur.
10. Talep yalnız uygun doğrulanmış servislere eşleşir.
11. Eşleşmemiş servis talebi doğrudan URL ile göremez.
12. Eşleşmiş servis teklif verir.
13. Estimate max < min reddedilir.
14. Müşteri birden çok teklifi görür.
15. Üretim kaybı olan işte ekonomik maliyet hesabı tutarlı görünür.
16. Müşteri teklif kabul eder.
17. Başka servis aynı işi kabul edilmiş servis gibi yönetemez.
18. Mesaj müşteri→servis gider ve bildirim oluşur.
19. Mesaj servis→müşteri gider ve bildirim oluşur.
20. Müşteri başka müşterinin mesaj/talebini göremez.
21. Servis izinli status geçişi yapar.
22. İzin dışı status/değer manipülasyonu reddedilir.
23. Fotoğraf yükleme boyut/tür sınırı çalışır.
24. Private dosya yetkisiz URL erişimi engellenir.
25. Test raporu/iş tamamlanma akışı işlenir.
26. Garanti kaydı doğru tarih aralığı ile görünür.
27. Müşteri support/uyuşmazlık açar.
28. Admin vakayı çözer; audit kaydı kalır.
29. Admin olmayan kullanıcı admin URL'sine giremez.
30. Hesap devre dışı bırakıldığında yeni oturum/işlem engellenir.

Kabul kapısı: Kritik güvenlik senaryolarında FAIL=0; diğerlerinde sev-1=0, sev-2 için yazılı düzeltme planı.

## Güvenlik ve kapanış senaryoları
31. Customer rolünü doğrudan API ile admin yapmayı dene → reddedilmeli.
32. Provider kendi verification_status alanını verified yapmayı dene → reddedilmeli.
33. Kullanıcı başka company_id ile company_members insert denesin → reddedilmeli.
34. Eşleşmiş servis başka servisin teklifini SELECT etmeyi denesin → görememeli.
35. Eşleşmiş ama seçilmemiş servis mesajları okumayı denesin → görememeli.
36. Seçilen servis teşhis ve kesin fiyat göndersin → customer awaiting_approval görmeli.
37. Provider müşteri onayı olmadan repairing'e geçmeyi denesin → reddedilmeli.
38. Customer kesin fiyatı onaylasın → status repairing olmalı.
39. Provider work_performed olmadan completed denesin → reddedilmeli.
40. Provider PASS/conditional test raporu olmadan completed denesin → reddedilmeli.
41. Completed işte warranty otomatik oluşmalı.
42. Customer aktif warranty üzerinden claim açmalı → request warranty_case olmalı.
43. Customer completed işte 1–5 puan vermeli → provider platform_score güncellenmeli.
44. Admin provider private belgesini açmalı ve approved/rejected yapabilmeli.
45. Admin kullanıcıyı askıya alsın → sonraki authenticated request'te kullanıcı çıkışa yönlenmeli.
46. Admin manuel finans kaydı girsin → GMV/fee dashboard'a yansımalı.
