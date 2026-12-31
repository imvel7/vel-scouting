# Vel Scouting — Kurulum ve migration rehberi

Güncelleme: 26 Aralık 2026. Bu rehber depodaki kod ve SQL dosyalarına göre yazıldı. **Canlı Supabase projesinde hangi migration'ların uygulandığı bu belgeyi yazarken doğrulanmadı** (projenin son bilinen durumu 15 Aralık 2026'da "INACTIVE/duraklatılmış"tı). Aşağıdaki migration'ları uygulanmış varsayma; önce kendi projende kontrol et (§2B).

## 0. Güvenlik kuralları

- Sayfalara (`index.html`, `admin.html`) yalnızca Supabase **publishable** (eski adıyla `anon public`) anahtarı konur. `service_role` ve gizli (`secret`) anahtarlar siteye, GitHub'a, sohbete veya bu depoya asla girmez.
- Personel hesabının şifresi kimseyle paylaşılmaz.
- Genç oyuncuya ait kişisel veri depoya, herkese açık sayfaya veya Supabase'e kontrolsüz girmez (`vision/afriskaut_open_data/YOUTH_DATA_COMPLIANCE_CHECKLIST.md`).

## 1. Hangi yoldan gideceksin?

| Durum | Yol |
|---|---|
| Boş, yeni bir Supabase projesi | **A — Baseline ile kurulum** |
| Zaten çalışan bir Vel Scouting projesi | **B — Eksik migration'ları sırayla uygulama** |

İki yöntemi karıştırma: baseline, migration'ların *sonucunu* bir kerede kurar; üzerine aynı migration'ları uygulamak gerekmez ve çoğu zaman hata verir.

## 2A. Yeni proje: baseline ile kurulum

Baseline, `supabase/baseline/` altındaki dosyalardır ve şu sırayla yüklenir:

`01_tables` → `02_constraints` → `03_indexes` → `04_functions` → `05_triggers` → `06_rls_policies_grants` → `07_report_functions` → `08_football_data` → `09_scoring_engine` → `10_release_hardening`

- `00_supabase_stubs.sql` **yalnızca CI içindir** (Supabase'in zaten sağladığı roller ve `auth` şemasının yerine geçer). Supabase projesine yükleme.
- Dosyalar uzundur; telefonda SQL Editor'e yapıştırmak yerine bilgisayarda `psql` ile (`psql "<bağlantı dizesi>" -v ON_ERROR_STOP=1 -f dosya.sql`) yüklemek daha güvenlidir.
- Baseline bugüne kadar yalnızca **boş bir PostgreSQL'e (CI stub'larıyla)** kurularak denendi; boş bir *Supabase* projesine kurulumu denenmedi.
- **Baseline tohum veri içermez.** Merkez stoper rubriği (5 kategori, 37 kriter, puan çıpaları) yalnızca `supabase/migrations/20261110174605_create_vel_scouting_sessions_and_rubrics.sql` içindeki `insert` ifadelerinde vardır; ayrı bir tohum betiği henüz **yoktur**. Rubrik olmadan oturum ve rapor oluşturulamaz. Bu eksik `ROADMAP.md` §0'da açık işler arasındadır.
- `vel_access_setup.sql` ilk sürümün eski betiğidir; baseline kurulumunda **kullanılmaz**.

## 2B. Mevcut proje: eksik migration'ları uygulama

1. Uygulanmış migration'ları gör: Supabase'de `select version from supabase_migrations.schema_migrations order by 1;`
2. `supabase/migrations/` içindeki dosyaları ad sırasına (zaman damgası) göre uygula; yalnızca eksik olanları. Bu görevin kapsadığı son altı migration şu sırayla uygulanır:

   1. `20261215083500_enforce_player_profile_status_rules.sql` — oyuncu profili durum kuralları (yalnız yönetici yayınlar/arşivler; geçersiz geçişler reddedilir; yeni kayıt taslaktır).
   2. `20261223080000_public_report_basis.sql` — herkese açık sayfa için `public_report_basis()` fonksiyonu (maç sayısı, pozisyon grubu, rubrik kodu).
   3. `20261224090000_public_report_basis_rubric_status.sql` — aynı fonksiyona rubrik durumu eklenir (fonksiyonu silip yeniden oluşturur).
   4. `20261224120000_observation_information_type.sql` — `observations.information_type` sütunu, iki kısıt ve tamamlama kuralının yalnızca doğrudan gözlemi saymasını sağlayan fonksiyon güncellemesi.
   5. `20261225090000_report_observation_types.sql` — rapor anlık görüntüsüne gözlem türleri ve kaynak notları; `public_report_basis()` tür sayılarını da döndürür (yine silip yeniden oluşturur).
   6. `20261226190000_enforce_session_rubric_position.sql` — scouting oturumunda rubriğin pozisyon grubu oyuncunun ana mevkisine uymalı (şimdilik yalnızca `centre_back` ↔ `CB`; diğer her şey reddedilir). Yalnızca API rolleri için tetikleyici; mevcut oturumlara dokunmaz. 4'ten bağımsızdır.
   7. `20261227120000_require_completed_sessions_for_reports.sql` — (Aşama 1) `create_scout_report_bundle()` yalnızca `completed`/`locked` oturumları kabul eder; tek oturumlu rapor yolu da çoklu maç yolu ile aynı kuralı izler. Yalnızca fonksiyonu değiştirir; veriye dokunmaz. 5'ten sonra uygulanmalıdır (5'in fonksiyon gövdesini temel alır).
   8. `20261228090000_football_data_foundation.sql` — (Aşama 2) ülke/federasyon, veri kaynağı ve lisans kaydı, içe aktarma günlüğü, kimlik eşleştirme, kaynak bazlı değerler ve çelişki kayıtları. Yalnızca yeni tablolar; mevcut tablolara dokunmaz.
   9. `20261228100000_football_match_data_and_ingestion.sql` — (Aşama 2) kadro, olay, sağlayıcı istatistiği, kariyer geçmişi, `private.ingest_batch()` ve `players` üzerinde silme tetikleyicisi. 8'den sonra uygulanmalıdır. Sonrasında `supabase/seeds/020_data_sources_registry.sql` elle çalıştırılabilir.
   10. `20261229090000_scoring_engine_integrity.sql` — (Aşama 3) aynı değerlendiricinin aynı oyuncu-maç-rubrik için ikinci oturum açmasını engeller; kullanılmış veya taslak olmayan rubriğin yapısını (ağırlık, çıpa, kriter, kategori) kilitler, rubrik durumu yalnızca yönetici ve yalnızca ileri yönde; N/E ve N/A gerekçesi tamamlamada en az 20 karakter (mühendislik varsayılanı, metodoloji onaylı değildir); rapor anlık görüntüsü sürüm 2'yi sunucu kurar; değerlendirici karşılaştırma fonksiyonu. 5, 7 ve 8'den sonra uygulanmalıdır. **Uygulamadan önce:** `in_review` durumunda kısa N/E/N/A gerekçesi olan oturumlar bu kuralla tamamlanamaz (gerekçelerini uzatmak gerekir); eski rapor sürümleri geriye dönük doldurulmaz.
   11. `20261230090000_restrict_public_reads_and_protect_last_admin.sql` — (Aşama 5, **güvenlik**) herkese açık okuma politikalarını yalnızca `anon` rolüne daraltır (oturum açmış ama rolsüz hesapların yayınlanmış oyuncuların doğum tarihini okuyabilmesini kapatır) ve son yöneticinin silinmesini/düşürülmesini engeller. Veri değiştirmez. 10'dan sonra uygulanmalıdır. Aşama 5 öncesi her projede açıktır; uygulanana kadar Authentication'da açık kayıt kapalı olmalıdır.
   12. `20261231120000_public_match_context_reads.sql` — (herkese açık kulüp/lig/maç sayfaları) `anon` rolüne yalnızca **yayınlanmış bir oyuncunun maç kaydıyla bağlantılı** kulüp, lig, sezon, maç ve oyuncu-maç satırlarını okuma izni verir (sütun bazlı; doğum tarihi, gözlem, puan, rapor sürümü, kaynak verisi açılmaz). Bu migration uygulanmazsa site çalışır, ancak Kulüpler/Ligler/Maçlar sayfaları "veri okunamadı" der. Her zamanki gibi: bir kez, sırayla.
   - **Uygulamadan önce (salt okunur) kontrol:** kuralın dışında kalacak mevcut oturumlar var mı? Bunlar silinmez ve tamamlanabilir, ama bilmek iyidir:
     ```sql
select s.id, s.status, p.main_position, r.position_group
     from public.scouting_sessions s join public.players p on p.id=s.player_id join public.rubric_versions r on r.id=s.rubric_version_id
     where not (r.position_group='centre_back' and lower(btrim(coalesce(p.main_position,''))) in ('cb','stoper','centre-back','center-back','central defender'));
     ```

   Sıra önemlidir: 3 ve 5, 2'deki fonksiyonu değiştirir; 5, 4'teki sütuna bağlıdır. Bunlardan önceki migration'lar (`20261110…`–`20261202111949_player_erasure.sql`), `ROADMAP.md` ve `PROJECT_STATUS.md` kayıtlarına göre canlıya uygulanmıştı; bunu kendi projende `schema_migrations` ile doğrula.
3. **Kuru deneme:** her migration'ı gerçek uygulamadan önce, ilgili testle birlikte tek işlemde dene. Testler en sonda bilerek hata verip işlemi geri alır, yani hiçbir şey kalıcı olmaz:

   `psql "<bağlantı>" -v ON_ERROR_STOP=0 --single-transaction -f supabase/migrations/<migration>.sql -f supabase/tests/<test>_test.sql`

   Birden fazla migration'ı aynı denemede art arda verebilirsin (`-f 1.sql -f 2.sql -f test.sql`). Çıktıda `..._TESTS_PASSED` görmelisin; `FAILED` veya başka bir hata varsa sonraki adıma geçme. Migration — test eşlemesi (yerelde bu komutlarla denendi):

   | Migration | Test dosyası (`supabase/tests/`) |
   |---|---|
   | 1 | `player_profile_status_test.sql` |
   | 2 ve 3 birlikte | `public_report_basis_test.sql` (test rubrik durumunu da denetlediği için 2 tek başına geçmez) |
   | 4 | `observation_information_type_test.sql` |
   | 5 (4 uygulanmış olmalı) | `report_observation_types_test.sql` |
   | 6 | `session_rubric_position_test.sql` (kendi rubrik satırlarını ekler; geri alınır) |

   Testler kendi uydurma verilerini (`ZZ…`) işlem içinde yaratır, en az üç kriterli bir `pilot`/`active` rubrik arar ve **rubrik satırının durumunu işlem içinde geçici olarak değiştirebilir** (`public_report_basis` testi); işlem her zaman geri alındığı için kalıcı bir değişiklik kalmaz.
4. Gerçek uygulamayı Supabase'in migration yolu (CLI `supabase db push` veya arayüzdeki migration uygulaması) ile yap; sonra `supabase/baseline/schema_fingerprint.sql` sonucunu baseline'dan kurulan boş bir veritabanıyla karşılaştır. Bu karşılaştırma son altı migration için **henüz yapılmadı**.
5. Yeni bir migration yazarsan `supabase/baseline/` dosyalarını da aynı değişiklikle güncelle; aksi hâlde baseline ile canlı veritabanı ayrışır.

## 3. Panel ve sayfa yeni şemaya ne zaman ihtiyaç duyar?

- **`admin.html` migration 4'e (`information_type`) şart koşar:** gözlem listesi bu sütunu okur, gözlem kaydı bu sütuna yazar. Sütun yoksa gözlem listesi ve kaydı çalışmaz.
- `admin.html` rapor geçmişi sütunu ve rubrik durumu etiketleri için migration 5 ve rubrik tablosundaki `status` alanını kullanır; migration 5 uygulanmamışsa yeni raporlar tür bilgisi taşımaz.
- **Migration 6 yoksa** panel rubriği mevkiye göre yine süzer, ancak API ile doğrudan yazan bir editör uyumsuz rubrikle oturum açabilir; zorunluluk yalnızca arayüzdedir.
- **Migration 1 yoksa** panel yayın düğmelerini yine gösterir (yalnızca yöneticiye), ancak veritabanı editörün yayınlamasını veya geçersiz geçişleri engellemez. Yetkiler yalnızca arayüzde kalır; bu güvenli değildir.
- `index.html`, `public_report_basis()` fonksiyonunu çağırır (migration 2, 3, 5). Fonksiyon yoksa sayfa bozulmaz; dayanak bilgileri "veri mevcut değil" görünür.

Önerilen sıra: **önce veritabanı migration'ları, sonra panel/sayfa değişikliğinin GitHub'a gönderilmesi.**

## 4. İlk personel hesapları

1. Supabase → Authentication → Users: kullanıcıyı oluştur, UUID'sini kopyala.
2. SQL Editor'de rolünü ver: `insert into public.user_roles (user_id, role) values ('<UUID>', 'admin');` (editör için `'editor'`). Roller yalnızca `admin` ve `editor`'dür.
3. Şifreyi kimseyle paylaşma.

## 5. Siteyi GitHub Pages'te yayınlama

1. GitHub'da depo oluştur (`vel-scouting`), dosyaları yükle.
2. Settings → Pages → Source: *Deploy from a branch*; Branch: `main`, klasör `/(root)`.
3. `index.html` ve `admin.html` içinde `SUPABASE_URL` ve `SUPABASE_PUBLIC_KEY` sabitlerini kendi projenin Project URL'si ve publishable anahtarıyla değiştir. Başka hiçbir anahtar koyma.
4. Adres genellikle `https://<kullanıcı>.github.io/vel-scouting/` biçimindedir; personel paneli `.../admin.html` adresindedir.

## 6. Testleri çalıştırma

- **Veritabanı (bilgisayarda, boş bir PostgreSQL'e):** `PGHOST=… PGUSER=… PGPASSWORD=… PGDATABASE=… scripts/replay_baseline.sh` — baseline'ı kurar, küçük bir test rubriği ekler (`supabase/tests/ci_fixture.sql`) ve 11 geri alınan testi çalıştırır. Betik **mevcut bir Supabase veritabanında çalıştırılmaz**; boş, atılabilir bir veritabanı ister. CI PostgreSQL 17 kullanır; bu rehberin hazırlandığı yerel doğrulama PostgreSQL 16 ile yapıldı.
- **Panel ve sayfa mantığı:** `node --test tests/*.test.mjs` (CI'da Node 22). Gerçek veritabanına bağlanmaz.
- Gerçek personel hesabıyla elle tarayıcı testi için: `pilot/VEL_STAFF_BROWSER_TEST_PLAN_v1.0.md` (altı geliştirme ve bir düzeltme için henüz uygulanmadı).

## 7. Kurulum sonrası kontrol listesi

- [ ] Anonim (giriş yapılmamış) pencerede yalnızca yayınlanmış oyuncular görünüyor; doğum tarihi, özel not, gözlem metni, video bağlantısı görünmüyor.
- [ ] Editör hesabında oyuncu/rapor için Yayınla/Arşivle düğmeleri yok.
- [ ] Yönetici hesabında oyuncu ve rapor yayın düğmeleri var ve onay soruyor.
- [ ] Test verisi `ZZ-TEST` ön ekiyle girilir; işin sonunda yönetici `Kalıcı sil` ile temizler. Gerçek oyuncu verisiyle yayın denemesi yapma.
- [ ] Pilot veya taslak rubrikle üretilmiş raporda herkese açık sayfada "doğrulanmış performans ölçütü değildir" uyarısı görünüyor.

## Önemli: migration'lar ileri yönlüdür
Her migration yalnızca bir kez, sırayla uygulanır. Eski bir migration'ı sonradan yeniden çalıştırmak (özellikle 3, 4, 5, 7) sonraki aşamaların fonksiyonlarını eski haline döndürür. Ayrıntı: `architecture/STAGE5_INTEGRATION_PLAN_v1.0.md`. Yayınlama, yedek ve geri dönüş: `DEPLOYMENT.md`. Güvenlik notları: `SECURITY.md`.
