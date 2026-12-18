# WEONDU Core ve Modül Sözleşmesi

## Marka ve hesap sınırı

Tek ana marka **WEONDU**dur. Faz 1'de **WEONDU Servis, WEONDU Kirala ve WEONDU Devir aktiftir**. WEONDU Görev, WEONDU Numune ve benzeri sonraki modüller aynı kullanıcı, şirket, güvenlik ve işlem çekirdeğine bağlanır.

## Çekirdek tablolar

- `profiles`, `companies`, `company_members`: ortak hesap ve şirket kimliği
- `weondu_modules`: modül kataloğu ve durumları
- `core_operations`: modüller arası ortak işlem kimliği, sahibi ve durumu
- `provider_module_capabilities`: sağlayıcının modül bazlı, admin doğrulamalı yetkinliği
- `transaction_rooms` ve bağlı tablolar: kabul sonrası ortak İşlem Odası Lite
- `transactions.operation_id`: ortak finans bağlantısı

## Aktif domainler

### Servis

Cihaz, servis talebi, eşleşme, teklif, tamir işi, test, garanti ve servis uyuşmazlığı tabloları Servis domaininde kalır. Her `repair_request` aynı UUID ile bir `core_operation` üretir.

### Kirala

Kiralama talepleri `rental_requests`, eşleşme ve teklif tablolarında ayrı tutulur. Teklif kabulünden sonra ortak İşlem Odası açılır. `returned` yalnız fiziksel iadenin tamamlandığını gösterir; WEONDU işlemi ancak zorunlu İşlem Odası adımları iki tarafça onaylandıktan sonra `completed` olur.

### Devir

Makine, ekipman ve fazla stok kayıtları `transfer_listings`, medya ve teklif tablolarında ayrı tutulur. Teklif kabulünden sonra İşlem Odası açılır; devir kaydı karşılıklı kapanış tamamlanmadan `completed` olamaz.

## Yeni modül ekleme kuralı

Yeni modül kendi domain tablolarını ve durum makinesini tanımlar; ortak hesap veya başka bir modülün tablolarını kopyalamaz. Her domain işlemi `core_operations` kaydına bağlanır. Yetkilendirme hem ortak şirket sahipliğini hem modülün kendi taraf ilişkilerini denetler. Kabul sonrası işlem gerektiren modüller mümkün olduğunda ortak İşlem Odası çekirdeğini kullanır.

## Kullanıcı yüzeyi

- `/kirala`: aktif Kirala giriş ve keşif alanı
- `/devir`: aktif Devir giriş ve keşif alanı
- `/islemler`: modüller arası ortak işlem merkezi
- `/islemler/[id]`: İşlem Odası ve karşılıklı kapanış ekranı

Business ve Work ayrı kokpitlerdir; modüller WEONDU Business altında ortak hesap ve navigasyon düzenini kullanır.

## Logo

Yalnız kullanıcı tarafından onaylanmış gerçek WEONDU logo dosyası kullanılmalıdır. Logo yeniden çizilmez, stilize edilmez; oranı, renkleri ve slogan yerleşimi değiştirilmez.
