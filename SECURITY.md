# Güvenlik notları

Bu belge depodaki koda ve testlere dayanır. **Canlı Supabase projesinin ayarları doğrulanmadı** (aşağıda "Doğrulanamayanlar").

## Roller ve veritabanı düzeyindeki yetkiler
| Rol | Okuyabilir | Yapabilir |
|---|---|---|
| anon (herkes) | Yayınlanmış oyuncuların güvenli sütunlarını (doğum tarihi **yok**), yayınlanmış raporlarını, bağlı kulüpleri, `public_report_basis()` | Başka hiçbir şey. Yazma yok. |
| Oturum açmış, rolsüz | Hiçbir kişisel/özel satır (migration 11 sonrası); public okuma yalnız anon | Hiçbir yazma; RPC'ler reddeder |
| editor | Tüm personel verisi | Oyuncu/maç/oturum/puan/taslak rapor yönetimi, çelişki kararı (kendi kimliğiyle). **Yapamaz:** yayın/arşiv, oyuncu durumu, silme (`erase_player`), rol yönetimi, kaynak/lisans kaydı, rubrik durumu |
| admin | Tümü | Yayın/arşiv, oyuncu durumu, kalıcı silme, rol yönetimi, kaynak kaydı, rubrik durumu (yalnız ileri). Son yönetici silinemez/düşürülemez |

Kontrol noktaları: RLS (tüm `public` tabloları), sütun yetkileri (anon), `SECURITY DEFINER` fonksiyonlar `search_path` sabit, anon için EXECUTE listesi `public_report_basis` + `set_updated_at`, koruyucu tetikleyiciler (rapor geçmişi eklemeli, durum geçişleri, tamamlanmış oturum salt okunur, rubrik değişmezliği, tekrar eden değerlendirici, son yönetici).

## Testler (gerçek veritabanı yetkileri)
- `security_role_matrix_test.sql` (CI PostgreSQL 17): anon, rolsüz, editör, yönetici; yükseltme, kimliğe bürünme (çelişkiyi başkası adına imzalama), son yönetici, yetki listeleri (katalog).
- `tests/integration/real_stack.mjs` (CI): gerçek PostgREST üzerinde HTTP düzeyinde aynı sınırlar + tarayıcıda gerçek supabase-js.
- Bozma denemeleri yerelde yapıldı (politikayı geri açma, tetikleyiciyi kaldırma, anon'a DOB verme, anon'a RPC verme); test hepsini yakaladı.

## XSS / IDOR
- Genel ve yönetim sayfaları veritabanı metnini `esc()` ile kaçırır; testte `<img onerror>` adı çalıştırılmadı. Profil adresi yalnızca UUID kabul eder. IDOR: kayıt erişimi satır düzeyinde RLS ile sınırlıdır; istemcide gizlenen düğmeler güvenlik sayılmaz. **Bilinen sınır:** personel (editor/admin) tüm personel kayıtlarını görür; kaydı kimin oluşturduğuna göre ayrım yoktur (tek ekip varsayımı).
- Genel sayfa her zaman anon rolüyle çalışır (oturum saklamaz).

## Sırlar
Repo yalnızca publishable anahtarı içerir (tasarım gereği herkese açık). `service_role`/secret anahtarı ve parolalar repoda yoktur; `public_site_privacy` testi bunu her PR'da tarar. Gerçek-yığın testindeki JWT sırrı her çalıştırmada rastgele üretilir.

## Doğrulanamayanlar (canlı proje gerektirir)
- Supabase Auth **açık kayıt (sign-up)** ayarı. Açıksa, migration 11 uygulanana kadar rolsüz hesaplar doğum tarihi okuyabilir. **Önerilen:** panelde Authentication › Sign In / Providers altında "Allow new users to sign up"ı kapat (yönetici hesapları davetle/elle açılır).
- Canlı RLS/grant durumunun baseline ile eşleşmesi; canlıda hangi migration'ların uygulandığı.
- GoTrue (oturum, e-posta onayı, parola politikası) davranışı: testlerde kullanılmadı.
- Ekran okuyucu ve gerçek cihaz denemesi yapılmadı.
