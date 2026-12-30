# Aşama 5 — Entegrasyon planı ve denetim sonuçları (v1.0)

Bu belge **hiçbir PR'ı birleştirmez**; birleştirme kullanıcı onayıyla ve aşağıdaki sırayla yapılmalıdır.

## 1. PR zinciri (hepsi açık, hiçbiri birleştirilmedi)
| PR | Dal → hedef | İçerik |
|---|---|---|
| #96 | `work/vel-six-dev-and-fix` → `main` | Aşama 0: altı geliştirme + rubrik–mevki düzeltmesi, belgeler |
| #97 | `stage1/hardening` → #96 dalı | Aşama 1: yalnızca tamamlanmış oturum rapor üretir, supabase-js sabitleme, denetim |
| #98 | `stage2/football-data-infra` → #97 dalı | Aşama 2: futbol veri altyapısı (migration 8–9, `ingestion/`) |
| #99 | `stage3/scoring-reporting-engine` → #98 dalı | Aşama 3: puanlama/rapor bütünlüğü (migration 10) |
| #100 | `stage4/platform-ui` → #99 dalı | Aşama 4: arayüz (migration yok) |
| #101 | `stage5/integration-release-readiness` → #100 dalı | Aşama 5: güvenlik düzeltmesi (migration 11), testler, belgeler |

**Doğrulanan:** zincir yerelde sırayla `main` üzerine `--no-ff` birleştirildiğinde (#96 → #101 dalları) çakışma yok ve son ağaç #100 ucuna eşit (Aşama 5 için aynı kontrol rapora eklendi). Birden çok PR'ın dokunduğu dosyalar (KURULUM, PROJECT_STATUS, README, admin/index.html, replay betiği, baseline 04/07, baseline README) sırayla birleşince çakışmadı.

## 2. Güvenli birleştirme sırası
1. #96 → `main` (**"Create a merge commit"**; squash/rebase kullanma, yığılı dallar bozulur).
2. #97'nin hedefini `main` yap, birleştir. Sonra #98, #99, #100, #101 aynı şekilde: önce hedefi `main` yap, CI'ın yeşil kalmasını bekle, birleştir.
3. Her adımda `db-baseline-tests` ve diğer iş akışlarının yeşil olduğunu kontrol et.
4. **Birleştirme canlı veritabanını değiştirmez.** Migration'lar ayrıca, canlıya, sırayla ve onayla uygulanır (bkz. `DEPLOYMENT.md`).
5. GitHub Pages `main`'den yayınlıyorsa, birleştirme anında siteyi değiştirir. Site yeni sütun/fonksiyon gerektirmez ama migration 11 uygulanmadan yeni genel sayfa **çalışır** (yalnızca anon rolü kullanır); migration 11 yalnızca güvenlik açığını kapatır. Önerilen sıra: migration'ları (canlı, onayla) uygula, sonra siteyi yayınla.

## 3. Migration bütünlüğü (PostgreSQL 16 yerel, PostgreSQL 17 CI)
- Eski `main` baseline'ı + 11 migration (20261215 … 20261230) **= yeni baseline** (şema, fonksiyon+yetki, tetikleyici ve politika parmak izi aynı).
- Migration'lar **ileri yönlü**tür; her biri bir kez uygulanır. Tekrar çalıştırma denemesi (tek işlemde): 8, 9, 10 ve 2 numaralı migration "zaten var" hatasıyla reddedilir ve durum değişmez; 3, 4, 5, 7 `create or replace` içerdiğinden **eski bir migration'ı sonradan yeniden çalıştırmak, sonraki aşamaların fonksiyonlarını eski haline döndürür** (ör. #7'yi yeniden çalıştırmak Aşama 3 rapor fonksiyonunu geri alır). Kural: bir migration'ı asla yeniden çalıştırma; Supabase CLI geçmiş tablosu bunu zaten önler.
- Veriyi silen/değiştiren komut taraması: tablo/sütun/şema düşüren veya veri güncelleyen migration yoktur. `delete` yalnızca yönetici-only `erase_player()` gövdesindedir; `drop function/trigger` yalnızca yeniden oluşturma içindir.
- Temiz kurulum yolu **baseline**'dır (ilk migration'lar Supabase panelinde oluşturulmuş tablolara dayanır; yalnız migration'larla boş veritabanı kurulamaz). Baseline dosyaları artık `NN_*.sql` biçiminde 10'a kadar sayılıdır; `replay_baseline.sh` önceden `0*.sql` ile ≥10 numaralıları sessizce atlıyordu (düzeltildi).

## 4. Bulgular ve düzeltmeler (Aşama 5)
| # | Bulgu | Durum |
|---|---|---|
| S5-1 | **Oturum açmış, personel rolü olmayan herhangi bir hesap yayınlanmış oyuncuların `date_of_birth` alanını okuyabiliyordu** (politika `anon, authenticated`; sütun kısıtı yalnız anon'da). Supabase Auth'ta açık kayıt açıksa bu, reşit olmayan oyuncuların doğum tarihinin sızması demektir. | Migration 11: herkese açık okuma politikaları yalnız `anon`. Gerçek rol testiyle kanıtlandı, bozma denemesiyle doğrulandı. **Canlı projede açık kayıt (sign-up) ayarı doğrulanamadı; migration 11 uygulanana kadar risk geçerlidir.** |
| S5-2 | Son yönetici API üzerinden silinebiliyor/düşürülebiliyordu (kendini kilitleme). | Migration 11: `user_roles_guard_last_admin`. Bakım bağlantıları etkilenmez. |
| S5-3 | `replay_baseline.sh` 10 ve üzeri numaralı baseline dosyalarını yüklemiyordu. | Düzeltildi. |
| S5-4 | Genel sayfa, aynı tarayıcıda kayıtlı personel oturumunu kullanabilirdi. | `persistSession:false`; test eklendi. |
| — | Eski bir migration'ın yeniden çalıştırılması sonraki fonksiyonları geri alır. | Belgelendi (yukarıda). |

## 5. Rol bazlı güvenlik matrisi (gerçek veritabanı yetkileri)
`supabase/tests/security_role_matrix_test.sql` (anon, rolsüz kullanıcı, editör, yönetici) ve CI'da gerçek PostgREST üzerinde `tests/integration/real_stack.mjs` (HTTP seviyesinde 26+ kontrol). Ayrıntı `SECURITY.md`.

## 6. Puanlama tutarlılığı
`supabase/tests/report_consistency_test.sql`: tek-rapor ve çok-maç giriş noktaları aynı anlık görüntüyü üretir; tekrar çalıştırma aynı sonucu verir; kayıtlı anlık görüntüden **bağımsız yeniden hesap** (kategori puanı 5.57, kapsam %87.5, genel puan 5.57) saklanan değerle eşleşir; sonradan değişen rubrik kayıtlı raporu etkilemez; N/E hiçbir zaman puana dönüşmez. Bu test bozma denemesiyle doğrulanmadı.

## 7. Futbol veri sistemi (kapsam kararı)
Oyuncu birleştirme, kaynak→kanonik profil aktarımı ve zamanlanmış güncelleme **bu aşamada geliştirilmedi**. Gerekçe: birleştirme geri alınamaz bir veri işlemidir (silme/yeniden bağlama, silinmiş oyuncu bastırma tablosu ve rapor anlık görüntüleriyle etkileşir) ve canlı veride denenmeden güvenli şekilde tamamlanamaz; kaynak→profil aktarımı lisans (`public_display_allowed`) ve genç oyuncu verisi kararları gerektirir; zamanlama canlı ortam ve gizli bilgi gerektirir. Eksik olarak belgelendi (bkz. `FOOTBALL_DATA_ARCHITECTURE_v1.0.md` §6–9). StatsBomb Open Data ticari kullanım için serbest kabul **edilmedi**; Vel için ticari lisans yoktur, herkese gösterim kapalıdır. Yeni ücretli/lisanslı kaynağa erişim yoktur.
