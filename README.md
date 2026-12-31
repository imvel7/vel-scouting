# Vel Scouting

Vel Scouting; özellikle genç yeteneklere odaklanan, bağımsız ve kanıta dayalı bir futbolcu değerlendirme platformudur. Amaç bir oyuncuyu "potansiyelli" diye etiketlemek değil; bugünkü oyununu, rolünü ve gözlemlenebilir performansını kaynağı belli kanıtlarla tanımlamaktır. Potansiyel ve transfer uygunluğu ayrı katmanlardır ve henüz yoktur.

**Durum (26 Aralık 2026):** Platform geliştirme aşamasındadır. Metodoloji belgeleri ve yazılım vardır; ancak **gerçek bir scout pilotu yapılmamıştır** ve **üç bağımsız değerlendiricili güvenilirlik/kalibrasyon çalışması yapılmamıştır**. Bu nedenle puanlar doğrulanmış bir performans ölçütü olarak yorumlanmamalıdır. Ayrıntı için `ROADMAP.md` §0.

## Nasıl çalışır

İki statik sayfa ve bir Supabase projesi:

- `index.html` — GitHub Pages'te yayınlanan herkese açık sayfa. Yalnızca yayınlanmış oyuncuları ve yayınlanmış raporları gösterir.
- `admin.html` — personel paneli (giriş gerektirir). Oyuncu, kulüp, maç, scouting oturumu, puanlama, gözlem, rapor ve yayın işlemleri burada yapılır.
- Supabase (PostgreSQL + Auth). Tüm tablolarda satır düzeyi güvenlik (RLS) vardır. Edge Function kullanılmaz. Sunucu tarafı kurallar tetikleyici ve fonksiyonlarla veritabanında zorunlu kılınır; panel yalnızca bu kuralları kullanıcıya gösterir.

Sayfalara yalnızca Supabase *publishable* anahtarı konur. `service_role` veya gizli anahtar hiçbir zaman koda, GitHub'a veya sohbete girmez.

## Roller ve yetkiler

| İşlem | Anonim | Editör | Yönetici |
|---|---|---|---|
| Yayınlanmış oyuncu ve rapor görme | Evet (yalnız izin verilen alanlar) | Evet | Evet |
| Oyuncu kaydı oluşturma (her zaman taslak) ve düzenleme | Hayır | Evet | Evet |
| Oyuncu profilini yayınlama / arşivleme / taslağa alma | Hayır | **Hayır** | Evet |
| Oturum, puan, gözlem girişi; oturum durum geçişleri | Hayır | Evet | Evet |
| Rapor oluşturma, incelemeye alma, taslağa döndürme, düzeltme taslağı | Hayır | Evet | Evet |
| Raporu yayınlama / arşivleme | Hayır | **Hayır** | Evet |
| Oyuncuyu kalıcı silme (`erase_player`) | Hayır | Hayır | Evet |

Yayın yetkileri yalnızca panelde gizlenmez; veritabanı tetikleyicileri API rolleri için bunları zorunlu kılar. Rubrik durumunu (`pilot`, `active` …) değiştirmek için panelde bir işlem yoktur; bu SQL ile yapılan bir bakım işlemidir ve bu belge hiçbir rubriği `active` olarak kaydetmez.

## Yaşam döngüleri

**Oyuncu profili** (`players.profile_status`): `draft` → `published` → `archived` → `draft`. Bunlar dışındaki geçişler (ör. `draft → archived`, `archived → published`) veritabanında reddedilir; yayınlanabilmesi için arşivlenmiş profil önce taslağa alınır. API'den eklenen yeni oyuncu `draft` olmak zorundadır. Anonim kullanıcı yalnızca `published` profilleri görür; arşivlenen oyuncunun raporları da herkese açık listeden kalkar.

**Scouting oturumu** (`scouting_sessions.status`): `draft` → `in_review` → `completed` → `locked`; `completed` → `in_review` ile yeniden açılabilir. Tamamlanmış ve kilitli oturumun puanları, gözlemleri ve video bağlantıları değiştirilemez ve silinemez (oyuncu silme hariç). Kilitleme panelden geri alınamaz. Kurallar veritabanındadır (API rolleri için): incelemeye almak için her kriterin kayıtlı bir durumu (puanlı, N/E veya N/A) olmalı; tamamlamak için en az bir kriter puanlı olmalı, **her kriter satırının** (N/E ve N/A dahil) gerekçesi olmalı, puanlı her kriterin en az bir **doğrudan gözlemi** olmalı; 9–10 puanlı kriter için en az 50 karakterlik gerekçe ve iki doğrudan gözlem gerekir. Geçişlerin sırası da veritabanında zorunludur (ör. `draft → locked` reddedilir).

**Rapor** (`scout_reports.report_status`): `draft` → `review` → `published` → `archived` (`review` → `draft` geri dönüşü de vardır). Rapor yalnızca rapor fonksiyonlarıyla (`create_scout_report_bundle`, çok maçlı akış için `create_multi_match_scout_report_bundle`) oluşur; kanıt derecesi ve genel puan sunucuda hesaplanır, elle girilemez. Yayınlanmış raporun içeriği ve derecesi değişmez; düzeltme, eskisini işaret eden yeni bir taslak olarak hazırlanır.

## Puanlama ve metodoloji

- Yapı: ortak değerlendirme çerçevesi + pozisyon metodolojileri (`methodology/`). Veritabanında şu an **yalnızca merkez stoper rubriği** vardır: 5 kategori, 37 kriter, 1–10 puan çıpaları; sürüm `CB-METH-0.8-ANCHORS-1.0`, durumu **`pilot`**. Diğer altı pozisyon grubunun metodolojileri belge olarak vardır; çıpaları **taslaktır** ve veritabanında rubrikleri yoktur.
- **Rubrik–mevki eşleşmesi veritabanında da zorunludur** (migration `20261226190000`): bir scouting oturumu yalnızca rubriğin pozisyon grubu oyuncunun ana mevkisine uyuyorsa oluşturulur veya o oyuncuya/rubriğe çevrilir. Tek var olan eşleşme `centre_back` ↔ `CB`'dir (büyük/küçük harfe duyarsız `stoper`, `centre-back`, `center-back`, `central defender` de kabul edilir; panelle aynı liste). Ana mevkisi kayıtsız oyuncu veya eşleşmesi tanımlı olmayan bir rubrik grubu **reddedilir** (hata kodu `23514`); başka mevkilerin rubrikleri var kabul edilmez. Kural yalnızca API rolleri (`authenticated`/`anon`) için çalışır, mevcut oturumlara ve raporlara dokunmaz; oyuncu veya rubrik değişmeyen güncellemeler (durum, not, tamamlama) etkilenmez. Panel aynı kuralı seçim listesinde uygular.
- Her kriter üç durumdan birindedir: **puanlı** (1–10), **N/E** (gözlenmedi; kapsamı düşürür, sıfır puan değildir) veya **N/A** (uygulanamaz; gerekçesi zorunludur ve kriter uygulanabilir ağırlıktan çıkar).
- Alan puanı yalnızca uygulanabilir ağırlığın en az %80'i puanlıysa üretilir. **Genel puan** yalnızca kanıt derecesi A veya B ise ve tüm alanlar yeterli kapsamdaysa üretilir; aksi hâlde raporda "genel puan yok" yazar. Yetersiz veri düşük puan olarak yorumlanmaz.
- Ana rol veya alternatif rol kararı için en az 3 ayrı maç ve en az 50 karakterlik rol kanıtı notu gerekir.
- Kriterler, ağırlıklar ve çıpalar bu depoda değiştirilmedi; değişiklikleri pilot bulgularına bağlıdır.

## Gözlem türleri

Her gözlem kaydı (`observations.information_type`) üç türden birindedir:

| Değer | Anlamı | Kuralı |
|---|---|---|
| `observed` | Maç videosunda doğrudan izlenen davranış | Puanın temel kanıtı yalnızca budur; oturum tamamlama bu türü sayar |
| `statistical` | İstatistik sağlayıcısından gelen veri | Kaynağı kayda yazılır; doğrudan gözlemin yerine geçmez; kanıt seviyesi "yüksek" olamaz |
| `analytical_inference` | Gözlem ve verilerden yapılan çıkarım | Doğrudan gözlem veya kesin bilgi olarak sunulmaz; kanıt seviyesi "yüksek" olamaz |

İstatistik ve çıkarım destekleyici bilgidir. Önceden kaydedilmiş gözlemler `observed` kabul edilir (o zamana kadar başka tür yoktu).

## Kanıt dereceleri (A / B / C)

Kanıt derecesi oyuncunun iyi olup olmadığını değil, değerlendirmeyi destekleyen **örneklemin gücünü** gösterir (`ROADMAP` ve `methodology/VEL_COMMON_EVALUATION_FRAMEWORK_v1.0.md` ile uyumlu; sunucuda hesaplanır):

- **A:** tam maç incelemesi onaylanmış ve en az 6 farklı maçın tam maç videosu.
- **B:** tam maç incelemesi onaylanmış ve 3–5 farklı maçın tam maç videosu.
- **C:** onaylı 1–2 tam maç **veya** özet/kısa klip gibi kaynaklar. Sınırlı gözlemdir; kesin genel hüküm verilmez.
- Hiçbiri sağlanmıyorsa derece verilmez.

Bunlar kaynak türü sınıflaması (birincil/istatistik/destekleyici) değildir.

## Rapor anlık görüntüsü ve geçmiş

Rapor oluşturulurken `report_versions` tablosuna bir sürüm eklenir; sürüm tablosu **yalnızca eklemelidir** (güncelleme reddedilir). Anlık görüntü; oyuncu, rubrik, oturumlar, puanlar, kategori ölçütleri, kanıt derecesi ve genel puan ile **gözlem kayıtlarını ve türlerini** içerir. Gözlem listesi ve tür sayıları (`observation_type_counts`) istemciden değil, veritabanındaki gözlem tablosundan alınır. Bu davranış `20261225090000` migration'ıyla gelir; ondan önce yazılmış sürümlerde tür bilgisi yoktur, geriye dönük doldurulmaz ve "kayıtlı değil" olarak gösterilir.

Rubrik **durumu** (pilot/etkin…) anlık görüntüye kopyalanmaz; kamuya açık sayfa rubriğin **güncel** kaydını gösterir, raporun oluşturulduğu andaki durumu değil.

## Herkese açık sayfa neyi gösterir

Gösterir: oyuncunun adı, uyruk, kulüp adı, mevkiler, ayak ve boy; raporun tarihi, metodoloji sürümü, kanıt derecesi, genel puan (varsa), ana/alternatif rol, güçlü yönler, gelişim alanları, nihai değerlendirme; dayanak bilgisi (incelenen maç sayısı, pozisyon grubu, rubrik kodu ve **güncel** rubrik durumu); doğrudan gözlem / istatistik verisi / analitik çıkarım **kayıt sayıları** ve tanımları; pilot veya taslak rubrikte "puanlar doğrulanmış performans ölçütü değildir" uyarısı; değerlendirmenin sınırları. Sayfadaki metodoloji sürümleri veriden gelir; veri yoksa "veri mevcut değil" yazar.

Gösterilmez (personel erişiminde kalır): doğum tarihi, özel notlar, gözlem metinleri, istatistik kaynak adları, video bağlantıları, oturum ve kriter puanı ayrıntıları, değerlendirici kimlikleri, taslak ve incelemedeki her şey. Bu kayıtlara anonim rol erişemez.

## Testler

- **Veritabanı:** `scripts/replay_baseline.sh` boş bir PostgreSQL'e `supabase/baseline/` dosyalarını kurar ve `supabase/tests/` altındaki 16 geri alınan testi çalıştırır (CI: `db-baseline-tests.yml`, PostgreSQL 17). `scouting_session_immutability_test.sql` canlı projede çalıştırılmak üzere yazılmıştır, replay betiğinde yoktur.
- **Gerçek yığın entegrasyonu:** `.github/workflows/real-stack-integration.yml` + `tests/integration/real_stack.mjs` — PostgreSQL 17 + gerçek PostgREST (gerçek RLS/yetkiler) + gerçek `supabase-js` (esm.sh) + headless Chromium, sentetik veriyle. Supabase Auth (GoTrue) bu yığında yoktur (oturumlar test JWT'leridir) ve hiçbir Supabase projesine bağlanılmaz.
- Aşama 1 mimari/güvenlik denetimi: `architecture/STAGE1_AUDIT_v1.0.md`.
- **Panel ve sayfa mantığı:** `node --test tests/*.test.mjs` (CI'da Node 22; 85 test). Tarayıcısız, sahte istemci/birim testleridir; gerçek veritabanına karşı değildir.
- **Python (ingestion):** `python -m unittest discover -s ingestion/tests -t .` (15 test, sentetik fixture).
- Gerçek Supabase projesi ve gerçek Supabase Auth ile uçtan uca deneme **yapılmadı** (canlı projeye dokunulmadı). Ayrıntı: `PROJECT_STATUS.md`, `SECURITY.md`, `DEPLOYMENT.md`.

## Depo yapısı

- `index.html`, `admin.html` — iki sayfa.
- `supabase/baseline/` — şema anlık görüntüsü (yeni kurulum için); `supabase/migrations/` — sıralı migration'lar; `supabase/tests/` — geri alınan DB testleri; `scripts/replay_baseline.sh`.
- `tests/` — Node testleri. `methodology/` — metodoloji ve çıpa belgeleri. `pilot/` — pilot hazırlık şablonları ve kayıtları. `architecture/`, `strategy/`, `video-sources/`, `vision/` — mimari kararlar, kaynak haritaları ve açık veri prototipleri.
- `vel_access_setup.sql` — ilk sürümün eski erişim betiği; yeni kurulumda baseline kullanılır (bkz. `KURULUM.md`).
- `KURULUM.md` kurulum ve migration sırası; `ROADMAP.md` tamamlananlar ve eksikler; `PROJECT_STATUS.md` 2 Aralık tarihli devir notu (eski olabilir).

Bu depo herkese açıktır; Actions günlükleri de herkese açıktır. Genç oyuncuya ait kişisel veri depoya veya herkese açık sayfaya konmaz.
