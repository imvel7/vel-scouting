# Vel Scout – Proje durumu ve devir notu (güncelleme: 31 Aralık 2026, Aşama 5)

## Aşama 5 özeti — neyin hangi durumda olduğu
**Tamamlanmış ve CI'da test edilmiş (PostgreSQL 17):** 11 migration'ın temiz uygulanması ve baseline eşitliği (yerelde PG16'da kanıtlandı, CI baseline'ı PG17'de kurar); 16 geri alınan SQL testi (rol bazlı güvenlik matrisi, rapor tutarlılığı dahil); Node 85 test; Python 15 test; gizlilik testleri; gerçek PostgREST + gerçek supabase-js ile tarayıcı entegrasyonu (sentetik veri).
**Yerelde denendi, CI'da değil:** bozma (mutation) denemeleri, klavye/odak denemesi, mobil taşma ekran görüntüleri.
**Mimari olarak hazır, çalıştırılmadı:** yedekleme/geri yükleme prosedürü (`DEPLOYMENT.md`), alan adı/HTTPS, ilk kurulum adımları.
**Yapılmadı:** oyuncu birleştirme akışı, kaynak→kanonik profil aktarımı, zamanlanmış içe aktarma (gerekçe: `architecture/STAGE5_INTEGRATION_PLAN_v1.0.md` §7), gerçek Supabase projesi ve Supabase Auth ile uçtan uca deneme, ekran okuyucu/gerçek cihaz denemesi, sayısal role-fit puanı (metodolojide yok), güvenilirlik istatistiği (≥3 bağımsız değerlendirici gerekir).
**Güvenlik düzeltmesi (migration 11):** rolsüz oturum açmış hesapların doğum tarihi okuyabilmesi kapatıldı; **canlıda uygulanmadı**. Bkz. `SECURITY.md`.
**Veri kaynakları ve lisans:** yalnızca StatsBomb Open Data bağlı (elle); araştırma/analitik amaçlı açık veri, atıf gerekir, ticari lisans yok, herkese gösterim kapalı. AfriSkaut/OpenPlay bağlı değil. Ücretli/lisanslı kaynak erişimi yok. Ayrıntı: `architecture/FOOTBALL_DATA_ARCHITECTURE_v1.0.md`.
**Birleştirme:** #96–#101 31 Aralık 2026'da `main`'e birleştirildi. Birleştirme migration'ları canlı veritabanına uygulamaz; canlı durum doğrulanmadı.
**Herkese açık site (1 Ocak 2027):** ana sayfa, oyuncu keşfi (mevki, ülke, kulüp, ayak, yaş kategorisi*, lig*, kanıt düzeyi, sıralama), oyuncu profili, kulüp/lig/maç sayfaları, metodoloji sayfası ve adres tabanlı gezinme `index.html` içinde. *Yaş kategorisi ve lig, oyuncunun kayıtlı maçlarından gelir; kesin yaş yayınlanmaz. Kulüp/lig/maç verisi için migration 12 gerekir. Sahte istemci + gerçek tarayıcıda denendi; gerçek Supabase ile denenmedi.


Bu belge kısa bir özettir. Ayrıntı için: `README.md` (ürün ve metodoloji), `KURULUM.md` (kurulum, migration sırası), `ROADMAP.md` §0 (güncel durum) ve §45, `supabase/baseline/README.md` (veritabanı baseline'ı).
Önceki sürüm 2 Aralık 2026 tarihliydi; o günden sonraki altı geliştirme ve regresyon sonrası bir düzeltme aşağıda.

## Üç durumu ayır: kodda, yerel testte, CI'da, canlıda
Aşağıdaki ifadeler dört ayrı şeyi anlatır ve karıştırılmamalıdır:
- **Kodda**: depodaki dosyalarda var. Yerel bir dalda commit'lendi, henüz GitHub'a gönderilmedi (bu bölüm eskidir; güncel durum yukarıdadır).
- **Yerel test**: bu geliştirme ortamında çalıştırıldı (PostgreSQL **16**).
- **CI**: GitHub Actions'ta (PostgreSQL **17**) çalıştı mı? Geliştirmeler henüz GitHub'a gönderilmediği (push edilmediği) için **hayır, henüz çalışmadı**.
- **Canlı Supabase**: **veritabanı içeriği ve migration durumu doğrulanmadı.** Hesap meta verisi (27 Aralık 2026, yalnızca proje listesi) ana projenin ve ayrı bir `vel-scouting-restore-test` projesinin `ACTIVE_HEALTHY` olduğunu gösteriyor (plan, boyut, duraklatma tarihi dönmedi). Daha önce, 15 Aralık 2026'da INACTIVE görünüyordu; bu tarihten sonra canlıya bağlanılmadı, hiçbir migration canlıya uygulanmadı veya uygulandığı doğrulanmadı.

## Çalışan ürün akışı (kodda)
Personel girişi (Supabase Auth; roller `admin` / `editor`) → oyuncu, kulüp, maç, oyuncu-maç bağlantısı → scouting oturumu (oyuncunun mevkisine uyan rubrikle) →
37 kriterli merkez stoper rubriğiyle kriter bazlı puanlama (puan 1–10, N/E, N/A, gerekçe) ve gözlem kaydı (bilgi türüyle) →
oturumu incelemeye alma ve tamamlama → tek veya çok maçlık rapor taslağı → incelemeye alma → yönetici yayını/arşivi →
rapor geçmişi → herkese açık sayfa (yalnızca yayınlanmış oyuncu ve rapor).

## 15–26 Aralık 2026'da eklenenler (hepsi kodda ve yerel testte; CI ve canlı bekliyor)
Migration'lar bu sırayla uygulanmalıdır (altıncısı regresyon sonrası eklendi):
1. `20261215083500_enforce_player_profile_status_rules.sql` – Oyuncu profili durum kuralları: yayınlama/arşivleme/geri alma yalnızca yönetici; geçişler draft→published, published→archived, archived→draft; yeni oyuncu yalnızca taslak. Panelde düğmeler yalnızca yöneticide, başarı mesajı veritabanı doğrulamasından sonra.
2. `20261223080000_public_report_basis.sql` – Herkese açık sayfa için `public_report_basis()`: yalnızca yayınlanmış oyuncunun yayınlanmış raporlarına ait metodoloji özeti (maç sayısı, pozisyon grubu, rubrik sürümü). Sayfada "Değerlendirmenin dayanağı", kanıt düzeyi açıklaması ve sınırlar.
3. `20261224090000_public_report_basis_rubric_status.sql` – Aynı fonksiyon rubriğin **güncel** durumunu (pilot/taslak/aktif/kullanımdan kaldırılmış) da döndürür; pilot rubrik için sayfada uyarı. Sabit "v0.8" metinleri kaldırıldı; sürümler veriye bağlı (yalnızca `index.html`).
4. `20261224120000_observation_information_type.sql` – `observations.information_type` (`observed` / `statistical` / `analytical_inference`, varsayılan `observed`) ve kısıtlar; tamamlama kuralları yalnızca `observed` kayıtları sayar. Panelde oturum oluşturma/listeleme/ayrıntı akışı, mevkiye göre rubrik süzme, bilgi türü seçimi.
5. `20261225090000_report_observation_types.sql` – Rapor anlık görüntüsü gözlemleri ve tür sayılarını (`observation_type_counts`) veritabanından yazar; geçmiş ekranında "Kayıt türleri", herkese açık sayfada tür sayıları. Eski sürümler geriye dönük doldurulmadı ("kayıtlı değil").
6. `20261226190000_enforce_session_rubric_position.sql` – (26 Aralık, regresyon sonrası) Scouting oturumunda rubrik–mevki eşleşmesi veritabanında zorunlu: yalnızca `centre_back` ↔ `CB`; kayıtsız mevki ve eşleşmesiz grup reddedilir. Mevcut oturumlar değişmedi. Panel aynı kuralı uygular.
7. `20261227120000_require_completed_sessions_for_reports.sql` – (27 Aralık, Aşama 1 denetimi; yerel dal `stage1/hardening`, PR #96'nın parçası değil) `create_scout_report_bundle()` taslak/incelemedeki oturumları reddeder (22023); önceden yalnızca çoklu maç yolu bunu zorunlu kılıyordu. Yerelde test edildi, CI'da henüz çalışmadı, canlıya uygulanmadı.
8–9. `20261228090000_football_data_foundation.sql` ve `20261228100000_football_match_data_and_ingestion.sql` – (28 Aralık, Aşama 2; dal `stage2/football-data-infra`) futbol veri altyapısı: kaynak/lisans kaydı, içe aktarma, kimlik eşleştirme, çelişki kayıtları, kadro/olay/istatistik tabloları. Ayrıntı: `architecture/FOOTBALL_DATA_ARCHITECTURE_v1.0.md`. Yerelde test edildi; canlıya uygulanmadı.
10. `20261229090000_scoring_engine_integrity.sql` – (29 Aralık, Aşama 3; dal `stage3/scoring-reporting-engine`) puanlama ve rapor motoru bütünlüğü. Ayrıntı: `architecture/STAGE3_SCORING_REPORTING_v1.0.md`. Yerelde test edildi; canlıya uygulanmadı.

Aşama 4 (dal `stage4/platform-ui`, migration yok): genel site yeniden tasarımı, yönetim paneli ek ekranları. Ayrıntı: `architecture/STAGE4_PLATFORM_UI_v1.0.md`. Node testleri 85; gerçek Supabase ile tarayıcı denemesi yapılmadı.

Belge çalışması: `README.md`, `KURULUM.md`, `ROADMAP.md` (§0, §45) güncellendi; bu belge ve `supabase/baseline/README.md` de şimdi güncellendi.

## Testler ve CI (bu ortamda ne çalıştı, ne çalışmadı)
- **Yerel, PostgreSQL 16:** `scripts/replay_baseline.sh` baseline'ı boş veritabanına kurup 14 geri alınan SQL testini çalıştırır: **14/14 geçti** (12., 13. ve 14. test Aşama 1, 2 ve 3 dallarında; `main` ve PR #96'da 11 test vardır).
- **Yerel, Node 22 sahte Supabase istemcisiyle:** `node --test tests/*.test.mjs` **71/71 geçti** (eskiden 29'du). Bunlar gerçek veritabanına bağlanmaz.
- **Tarayıcı:** yönetim paneli ve herkese açık sayfa, Supabase'in yerine konan sahte bir istemciyle Playwright'ta denendi; gerçek Supabase ile tarayıcı denemesi **yapılmadı**.
- **CI (PostgreSQL 17):** `db-baseline-tests.yml`, `admin-ui-tests.yml`, `public-site-privacy.yml` workflow'ları tanımlı; yeni testler dahil **henüz çalışmadı**. Yerel PostgreSQL 16 sonucu CI sonucu yerine geçmez.
- `supabase/tests/scouting_session_immutability_test.sql` canlı proje içindir; replay döngüsünde yoktur.

## Güvenceler (veritabanı seviyesinde)
Tüm tablolarda RLS; yayın ve arşiv yalnızca yönetici; yayınlanmış rapor içeriği ve kanıt derecesi değişmez; rapor sürümleri eklemeli (güncelleme engelli); oturum durum yolu ve tamamlama kuralları API rolleri için zorunlu; rapor yalnızca rapor fonksiyonuyla oluşur; kanıt derecesi ve genel puan sunucuda hesaplanır; eksik veri uydurulmaz ("puan yok"); genç oyuncu kişisel verisi herkese açık değildir; oyuncu silme yönetici işlemidir (`erase_player`, 2 Aralık 2026). Bu kurallar yerel testlerde sınandı; canlıdaki durumları bu belge yazılırken doğrulanmadı.
Not: editörler yayınlanmış bir profilin durum dışındaki alanlarını hâlâ düzenleyebilir (önceden vardı, değişmedi).

## Henüz YAPILMAYANLAR (bilerek açık)
- **Gerçek pilot uygulama yapılmadı.**
- **Üç değerlendiricili güvenilirlik çalışması yapılmadı.**
- **Kalibrasyon yapılmadı.**
- **Metodoloji saha verisiyle doğrulanmadı.** Mevcut tek rubrik (merkez stoper, `CB-METH-0.8-ANCHORS-1.0`) kayıtlı durumuyla `pilot`'tur; panelde rubrik durumunu değiştiren bir işlem yoktur.
- **Canlı Supabase doğrulanmadı** (yukarıya bak). Yayınlanmış gerçek raporların güncel durumu da bilinmiyor.
- Diğer altı mevki rubriği: çıpalar taslak, veritabanında yok.
- Genç oyuncu verisi: hukuki sorular ve kapılar (`vision/afriskaut_open_data/YOUTH_DATA_COMPLIANCE_CHECKLIST.md`); gerçek genç oyuncu verisi kapı G5 geçilmeden Supabase'e girmez.
- Videolar yalnızca bağlantıdır; yükleme/barındırma/otomatik işleme yoktur ve eklenmeyecektir.
- Sızmış şifre koruması Supabase planına bağlıdır (en son denetimde tek canlı güvenlik uyarısıydı; güncel durum doğrulanmadı).
- **Kapsamlı son regresyon ve genel inceleme henüz yapılmadı;** geliştirmeler bitince planlanıyor.

## Açık karar ve teknik borç
- Pilot tamamlanmadan puanlı raporun yayınlanıp yayınlanmayacağı (yayın politikası) ve gözlem metinleri/istatistik kaynak adlarının herkese açık olup olmayacağı: proje sahibi kararı. Şu an bunlar herkese açık değildir.
- Rubrik durumu rapor anlık görüntüsüne kopyalanmaz; sayfa güncel durumu gösterir.
- Baseline'da tohum veri (rubrikler) yok; stoper rubriği yalnızca `20261110174605` migration'ında. Baseline boş gerçek bir Supabase projesinde denenmedi.
- Altı geliştirme ve düzeltme yerel dalda migration'lar tarih sırasıyla ayrı commit olarak hazır; GitHub'a gönderilmesi (push), PR ve CI sonucu bekliyor.

## Nasıl devam edilir
1. Karar: commit/push ve CI'nın çalışması. 2. Canlı projeyi yeniden etkinleştirip `supabase_migrations.schema_migrations` ile hangi migration'ların uygulandığını doğrulamak, eksikleri `KURULUM.md` §2B sırasıyla uygulamak, ardından `supabase/baseline/schema_fingerprint.sql`'i canlıda çalıştırıp karşılaştırmak. 3. Geliştirmeler bitince kapsamlı regresyon. 4. Pilot ve güvenilirlik çalışmalarının metodoloji ekibiyle planlanması.
Kurallar: canlı veritabanında önce geri alınan deneme, sonra migration; küçük testli PR; CI geçmeden birleştirme yok; gizli anahtarlar koda girmez; her yeni migration `supabase/baseline/` ile birlikte güncellenir.
