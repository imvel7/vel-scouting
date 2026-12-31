# Aşama 1 — Mimari, veri bütünlüğü ve güvenlik denetimi (v1.0)

Tarih: 27 Aralık 2026. Kapsam: repository incelemesi + yerel PostgreSQL 16 üzerinde baseline kopyası. **Canlı Supabase'e bağlanılmadı, hiçbir canlı SQL/migration çalıştırılmadı.** Bu belge sır içermez.
Kural: belge ile kod çelişirse kod esas alınır; fark burada not edilir.

## 1. Mimari (koddan doğrulanan)

| Katman | Gerçek durum |
|---|---|
| Ön yüz | İki statik sayfa: `index.html` (herkese açık, ~310 satır) ve `admin.html` (personel paneli, ~1750 satır). Framework, `package.json`, derleme adımı, TypeScript yok. |
| İstemci kitaplığı | `@supabase/supabase-js@2.119.0` (Aşama 1'de `@2`'den sabitlendi), `esm.sh` üzerinden tarayıcıda yüklenir; bütünlük (SRI) denetimi yok. |
| Yapılandırma / ortam değişkeni | Ortam değişkeni **yok**. `SUPABASE_URL` ve `sb_publishable_…` anahtarı iki HTML dosyasında sabit yazılıdır (publishable anahtar istemci için tasarlanmıştır; yetki RLS ile sağlanır). service_role / secret anahtarı repoda ve git geçmişinde bulunmadı. |
| Arka uç | Yalnızca Supabase Postgres 17 (RLS + SECURITY DEFINER RPC + tetikleyiciler). Edge Function yok. |
| Kimlik / yetki | Panel e-posta+şifre ile Supabase Auth; roller `public.user_roles` (`admin`, `editor`); RLS ve `private.is_vel_staff()/is_vel_admin()` yardımcıları. |
| Yayın | GitHub Pages, `main` dalından. |
| Test | Node `node --test tests/*.test.mjs` (sahte Supabase istemcisi; gerçek DB yok) 71 test; SQL: `scripts/replay_baseline.sh` (baseline + 12 geri alınan test). CI: `db-baseline-tests` (PG17), `admin-ui-tests`, `public-site-privacy`; ayrıca elle çalışan `openplay-source-probe`, `statsbomb-import-tests`. Workflow'lar `permissions: contents: read` ile sınırlıdır. |
| Python | `vision/` (37 dosya, ayrı, panelden bağımsız; Aşama 1'de değiştirilmedi). |

**Belge–gerçek farkı:** Talimat "10 migration" diyor; `supabase/migrations/` içinde bu denetimde **26 dosya** vardı (+1 yeni = 27). "22 public tablo, hepsinde RLS" ifadesi yerel baseline ile **uyuşuyor**. Yedek sistemi (`vel-scouting-backup`) bu oturumdan erişilemediği için **doğrulanamadı**, dokunulmadı.

## 2. Veritabanı bütünlüğü (yerel baseline kopyası, katalog sorguları)

- Tüm 22 public tabloda RLS açık; politikasız tablo yok; birincil anahtarsız tablo yok; `timestamp without time zone` yok; yinelenen indeks yok; public view yok.
- Aynı tablo/komut/rol için birden çok permissive politika yok. Politikalarda `auth.uid()`/yardımcı çağrıları sarmalanmamış (initplan) biçimde bulunmadı.
- `anon`: yalnızca yayınlı oyuncu/rapor sütunları (`date_of_birth` yok), kulüpler ve `public_report_basis()`. `anon`'a yazma yetkisi yok.
- `anon` tarafından çalıştırılabilen public fonksiyonlar: `public_report_basis()` (bilinçli) ve `set_updated_at()` (tetikleyici fonksiyonu, zararsız, eskiden beri).
- Tüm SECURITY DEFINER fonksiyonlarında `search_path` sabit.
- FK silme davranışı: oyuncu silinince maç bağlantıları ve raporlar CASCADE (bilinçli — `erase_player` akışı); `report_versions` UPDATE'e kapalı (testle doğrulandı), rapor silinince CASCADE ile silinir (DELETE korumasının ayrıntısı bu denetimde ayrıca test edilmedi); kullanıcı silinince `created_by`/`erased_by` SET NULL.

### Rapor fonksiyonları (`create_scout_report_bundle`, `create_multi_match_scout_report_bundle`)

Okunan ve yerelde denenen davranış:
- Aynı maç için birden çok değerlendirici oturumu: kriter başına **puanlanmış** satırların ortalaması alınır (N/E satırları ortalamaya girmez); maç düzeyinde sonuç `scored` / `not_applicable` (**tüm** oturumlar gerekçeli N/A) / `not_observed`. N/A yalnızca ağırlığı paydadan çıkarır, N/E paydada kalır. Kategori puanı maç sonuçlarının ağırlıklı ortalamasıdır; genel puan yalnızca kanıt A/B ve her kategori kapsamı ≥ %80 ise üretilir.
- Gözlemler istemcinin gönderdiği anlık görüntüden değil veritabanından alınır (migration 5).
- **Doğrulanan sorun (Orta):** tek oturumlu yol (`create_scout_report_bundle`, panelin doğrudan çağırdığı) `draft`/`in_review` oturumları, kısmen puanlanmış olsa bile kabul ediyordu; çoklu maç sarmalayıcısı `completed/locked` şartını zaten arıyordu. Yerelde taslak oturumla rapor üretildiği gösterildi. Düzeltildi (migration `20261227120000`). Etki sınırı: rapor yine `draft` durumunda doğar, taslak oturumla genel puan çıkması kapsam kuralı yüzünden zaten pek mümkün değildi; ama eksik verili bir oturum rapor geçmişine girebiliyordu.
- **Doğrulanmamış / kasıtlı bırakılan:** değerlendiriciler arası fark büyükse (ör. aynı maçta 3 ve 9) ortalama bunu gizler; bu bir hata değil metodoloji kararıdır (3 değerlendiricili güvenilirlik çalışması yapılmadı). Metodolojiye dokunulmadı.

## 3. Güvenlik denetimi

| Bulgu | Seviye | Durum |
|---|---|---|
| Repoda/geçmişte service_role, secret anahtar, JWT, bağlantı dizesi yok (ağaç + `-S`/`-G` geçmiş taraması) | — | Temiz |
| Tek oturumlu rapor yolu tamamlanmamış oturumu kabul ediyor | Orta | **Düzeltildi** (yerel, migration 7) |
| `esm.sh` üzerinden sürümü sabitlenmemiş (`@2`) harici betik | Orta (tedarik zinciri) | **Kısmen düzeltildi:** `2.119.0`'a sabitlendi (jsr.io'da ~2 ay önce yayımlı; Node 71/71 ve route-stub'lı tarayıcı yüklemesinde sayfa hatası yok). **SRI eklenmedi:** esm.sh bu ortamdan erişilemedi, doğru hash'i doğrulayamadım; uydurmadım. esm.sh'in iç bağımlılıkları (auth-js vb.) hâlâ semver aralığıyla çözülür; tam tekrarlanabilirlik için self-host önerilir. Gerçek esm.sh yanıtıyla canlı tarayıcı testi yapılmadı. |
| `player_erasure_log.erased_by` FK'sinde kapsayıcı indeks yok | Düşük | Düzeltilmedi (küçük, yalnızca yönetici yazar; ölçülmüş sorun yok) |
| Panel `innerHTML` kullanır (50 yer) | Bilgi | Kullanıcı verisi `esc()` ile, bağlantılar `safeVideoUrl()` + `esc()` ile işleniyor; örnekleme yapıldı, tam statik analiz yapılmadı |
| `set_updated_at` anon'a çalıştırılabilir | Düşük | Eskiden beri, zararsız |
| Gerçek hesapla RLS davranışı | Bilgi | Yalnızca yerelde `set local role` + JWT talepleriyle test edildi; gerçek Supabase Auth ile tarayıcı testi yapılmadı |
| Yedek altyapısı, canlı RLS durumu | — | Doğrulanamadı |

Kritik ve yüksek seviyede doğrulanmış bulgu yoktur (yerel baseline için). Canlı veritabanının baseline ile aynı olduğu doğrulanmadı.

## 4. Teknik kalite / performans
- N+1: panel birkaç `select` ile liste yükler; ölçülmüş yavaşlık yok. Veri küçük olduğu için indeks/performans optimizasyonu yapılmadı (gereksiz).
- Tek büyük dosya (`admin.html`, satır içi JS) bakım riski taşır; bölmek büyük mimari değişikliktir, Aşama 4 için not edildi.
- Silinen/taşınan dosya yok (kullanılmadığı kanıtlanamayanlar korundu, ör. `vel_access_setup.sql` eski betik).

## 5. Sonraki aşamalara hazırlık
- **Aşama 2 (futbol veri altyapısı):** `matches`, `player_matches`, `videos`, `video_sources` ve StatsBomb/OpenPlay içe aktarma betikleri/CI var; istatistik tabloları (olay/istatistik kaynakları, sürüm, lisans) ve `statistical` gözlem türü için temel hazır ama ayrı şema gerekir. Yeni migration + test + RLS birlikte yazılmalı.
- **Aşama 3 (puanlama/rapor motoru):** kural SQL fonksiyonunda; test altyapısı (rolled-back SQL) hazır. Önkoşullar: yalnızca CB rubriği var, pilot/3 değerlendirici/kalibrasyon yapılmadı.
- **Aşama 4 (tam arayüz):** derleme sistemi yok; sayfa büyüdükçe bölme ve bağımlılık sabitleme gerekecek.
- **Aşama 5:** PR #96 merge → canlı migration sırası (7 migration), yedek, gerçek hesap testi sıralaması `KURULUM.md`'de.
- **Engeller:** canlı DB durumu bilinmiyor; 7 migration canlıda uygulanmadı; yedek doğrulanmadı.

## 6. Kapanış notları (27 Aralık 2026)

**Canlı Supabase — doğrulananlar:** yalnızca `list_projects` meta verisi: iki proje (`vel-scouting`, `vel-scouting-restore-test`), aynı organizasyon, eu-central-1, Postgres 17, ikisi de `ACTIVE_HEALTHY`; ana proje 9 Kasım, restore-test projesi 27 Aralık 2026'da oluşturulmuş. **Doğrulanamayanlar:** plan/ücretli plan bağlantısı, eklentiler, veritabanı boyutu, duraklatma tarihi, migration durumu, şema parmak izi, RLS'nin canlıdaki hali. Bu denetimde canlıda SQL, advisor, migration veya ayar değişikliği yapılmadı.

**Yedek / restore-test:** `imvel7/vel-scouting-backup` bu oturumdan erişilemez (GitHub erişimi etkin değil), bu yüzden yedek workflow'u, çalışma kayıtları ve restore test sonuçları **incelenemedi**. Ana repoda yedek/restore testine dair belge, workflow veya kayıt yok. `vel-scouting-restore-test` projesinin varlığı doğrulandı; restore'un **başarılı olduğuna dair kanıt bulunamadı**, başarılı denmiyor.

**esm.sh:** gerçek esm.sh yanıtıyla test yapılamadı (ağ engelli); SRI eklenmedi.
