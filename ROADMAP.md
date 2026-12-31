# Vel Scouting — Proje Yol Haritası v1.0

**Tarih:** 10 Kasım 2026 (son güncelleme: 26 Aralık 2026 — güncel durum için §0)  
**Durum:** Metodoloji temeli oluşturuldu. Güncel ürün yönü: özel scouting video/maç kaynak sistemi ile kamuya açık raporlama alanını kesin biçimde ayırmak.

## 0. Güncel durum (26 Aralık 2026)

> Bu bölüm aşağıdaki tarihsel kayıtların önüne geçer. §1–§44 kayıtların yazıldığı günkü durumu anlatır; özellikle §2–§6'daki plan ve "Bekliyor" durumları eskidir. Kodla çelişen bir ifade görürsen bu bölüm ve kod esastır.

### Altı geliştirme ve bir düzeltme — ne yapıldı, nerede doğrulandı

Hepsi `/home/claude/vel-scouting` çalışma ağacında yapıldı ve yerel bir dalda commit'lendi; **GitHub'a gönderilmedi (push edilmedi), canlı Supabase'e uygulanmadı.**

| # | Geliştirme | Migration | Kodda | Yerel test | CI | Canlı |
|---|---|---|---|---|---|---|
| 1 | Oyuncu profili yayınlama (`draft/published/archived`, yalnız yönetici, geçersiz geçişler reddedilir) | `20261215083500` | Evet | Evet | Çalışmadı | Uygulanmadı / doğrulanmadı |
| 2 | Herkese açık sayfada metodoloji ve kanıt şeffaflığı (dayanak, A/B/C açıklaması, sınırlamalar) | `20261223080000` | Evet | Evet | Çalışmadı | Uygulanmadı / doğrulanmadı |
| 3 | Rubrik durumunun (pilot/etkin/kullanım dışı) raporlarda gösterilmesi, pilot uyarısı | `20261224090000` | Evet | Evet | Çalışmadı | Uygulanmadı / doğrulanmadı |
| 4 | Sabit "v0.8" ifadelerinin kaldırılması; sürümler veriden gelir | Yok (yalnız `index.html`) | Evet | Evet | Çalışmadı | Yayınlanmadı |
| 5 | Oturum akışı: rubriğin oyuncu mevkisine göre süzülmesi, oturum ayrıntısı, pilot verisi işareti, gözlem türü | `20261224120000` | Evet | Evet | Çalışmadı | Uygulanmadı / doğrulanmadı |
| 6 | Rapor anlık görüntüsü ve geçmişinde gözlem türleri; herkese açık sayfada tür sayıları | `20261225090000` | Evet | Evet | Çalışmadı | Uygulanmadı / doğrulanmadı |
| 7 | (Regresyon sonrası) Rubrik–mevki eşleşmesinin veritabanında zorunlu kılınması | `20261226190000` | Evet | Evet | Çalışmadı | Uygulanmadı / doğrulanmadı |

"Yerel test": PostgreSQL **16** ile `scripts/replay_baseline.sh` (11 DB testi, 11/11) ve `node --test tests/*.test.mjs` (71/71; sahte Supabase istemcisiyle, gerçek veritabanına karşı değil). CI PostgreSQL **17** kullanır ve bu değişiklikleri henüz görmedi. Arayüz yalnızca sahte veriyle doğrulandı; gerçek personel hesabıyla denenmedi.

### Bilerek ve açıkça tamamlanmamış olanlar

1. **Pilot uygulama yapılmadı.** Bu depoda tamamlanmış bir gerçek maç değerlendirmesi veya pilot puanı kaydı yoktur. Davinson Sánchez pilotu için yalnızca hazırlık kayıtları vardır (`pilot/` ve §10–§14: maç, oyuncu-maç bağlantısı, video kaynağı, taslak oturum kayıtları ve gözlem rehberleri).
2. **Üç bağımsız değerlendiricili güvenilirlik çalışması ve kalibrasyon yapılmadı.** Kalibrasyon protokolü yalnızca belgedir (`methodology/VEL_SCORING_ANCHORS_CALIBRATION_PROTOCOL_v1.0.md`). Stoper rubriği veritabanında `pilot` durumundadır; hiçbir rubrik `active` yapılmadı ve kalibrasyonu tamamlanmış gibi gösterilmemelidir.
3. **Metodoloji saha verileriyle doğrulanmadı.** 37 stoper kriteri, ağırlıklar ve çıpalar mantıksal tutarlılık denetiminden geçti (§2), gerçek maçlarda sınanmadı. Bu belgelerde değişiklik yapılmadı.
4. **Canlı ortam doğrulanmadı.** Supabase projesinin son bilinen durumu 15 Aralık 2026'da `INACTIVE` (duraklatılmış) idi; sonrasında yeniden sorgulanmadı. Altı geliştirmenin ve düzeltmenin migration'ları canlıya uygulanmadı, canlı şema parmak izi karşılaştırması yapılmadı, panelin yeni işlevleri gerçek personel hesabıyla tarayıcıda denenmedi, CI yeni testleri çalıştırmadı.
5. **Yayınlanmış gerçek rapor durumu.** §41'e göre yayın testi bilerek ertelenmişti ve `ZZ-TEST` raporu `review` durumundaydı; sonrasında yayınlanmış gerçek bir rapor kaydı bu depoda yoktur. Canlıdaki güncel durum doğrulanamadı. Pilot tamamlanmadan puanlı bir raporun yayınlanıp yayınlanmayacağı proje sahibinin yayın politikası kararıdır.

### Diğer açık işler
- **Rubrik–mevki eşleşmesi** artık veritabanında da zorunlu (`20261226190000`, 26 Aralık 2026; yerelde doğrulandı, canlıya uygulanmadı). Yalnızca `centre_back` ↔ `CB` eşleşmesi tanımlıdır; başka bir mevki grubunun rubriği eklenirken eşleşmesi ayrıca migration ile eklenmelidir, aksi halde oturum açılamaz (kapalı varsayılan). Canlıda mevcut oturum varsa KURULUM'daki salt okunur kontrol sorgusuyla bakılmalıdır.

- **Baseline'da tohum veri yok:** stoper rubriği (kategori, kriter, çıpa) yalnızca `20261110174605` migration'ında; boş projede kullanılabilir bir tohum betiği yazılmalı. Baseline'ın boş bir Supabase projesinde denenmesi de yapılmadı (yalnız boş PostgreSQL + CI stub'ları).
- **Rubrik durumunu değiştirecek panel işlemi yok.** Durum SQL ile değişir; "kalibrasyon tamamlandı" demenin ölçütü bir metodoloji kararıdır ve henüz tanımlanmadı. Herkese açık sayfadaki sabit "pilot henüz gerçekleştirilmedi" metni, bir rubrik `active` olduğunda güncellenmeli.
- **Rubrik durumu anlık görüntüye kopyalanmıyor:** sayfa rubriğin güncel durumunu gösterir, raporun oluşturulduğu andakini değil. `20261225090000` öncesi rapor sürümlerinde gözlem türü kaydı yoktur ve geriye dönük doldurulmaz.
- **Gözlem metinleri ve istatistik kaynak adları** anlık görüntüde saklanır ama herkese açık değildir (yalnız tür sayıları gösterilir). Kamuya açılması bir yayın politikası kararıdır.
- **Editör, yayındaki profilin durum dışı alanlarını** hâlâ düzenleyebilir (önceden de böyleydi; karar bekliyor).
- **Kalan altı pozisyon grubu:** metodoloji belgeleri vardır, çıpalar taslaktır, veritabanında rubrikleri yoktur; uzman onayı/kalibrasyon olmadan canlıya alınmaz.
- **Genç oyuncu verisi** ve hukuki/KVKK değerlendirmesi: `vision/afriskaut_open_data/YOUTH_DATA_COMPLIANCE_CHECKLIST.md` kapıları (G1–G6) açık; gerçek genç oyuncu verisi kapı G5 geçilmeden Supabase'e girmez.
- **Eski belge:** `PROJECT_STATUS.md` 2 Aralık tarihlidir (test sayıları ve sıradaki işler eskidir); bu görevde güncellenmedi. `supabase/baseline/README.md` içindeki ilk parmak izi sayıları da eskidir (yeni sayılar aynı dosyada, sonraki notlardadır).
- **Kapsamlı son regresyon ve genel inceleme henüz yapılmadı;** altı geliştirme ve düzeltme henüz GitHub'a gönderilmedi (push edilmedi). Migration'ların canlıya sırayla uygulanması için `KURULUM.md` §2B.

---

## 1. Proje hedefi ve ürün ilkeleri

Vel Scouting; farklı yaş ve seviyelerdeki futbolcuları kapsayan, özellikle genç yeteneklere odaklanan bağımsız bir futbolcu değerlendirme platformudur.

İlk ürünün amacı futbolcuyu yalnızca “potansiyelli” diye etiketlemek değil; önce bugünkü oyununu, oynadığı rolü ve gözlemlenebilir performansını kanıta dayalı biçimde tanımlamaktır. Potansiyel ve transfer uygunluğu daha sonra, ayrı değerlendirme katmanları olarak ele alınacaktır.

Temel ilkeler:
- Gözlem ve kanıt, kanaatin önünde gelir.
- Maç bağlamı, oyuncunun rolü ve takımın oyun yapısı puanlamaya dâhil edilir.
- Mevcut performans, potansiyel ve transfer uygunluğu birbirine karıştırılmaz.
- Yetersiz video veya veri, düşük puan olarak yorumlanmaz.
- Metodoloji sürümü ve rapor geçmişi korunur.
- Genç oyuncuların mahremiyeti ve güvenliği ürün tasarımının başından itibaren gözetilir.
- Video içerikleri izinsiz kopyalanmaz veya yeniden yayımlanmaz; kaynak ve kullanım hakları kaydedilir.

## 2. Şu ana kadar tamamlananlar

> *Tarihsel plan/kayıt (Kasım 2026). Güncel durum için §0.*

- Ortak değerlendirme çerçevesi v1.0 oluşturuldu.
- Stoper, bek/kanat bek, ön libero/merkez orta saha, hücumcu orta saha/10 numara, kanat, santrfor ve kaleci metodoloji dokümanları hazırlandı.
- Pozisyon ve rol sınırları dokümante edildi.
- İlk metodoloji kalite denetimi tamamlandı: ağırlık toplamları, alan hesapları ve rol ayrımları kontrol edildi.
- Stoper için 37 alt kriterin tamamına gözlenebilir davranış tanımları ve altı puan bandı içeren puanlama çıpaları v1.0 hazırlandı.
- Kalite denetimi raporunda puanlama çıpalarının yalnızca stoper için tamamlandığı, diğer altı pozisyon grubunun ve pilot kalibrasyonun beklediği açıkça kaydedildi.

**Önemli:** Bunlar dokümantasyon ve mantıksal tutarlılık kontrolleridir. Henüz gerçek maç üzerinde pilot yapılmış veya iki değerlendirici arasında kalibrasyon kanıtlanmış değildir.

## 3. Aşamalı devam planı

> *Tarihsel plan/kayıt (Kasım 2026). Güncel durum için §0.*

### Aşama 1 — Stoper pilotunu hazırlama

**Durum: Şablon v1.0 hazırlandı; gerçek maç üzerinde iş akışı testi bekliyor.**

Çıktılar:
- Tek tip maç ve oyuncu katılım bilgi formu.
- Zaman damgalı gözlem kayıt şablonu.
- Kriter, gözlem, bağlam, değerlendirme, kanıt seviyesi ve geçici puan alanları.
- N/E ve N/A kullanım gerekçeleri.
- Video kaynağı, erişim durumu ve kullanım hakkı kayıt alanları.
- Değerlendiriciler arası puan farkı ve uzlaşma günlüğü.

Kontroller:
- Önce aynı oyuncu için tam maç görüntülerinden bir maçla iş akışı denenir; bu tek maç nihai oyuncu notu veya A kanıt seviyesi üretmek için yeterli sayılmaz.
- Rol davranışını tanımlamak için en az üç farklı maçta tekrar eden kanıt aranır.
- A kanıt seviyesi için mevcut çerçevedeki en az altı tam maç şartı korunur.
- Bir kriter yalnızca maçta gözlenme fırsatı olmadığı için N/E olabilir; video yokluğu N/A gerekçesi değildir.
- Her alanın puanlanabilmesi için uygulanabilir kriter ağırlıklarında en az %80 kapsam aranır.

**Çıkış ölçütü:** Şablon gerçek bir maç üzerinde baştan sona doldurulabiliyor; gözlem ile yorum ayrılıyor ve eksik kanıt yanlışlıkla sıfır puana dönüşmüyor.

### Aşama 2 — Gerçek maç pilotu ve kalibrasyon

Çıktılar:
- Aynı maç(lar) üzerinde bağımsız doldurulmuş iki değerlendirme.
- Kriter, alan ve genel puan düzeyinde uyuşmazlık tablosu.
- Uyuşmazlıkların nedenleri: farklı gözlem, farklı bağlam yorumu, belirsiz puan çıpası veya yetersiz görüntü.
- Stoper metodolojisi ve puanlama çıpaları için revizyon listesi.

Kontroller:
- Resmî kulüp, lig, federasyon veya yayıncı kaynaklarında erişilebilir tam maç kayıtları önceliklendirilir.
- Maç görüntüsü bulunması, yeniden yayımlama hakkı olduğu anlamına gelmez.
- İki bağımsız insan değerlendirici olmadan resmî değerlendiriciler arası güvenilirlik/uyum doğrulaması yapıldığı iddia edilmez.
- Tek maçlık deneme, yalnızca iş akışı pilotudur; oyuncunun genel performansını kesinleştirmez.

**Çıkış ölçütü:** Uyuşmazlıklar açıklanmış, çıpalar gerekli yerlerde düzeltilmiş ve stoper rubriğinin hangi koşullarda güvenilir kullanılabileceği belgelenmiş olur.

### Aşama 3 — Kalan altı pozisyon grubunun puanlama çıpaları

Sıra:
1. Bek / kanat bek
2. Ön libero / merkez orta saha
3. Hücumcu orta saha / 10 numara
4. Kanat
5. Santrfor
6. Kaleci

Her grup için:
- Alt kriterlerin tamamı tek tek ele alınır.
- Aynı puan bandı mantığı ve kanıt kuralları korunur.
- Pozisyona özgü gözlenebilir davranışlar yazılır.
- Rol sınırları ve ortak çerçeveyle çelişki kontrolü yapılır.
- Doküman kalite denetiminden geçirilir.

**Çıkış ölçütü:** Yedi pozisyon grubunun tümünde kriter bazlı çıpalar tamamlanır; ancak her grubun saha doğrulaması ayrıca planlanır.

### Aşama 4 — Veri modelini metodolojiye göre tamamlama

Mevcut Supabase yapısında maç, oyuncu-maç bağlantısı, video, gözlem, scout raporu ve rapor sürümü tabloları bulunuyor. Ancak mevcut gözlem kaydı ve rapor formu kriter bazlı puanlamayı, değerlendirici ayrımını ve kalibrasyon geçmişini tek başına karşılamıyor.

Bu nedenle önce gereksinimler netleştirilecek, sonra şema değişikliği tasarlanacak.

Planlanan kavramlar:
- Değerlendirici kimliği ve değerlendirme oturumu.
- Gözlemin bağlı olduğu maç, oyuncu katılımı, zaman damgası ve kriter.
- Kriter puanı, N/E veya N/A durumu ve gerekçesi.
- Rubrik/metodoloji sürümü.
- Bağımsız değerlendirmelerin karşılaştırılması.
- Hesaplanan alan puanları, kriter kapsamı ve rapor anlık görüntüsü.

**Kontrol:** Gerçek Supabase şeması yeniden doğrulanmadan SQL veya yönetim paneli alanları varsayımla değiştirilmez.

**Çıkış ölçütü:** Gözlemden rapora kadar tüm puanların kaynağı izlenebilir; eski raporlar yeni metodoloji güncellemesiyle sessizce değişmez.

### Aşama 5 — Yönetim panelini gerçek scouting iş akışına dönüştürme

Planlanan iş akışı:
1. Kulüp, organizasyon, sezon ve maç kaydı.
2. Oyuncunun maç kadrosu/katılımı ve oynadığı rol.
3. Video kaynağı ve erişim/hak durumu.
4. Zaman damgalı gözlemler.
5. Kriter bazlı değerlendirme ve kanıt kapsamı.
6. Otomatik ağırlıklı hesaplama ve doğrulama uyarıları.
7. Taslak rapor, sürümleme, inceleme ve yayın onayı.

**Çıkış ölçütü:** Bir scout raporu, yalnızca serbest metin girişiyle değil, izlenebilir maç kanıtları üzerinden üretilebilir.

### Aşama 6 — Kamuya açık futbolcu profili ve rapor deneyimi

Öncelikli ekranlar:
- Futbolcu profili ve temel futbol bilgileri.
- Güncel performans özeti ve ana rol.
- Güçlü yönler ve gelişim alanları.
- Kanıt seviyesi, incelenen maç sayısı ve metodoloji sürümü.
- Ayrıntılı rapor ile paylaşılabilir kısa rapor özeti.

Yayın politikası:
- Taslak ve özel değerlendirmeler herkese açık olmaz.
- Genç oyuncular için varsayılan görünürlük, veri minimizasyonu ve uygun izin/koruma süreçleri tasarlanır.
- Özel iletişim bilgileri, hassas kişisel bilgiler veya güvenliği riske atabilecek ayrıntılar herkese açık profile konmaz.

**Çıkış ölçütü:** Ziyaretçi, puanın ne anlama geldiğini, hangi kanıta dayandığını ve hangi sınırlara sahip olduğunu anlayabilir.

### Aşama 7 — Sınırlı pilot yayın ve kalite kontrol

- Önce küçük ve kontrollü bir futbolcu/rapor grubu ile test.
- Mobil kullanım ve farklı ekran boyutlarında kontrol.
- Hatalı veri, yetkisiz erişim, taslak sızıntısı ve rapor sürümleme kontrolleri.
- Video bağlantılarının ve kaynak bilgilerinin düzenli doğrulanması.
- Gizlilik, izinler, çocukların korunması ve içerik hakları için yayın öncesi uygun uzman/hukuki inceleme.

**Çıkış ölçütü:** Platform, yalnızca çalışıyor olmakla kalmaz; yanlış yönlendirici puan, izinsiz içerik ve gereksiz kişisel veri risklerini de yönetir.

## 4. Öncelik sırası ve karar kapıları

> *Tarihsel plan/kayıt (Kasım 2026). Güncel durum için §0.* Aşağıdaki "Bekliyor" durumları 10 Kasım tarihlidir.

| Öncelik | İş | Durum |
|---|---|---|
| 1 | Stoper pilot gözlem şablonunu oluştur | Tamamlandı — v1.0 hazır; maçta test edilmedi |
| 2 | Ücretsiz/resmî tam maç kaynak ağı ve erişim koşullarını belgele | Kaynak haritası v1.0 hazır; UEFA.tv tam maçı kullanıcı buldu |
| 3 | İlk maçta iş akışı pilotu yap | İlk yarı rehberi hazır; gerçek video gözlemi bekliyor |
| 4 | Çok maçlı değerlendirme ve iki değerlendirici kalibrasyonu | Bekliyor |
| 5 | Stoper rubriğini pilot bulgularıyla revize et | Bekliyor |
| 6 | Kalan altı pozisyon grubunun puanlama çıpalarını tamamla | Bekliyor |
| 7 | Veri modeli ve admin panelini genişlet | Bekliyor |
| 8 | Kamuya açık profil/rapor deneyimini tamamla | Bekliyor |
| 9 | Sınırlı pilot yayın ve güvenlik/kalite kontrolü | Bekliyor |

**Karar kuralı:** Aşama 1 ve 2'nin bulguları görülmeden kriter puanlarını veritabanına ve arayüze kalıcı biçimde sabitlemeyeceğiz. Böylece henüz test edilmemiş varsayımları yazılıma gömmemiş oluruz.

## 5. Şu anki somut sonraki adım

> *Tarihsel plan/kayıt (Kasım 2026). Güncel durum için §0.*

**Vel Scouting Stoper Pilot Gözlem Şablonu v1.0** hazırlandı: [şablonu aç](pilot/VEL_CENTRE_BACK_PILOT_OBSERVATION_TEMPLATE_v1.0.md). Tek bir platforma bağlı kalmamak için [Open Match Library Kaynak Haritası v1.0](video-sources/VEL_OPEN_MATCH_LIBRARY_SOURCE_MAP_v1.0.md) hazırlandı. FIFA+, Premier League Archive, Football Archive, TFF, UEFA.tv ve profesyonel Hudl Wyscout katmanları farklı işlevleriyle ayrıldı. Davinson Sánchez için [video kaynağı denetimi 01](pilot/VEL_DAVINSON_SANCHEZ_VIDEO_SOURCE_AUDIT_01.md) hazırlandı. Galatasaray 5–2 Juventus, UEFA.tv'de tam maç olarak listeleniyor, Sánchez ilk 11'deydi ve kullanıcı kaydı Türkiye'den bulduğunu doğruladı. Kesintisizlik, oyuncu dakika aralığı ve gözlem kalitesi pilot sırasında kaydedilecek. İlk yarı için resmî olay zaman çizelgesine ve gözlem sorularına dayalı [ilk yarı rehberi](pilot/CB-GS-JUV-20260217_FIRST_HALF_GUIDE.md) hazırlandı. Galatasaray 1–2 Villarreal için bulunan ücretsiz tam maç videosu ise Sánchez'in oynamaması nedeniyle pilot açısından elendi. Maçın resmî istatistikleri ve oyuncu katılım verileri için [veri notu 01](pilot/VEL_DAVINSON_SANCHEZ_MATCH_DATA_NOTE_01.md) hazırlandı. Bu not video gözlemi veya kriter puanlaması değildir; tam maç görüntüsünün görsel incelenmesi ayrı bir adımdır.

Bu yol haritası yaşayan bir belgedir. Her aşama tamamlandığında durum, kanıt ve alınan kararlar güncellenecektir.


---

## 6. Güncel ürün yönü — Özel Scouting Video Sistemi (10 Kasım 2026)

> *Tarihsel plan/kayıt (Kasım 2026). Güncel durum için §0.* Ürün kararı (video herkese açık değildir) geçerlidir; uygulama sırası tablosundaki durumlar eskidir.

Ürün kararı güncellendi: Vel Scouting bir maç izleme veya video yayın platformu olmayacaktır. Maç görüntüleri yalnızca yetkilendirilmiş scouting ekibinin değerlendirme çalışmaları için kullanılacaktır. Kamuya açık sitede video oynatıcı, özel video URL'si, ham gözlem veya özel kaynak notu bulunmayacaktır.

Bu kararın teknik ayrıntıları: [Özel Scouting Video ve Maç Kaynak Sistemi v1.0](architecture/VEL_PRIVATE_SCOUTING_VIDEO_ARCHITECTURE_v1.0.md).

### Güncel uygulama sırası

| Sıra | İş | Durum |
|---|---|---|
| 0 | Özel video kütüphanesi ürün kararını belgele | Tamamlandı — mimari v1.0 |
| 1 | Canlı Supabase şema, grants ve RLS denetimi | Tamamlandı — 10 Kasım 2026; 11/11 tabloda RLS doğrulandı ve izinler sıkılaştırıldı |
| 2 | Mevcut tablolarla yeni gereksinimler arasındaki farkı çıkar | Tamamlandı — canlı şemaya dayalı veri modeli fark analizi v1.0 |
| 3 | Eklemeli veri modeli migration'larını uygula ve RLS testlerini tamamla | Devam ediyor — şema ve staff-only RLS kuruldu; HTTP/API rol testleri bekliyor |
| 4 | Maç–oyuncu katılımı–video ilişkisini doğrula ve tamamla | Bekliyor |
| 5 | Zaman damgalı gözlem ve kriter değerlendirme akışını entegre et | Bekliyor |
| 6 | Özel rapor ile kamuya açık rapor yayımlama sınırını test et | Bekliyor |
| 7 | Ücretsiz/resmî kaynak keşif ağını genişlet ve doğrulama sürecini geliştir | Bekliyor |

### Uygulama kararları

- Mevcut GitHub Pages + Supabase altyapısı korunacak; ilk sürümde ücretli video hosting veya ücretli scout veri aboneliği alınmayacak.
- Maç videosu Vel Scouting sunucularına yüklenmeyecek; kaynak sağlayıcının resmî oynatıcısı kullanılacak.
- Mevcut `videos`, `matches`, `player_matches`, `observations` ve `user_roles` yapısı canlı projede incelendi. 10 Kasım 2026 güvenlik migration'ı ile mevcut 11 tablonun izinleri sıkılaştırıldı; RLS helper fonksiyonları `private` şemasına taşındı.
- `supabase_admin` rolüne ait varsayılan tablo izinleri henüz değiştirilemedi; bu rolün varsayılan izinleri üzerinde bağlı `postgres` oturumunun yetkisi yok. Yeni scouting tabloları şimdilik doğrulanan `postgres` SQL/migration yolu ile oluşturulmalı; her yeni tabloda RLS/grant kontrolü yapılmalı.
- Mevcut roller `admin` ve `editor` olarak korunacak. Yeni scout rolü, yetki modeli netleşmeden eklenmeyecek.
- Video ve maç kaynak kayıtları kamuya açık sayfalara veya herkese açık JavaScript/JSON dosyalarına taşınmayacak.
- Otomatik kaynak taraması, yalnızca ilgili sağlayıcının izin verdiği yöntemlerle yapılacak. İlk sürümde manuel/yardımlı keşif ve son kontrol tarihi yeterlidir.
- Ücretsiz sistem hedefi, üçüncü taraf arşivlerin ücretsiz veya sürekli erişilebilir olacağı garantisi değildir; her kaynak ve maç ayrı doğrulanacaktır.

### Bir sonraki somut iş

**Canlı Supabase güvenlik denetimi ve ilk sıkılaştırma tamamlandı.** 10 Kasım 2026'da 11 hedef tablonun tamamında RLS doğrulandı. Anonim ve authenticated rollerinden gereksiz bakım/DDL izinleri kaldırıldı; güvenlik helper fonksiyonları `private` şemasına taşındı; `set_updated_at()` search_path sabitlendi. Migration: `supabase/migrations/20261110172515_tighten_vel_rls_function_privileges.sql`. Güncel denetim dosyası [SQL denetim dosyası](supabase/VEL_READ_ONLY_SECURITY_AUDIT_v1.0.sql), kullanım ve sonuç rehberi [rehber](supabase/VEL_SUPABASE_SECURITY_AUDIT_GUIDE_v1.0.md).

**Veri modeli fark analizi tamamlandı:** [Canlı Veri Modeli Fark Analizi v1.0](architecture/VEL_SCOUTING_DATA_MODEL_GAP_ANALYSIS_v1.0.md) canlı şemaya göre eksikleri ve hedef yapıyı tanımlıyor.

**İlk eklemeli veri modeli migration'ı uygulandı:** `20261110174605_create_vel_scouting_sessions_and_rubrics`. Sekiz yeni özel tablo oluşturuldu; mevcut gözlem tablosuna geriye uyumlu alanlar eklendi; stoper rubriğinin beş kategorisi ve 37 kriteri 1–10 puan çıpalarıyla `pilot` durumunda aktarıldı. Kriter ağırlıkları %100'e ulaşıyor ve bütün çıpa setleri eksiksiz. [Migration dosyası](supabase/migrations/20261110174605_create_vel_scouting_sessions_and_rubrics.sql).

**Kalan güvenlik kapısı:** `supabase_admin` rolünün yeni tablolar için varsayılan izinleri, bağlı `postgres` oturumunun yetkisi olmadığı için değiştirilemedi. Yeni tabloları şimdilik doğrulanan `postgres` SQL/migration yolu ile oluşturacağız ve her yeni tabloda RLS/grant kontrolü yapacağız. SQL rol/JWT simülasyonları anon engelini, personel olmayan kullanıcının reddini ve admin erişimini doğruladı; gerçek HTTP/Data API uçtan uca testi henüz çalıştırılamadı. Supabase'in sızdırılmış parola kontrolü resmî belgede Pro ve üzeri plan özelliği olarak listeleniyor; Free planda bu uyarı plan sınırlaması olarak izlenecek, yükseltme önerilmiyor.

**Sıradaki iş:** Admin paneline salt-okunur gerçek Data API erişim testi eklendi. GitHub Pages dağıtımı sonrasında yetkili hesapla çalıştırılmalı; anonim public/private erişim ve mevcut staff erişimi tarayıcıdan doğrulanmalı. Ayrı personel olmayan Auth hesabı olmadığı için bu kullanıcı senaryosu daha sonra test edilmeli. Sonrasında özel admin panelinde maç, kaynak ve değerlendirme oturumu ekranları geliştirilecek. Bu kontroller geçmeden video kaynak UI'si veya kamuya açık özel veri bağlantısı yayımlamayacağız.


---

## 7. Continuation audit — 11 November 2026

### Confirmed live database access posture

A read-only audit of the live Supabase project confirmed:
- All 19 public tables have RLS enabled.
- Anonymous table-level SELECT is granted only for `players`, `clubs`, and `scout_reports`; their policies expose published player profiles, clubs linked to published players, and published reports belonging to published players.
- The remaining 16 tables do not grant anonymous SELECT. The `private` schema does not grant USAGE to `anon`.
- `private.is_vel_staff()` and `private.is_vel_admin()` are SECURITY DEFINER helpers with an empty search_path and EXECUTE granted only to `authenticated` (plus the database owner). They derive authorization from `auth.uid()` and `public.user_roles`.
- `create_scout_report_bundle()` and `create_multi_match_scout_report_bundle()` are SECURITY INVOKER functions with an empty search_path; EXECUTE is granted to `authenticated`, not `anon`.

These are SQL/catalog-level checks. They do not replace a browser Data API test with real anonymous, staff, and non-staff sessions.

### Admin browser diagnostics expanded

On 11 November 2026, `admin.html` was updated so its read-only anonymous-access diagnostic checks all 16 private tables, rather than the previous subset of 10. The change was committed to `main`:
- Commit: `6b8ba3a11602e4f6e1125d37cf4751897063ade0`
- The updated file was fetched again from GitHub and the 16-table list was verified.

**Still pending:** run the diagnostic from the deployed GitHub Pages admin panel using an authorized staff account. A separate authenticated non-staff account is also needed to verify the staff-only RLS boundary through the actual Data API. The assistant has not accessed the user's browser session and has not run these interactive checks.

### Migration source-tracking gap — resolved 12 November 2026

The six SQL files missing from `main` were recovered under their original applied versions and names:
- `20261111085851_create_atomic_scout_report_bundle.sql`
- `20261111104333_create_multi_match_scout_report_rpc.sql`
- `20261111105655_use_existing_secure_scout_report_bundle.sql`
- `20261111105858_fix_report_bundle_uuid_aggregate.sql`
- `20261111110233_add_multi_match_report_guard.sql`
- `20261111110636_enforce_multi_match_rubric_methodology.sql`

The first two were reconstructed from the original SQL statements retained by the live database's `pg_stat_statements`; the remaining four were recovered from the corresponding development branch files. The resulting `main` tree now tracks all eight historical migrations, and their live function state was checked:
- `create_scout_report_bundle()` is SECURITY INVOKER, uses an empty search_path, and contains the UUID aggregation fix.
- `create_multi_match_scout_report_bundle()` is SECURITY INVOKER, uses an empty search_path, and checks that the supplied methodology matches the selected rubric.
- The retired temporary `create_multi_match_scout_report()` function is absent.

The new ninth migration, `20261112092105_create_video_source_registry_and_rights_assessments.sql`, is also present in `main` and applied remotely. The live migration ledger reports all nine versions. A clean local `supabase db reset` / replay was not run because the Supabase CLI is not installed in this runtime; that separate reproducibility check remains open.

Recovery detail: [Source Registry and Rights Standard](video-sources/VEL_SOURCE_REGISTRY_AND_RIGHTS_STANDARD_v1.0.md).

### Admin report workflow integration

The admin report workflow was updated on 11 November 2026 and now uses the existing secure report-bundle RPCs instead of inserting into `scout_reports` and `report_versions` separately:
- One-match / same-match session bundles call `create_scout_report_bundle()`.
- Multi-match bundles call `create_multi_match_scout_report_bundle()`; the UI and database both enforce the completed/locked session requirement and the multi-match minimum.
- Methodology version is read from the selected `rubric_versions` row; the hardcoded `0.8` value was removed.
- The report snapshot captures the selected player, rubric, session/match context, criterion scores, timestamped observations, and linked video-source metadata.
- Evidence grade and general rating are calculated server-side; they are no longer manually entered in the report form.

Static verification passed: the fetched module script compiles, duplicate HTML IDs were not found, and the old direct inserts are absent. A real RPC write was intentionally not run because the live database currently contains zero scouting sessions. Multi-match report creation remains blocked until the admin workflow can move sessions through a reviewed completion lifecycle.

### Latest advisor findings

- Security: leaked-password protection is disabled; this remains a plan limitation already documented for the current Free tier.
- Performance: 23 foreign keys are reported without covering indexes; four tables have multiple permissive SELECT policies; 12 indexes are currently unused. Review these against actual query patterns before making index or policy changes.
- Health: no advisor findings were returned in this check.

No database rows or schema objects were changed during this continuation audit. The only code change was the read-only admin diagnostic coverage update described above.


---

## 8. Report workflow integration — 11 November 2026

### Recovery baseline

A live-state recovery snapshot was added at `supabase/recovery/VEL_REPORT_BUNDLE_FUNCTIONS_LIVE_SNAPSHOT_20261111.sql`.
- Commit: `fd7f9f6182922c8d00f0ac1dd0342f34d90e0e4f`
- Contains the two live report RPC definitions and their observed authenticated-only EXECUTE ACLs.
- This is a recovery baseline only. It does not reconstruct the six missing historical migrations and must not be applied to the current production database as a new migration.

### Admin report RPC integration

`admin.html` now creates reports through the atomic database functions rather than client-side table inserts.
- Commit: `ce9a6c6dc4c9c1ff2aed0eb099c73e57e1f3e56c`
- Verified GitHub file SHA: `396dce414aa8a2d58f2662c685eecc73023f0686`
- The browser code was fetched back from GitHub, its module script passed JavaScript syntax compilation, and the report handler was checked for both RPC paths.
- No Supabase schema or data rows were changed during this implementation.

### Report validation boundary

The live database currently has zero rows in `scouting_sessions`. The report RPC has therefore not yet been exercised with a real player/session/sample. The single-match function requires at least one saved criterion score and enforces player/rubric consistency. The multi-match function additionally requires at least two distinct matches and every selected session to be `completed` or `locked`.

The admin panel now provides explicit staff transitions: `draft → in_review → completed → locked`, with a completed-session reopen path. Moving to review requires a saved status for every rubric criterion. Completing a session requires at least one scored criterion, a reason for every N/E and N/A entry, a time-coded observation for each numerically scored criterion, and the existing stricter rationale plus two-observation rule for 9–10. In the admin panel, completed and locked sessions are read-only for scores, observations, and new video links; completed sessions can be reopened deliberately. The controls use the existing staff-only RLS policy and do not require a database schema change.

**Security boundary:** this is currently an admin-UI workflow guard, not database-enforced immutability. The current staff RLS policies still permit authenticated staff to write through the Data API directly. A database-level lock guard for scores, observations, and session-video links is still required, but it must be introduced as a reviewed migration after the six missing historical migration files are reconciled.



The session lifecycle implementation was committed to `admin.html` on 11 November 2026:
- Lifecycle controls: `c9a76168f1c85ec1ed670b2db8d7a7bc2f165afa`
- Rubric-load order hardening: `be9f9896b763298fb47f1c684cb46389f0c3c8f1`
- Transition-result verification and UI/database lock-scope clarification: `dbc1e4232cd20ced72464fcb04a4391cf090c496`
- Latest verified admin file SHA: `b6e550b5e61c50c0ef53b35ec5592b116a1f583e`
- The module script passed JavaScript syntax compilation; static markup has no duplicate IDs; report direct-insert calls are absent.
- Actual browser interaction and RPC writes remain untested because there are currently zero scouting-session rows.

### Immediate next steps

1. Create the first genuine pilot scouting session and complete its criterion scoring and time-coded evidence.
2. Test the session review/completion gates in the authenticated admin browser, including missing scores, missing N/E/N/A reasons, and missing time-coded evidence.
3. Test the one-match report RPC with the completed pilot session; inspect the report result and frozen snapshot.
4. Reconcile the six missing historical migration files before any new database-level lock enforcement DDL.
5. Test the multi-match RPC only after at least two distinct completed pilot sessions exist.


---

## 9. Match registry completion — 11 November 2026

### Competition and season metadata added to the admin workflow

The existing database already contained competitions and seasons tables, but the admin panel's match form did not expose or save those relationships. This has now been completed in the UI:
- Added staff-only competition and season registration forms.
- Added optional competition and season selectors to match creation.
- Match reads now include both foreign keys; match labels show the linked competition and season.
- Report snapshots now preserve competition/season IDs and their names as match context.
- Existing database tables and staff RLS policies are reused; no schema migration, grants, policies, or production data rows were changed.

**GitHub:**
- Admin change commit: a635b8681488dfbffb4f3b3c61307e020ff2acdd
- Updated admin.html blob SHA: 43c248e71f55c333759da7ef5a9b7ff2a8f72bd6
- Pilot setup checklist commit: 4b1ea4376b75229c4d18a7c768926e19cb9539ba
- New guide: [Davinson Sánchez Pilot Setup Checklist v1.0](pilot/VEL_DAVINSON_SANCHEZ_PILOT_SETUP_CHECKLIST_v1.0.md)

### Verification

- The updated admin file was fetched back from GitHub.
- The JavaScript module passed a syntax compilation check.
- Static HTML IDs were checked; no duplicate static IDs were found.
- The live database RLS policies for both catalog tables were inspected and require authenticated staff through private.is_vel_staff().
- No browser interaction against the deployed GitHub Pages admin panel has been performed in this step.
- No real competition, season, match, player-match, video, or scouting-session records have been inserted. The live pilot tables remain empty until an authorized staff member completes the setup.

### Next concrete action

Use the updated admin panel to check for existing Galatasaray/Juventus club records and Davinson Sánchez's player record (avoid duplicates), then register the competition, season, match, player participation, UEFA.tv source, and access verification. Create the draft scouting session and link its video. Only after those records exist can the real viewing and time-coded observation pilot begin.

**Important:** A code commit does not prove that GitHub Pages has deployed the updated page. Confirm the deployed admin page contains the new competition and season forms before entering pilot data.


---

## 10. Davinson pilot precheck — 11 November 2026

### Existing records checked (read-only)

A live Supabase read-only precheck identified:
- Existing player record: Davinson Sánchez Mina, main position CB, profile status draft. Reuse this record; do not create a duplicate.
- Existing club record: Galatasaray. Reuse it.
- Missing: Juventus club, UEFA Champions League competition, 2025/26 season, pilot match, player-match participation, video record, video access check, and scouting session.
- No rows currently exist in the pilot's match, player-match, video, observation, or scouting-session tables.

New audit file: [Davinson Sánchez Pilot Precheck 01](pilot/VEL_DAVINSON_SANCHEZ_PILOT_PRECHECK_01.md).

### Deployment verification limitation

The latest admin source exists on GitHub main and includes the competition/season forms. However, the live GitHub Pages admin route could not be verified in this audit environment. Do not treat a GitHub source commit as proof that the Pages deployment is active or current.

Expected standard Pages route:
- https://imvel7.github.io/vel-scouting/admin.html

This is an expected route based on the repository owner/name and standard GitHub Pages convention, not a confirmed live deployment.

### Next gate

The user should open the expected admin route in their browser and confirm that:
1. The admin page loads and the existing authorized staff account can sign in.
2. The competition and season registration forms are visible.

Do not ask the user to share credentials, session cookies, or access tokens. Once the deployed panel is confirmed, add only missing records in the order documented in the pilot precheck. The existing Davinson and Galatasaray records must be reused.


---

## 11. Competition/season form mobile overflow fix — 11 November 2026

The user supplied mobile screenshots showing that the new competition/season registration form fields extended beyond their containing panel, while the existing match form remained correctly constrained.

### Fix applied

- Changed the competition/season form wrapper to a dedicated single-column `registry-layout`.
- Constrained the inner forms, nested grids, grid children, fields and inputs/selects/textareas to the available width.
- Kept the competition and season forms stacked on narrow and wider screens to avoid nested-grid width overflow.
- No data schema, RLS policy, privileges, or production rows were changed.

**GitHub commit:** 8d39cebbcbab247f153cad97b150111f18964d67  
**Updated admin.html blob SHA:** 3c43eb3e4bf2422694b5097b9b86d5dd3c9da639

### Verification

- Fetched the updated admin.html back from GitHub.
- Confirmed the dedicated registry layout and width constraints are present.
- JavaScript module syntax check passed.
- Static HTML duplicate-ID check passed.
- The live Pages deployment was not independently verified in this step; the user should refresh the admin page after GitHub Pages publishes the commit and confirm the form fields stay inside the panel.


---

## 12. Davinson pilot database setup completed — 11 November 2026

### Live records created and verified

The following records are now linked in the live Supabase database:
- Juventus club (Italy).
- UEFA Champions League competition (Europe / club competition).
- 2025/26 season. Start/end dates intentionally left null rather than guessed.
- Galatasaray 5–2 Juventus match, 17 February 2026, 20:45 Istanbul time (18:45 CET), completed, Senior.
- Existing Davinson Sánchez Mina player record linked to the existing Galatasaray club and pilot match; position CB, 90 minutes.
- UEFA.tv Re-Runs source record linked to the match, recorded as full match, listed duration 01:43:05 (stored as rounded 103 minutes), link-only rights status.
- User-reported Türkiye access from 10 November 2026 logged as a TR access check. Account requirement and price are explicitly unknown; playback continuity and quality still require review.
- Draft scouting session created with rubric CB-METH-0.8-ANCHORS-1.0, and the UEFA.tv source linked as its primary video.

### Verification

A read-only join across matches, clubs, competitions, seasons, player_matches, videos, video_access_checks, scouting_sessions, rubric_versions and scouting_session_videos confirmed the relationships and expected values.

The draft session currently has:
- 0 saved criterion scores.
- 0 timestamped observations.
- No scouting report.

The video has not been reviewed by the assistant or evaluated. No performance score, permanent role judgement, potential assessment or transfer recommendation has been generated.

New execution record: [Davinson Sánchez Pilot Execution Log 01](pilot/VEL_DAVINSON_SANCHEZ_PILOT_EXECUTION_LOG_01.md).

### Next action — assistant-led real viewing pilot

The Vel Scout analysis assistant owns the full review workflow: source accessibility checks, video viewing, timecode extraction, observations, criterion mapping, scoring and evidence-based report drafting. The user is not asked to watch the match, supply timestamps, complete observation tables or rate the player. The current UEFA.tv source requires sign-in and is not playable through the assistant's available access in this environment. Until an assistant-accessible video stream is available, no observations or scores may be fabricated. The next action is to locate a lawful full-match source that the assistant can actually inspect; if none can be accessed, report the limitation clearly rather than shifting scouting work to the user.


---

## 13. Davinson pilot — full-match first viewing guide added

The full-match first viewing guide is now available:
- [Davinson Sánchez — Full Match First Viewing Guide](pilot/CB-GS-JUV-20260217_FULL_MATCH_FIRST_VIEWING_GUIDE.md)

The guide structures the first viewing into:
1. 0'–33': initial shape and first-half score changes.
2. 34'–45'+3:34: Juventus change and end of first half.
3. 46'–66': second-half play before the dismissal.
4. 67'–90'+2:07: play after Juventus went down to ten players.

It includes the official match-event waypoints, but explicitly treats them only as navigation cues — not individual scouting evidence. It also separates the match clock from the video player's elapsed time, adds a video-quality/continuity checklist, and preserves a no-scoring rule for the first viewing.

### Official catalogue check

The UEFA.tv Re-Runs catalogue currently lists “Match Re-Run: Galatasaray 5-2 Juventus” at 01:43:05 and indicates sign-in is required to watch. This confirms the catalogue listing, not current playback continuity or the user's account access.

### Next action — assistant-owned analysis, access gate still open

The Vel Scout analysis assistant is responsible for the complete review: finding a lawful source it can actually inspect, watching the footage, extracting video timestamps, recording player behaviours, mapping criteria, scoring and drafting the report. The user is not the analyst and must not be asked to watch the match or supply timestamps/observations.

The UEFA.tv catalogue listing is confirmed, but its player requires sign-in and the assistant's current tools do not expose that stream. An official TRT Spor page titled “Maçın Tamamı” was found, but the retrieved page text does not expose a playable video stream, so full-match playback is unverified. Prime Video lists a “Full Match Replay” for the same fixture, but free access and assistant playback are not verified. These are leads only, not analysis evidence.

Until an assistant-accessible, lawful full-match video is available, the scouting session remains draft with zero observations and zero scores. Do not shift the viewing or analysis task to the user, and do not infer individual behaviour from event lists, match statistics, or text reports.


---

## 14. Davinson pilot — alternate official source indexed, playback still unverified

### TRT Spor official full-match page added as secondary source

Search identified an official TRT Spor page titled “Maçın Tamamı | Galatasaray - Juventus: 5-2 Şampiyonlar Ligi Son 16 Play-off Turu” (published 17 February 2026; last updated 21 February 2026). The page text retrieved in this audit does not expose the video player or a playable stream, so actual playback, runtime, completeness, and image quality remain unverified.

The link was added to the existing draft scouting session as a **secondary** source:
- Source: TRT Spor — Maçın Tamamı
- Video type field: full_match (based on the publisher page title; not yet playback-verified)
- Access status: unknown
- Rights status: link_only
- Duration: not set
- Last checked: not set
- Session link: secondary (is_primary=false)

The UEFA.tv Re-Runs listing remains the primary source, but its watch player requires sign-in and the assistant's current tools do not expose its stream. Prime Video and Apple TV list full-match replay entries, but free availability and assistant playback could not be verified. Third-party replay copies and unofficial hosts were not accepted as scouting sources.

### Verification

- Supabase join confirmed the TRT video row is attached to the pilot draft session as a non-primary source.
- Access status remains unknown; no Turkey access check was fabricated.
- Pilot session remains draft.
- Saved scores: 0.
- Time-coded observations: 0.

Research record: [Davinson Sánchez Video Source Research 02](pilot/VEL_DAVINSON_SANCHEZ_VIDEO_SOURCE_RESEARCH_02.md).

### Next action — source access, not user observation

The Vel Scout analysis assistant must continue seeking a lawful source whose video stream it can actually inspect. The user is not asked to watch, timestamp, or evaluate the match. If no such video access exists in the current environment, keep the session draft and report the technical limitation rather than fabricating observations.


---

## 15. Maç Keşif Ağı — kaynak kataloğu ve kullanım hakları (12 Kasım 2026)

**İlk veri katmanı ve admin paneli entegre edildi.** İşletim standardı: [Kaynak Kataloğu ve Video Kullanım Hakları Standardı v1.0](video-sources/VEL_SOURCE_REGISTRY_AND_RIGHTS_STANDARD_v1.0.md).

### Canlı veri modeli

Kaynak sağlayıcı, tekil video, izleme erişimi ve kullanım hakları birbirinden ayrılmıştır:

1. `video_sources`: tekrar kullanılabilir kaynak sağlayıcı ve keşif indeksi kataloğu.
2. `videos.video_source_id`: belirli maç videosunu katalogdaki sağlayıcıya bağlayan nullable FK. Eski `source_name` alanı geriye uyumluluk için korunur.
3. `video_access_checks`: ülke, hesap, fiyat ve görüntü tamlığı bazında izleme erişim geçmişi; mevcut tablo korunmuştur.
4. `video_rights_assessments`: manuel scouting, otomatik analiz, ticari kullanım, indirme/depolama, klip çıkarma ve dağıtım için altı ayrı kullanım hakkı geçmişi.

**Değişmez kural:** Her hak türü yeni videoda `unknown` başlar. Bir kaynağın ücretsiz izlenebilmesi veya bağlantısının kayıtlı olması AI işleme, ticari kullanım, indirme ya da yeniden yayımlama izni değildir.

### Seed edilen kaynak adayları

Canlı katalogda sekiz aday var:
- FIFA+
- UEFA.tv Re-Runs
- Premier League Archive
- TFF resmî YouTube
- Football Archive (video barındırıcısı değil, keşif indeksi)
- Hudl Wyscout (lisanslı profesyonel sağlayıcı)
- SoccerNet (araştırma veri seti)
- Metrica Sports Sample Data (anonim örnek takip/olay verisi)

Hepsi `candidate` durumunda. Henüz hiçbir kaynak genel olarak AI veya ticari kullanım için onaylanmadı. StatsBomb Open Data video sağlayıcısı olmadığı, seçili maçlar için olay verisi sunduğu için video kaynakları listesine eklenmedi.

### Resmî kullanım koşulları taraması — 12 Kasım 2026

Altı kaynak için resmî kullanım koşulu URL'si ve son kontrol tarihi Supabase kataloğuna yazıldı: FIFA+, UEFA.tv, Premier League Archive, YouTube (TFF kanalı), Hudl Wyscout ve SoccerNet. Metrica örnek veri deposunda ve Football Archive indeksinde doğrulanmış bir lisans/koşul sayfası bulunmadığı için ilgili alanlar boş bırakıldı.

Öne çıkan sınırlamalar:
- FIFA+ ve UEFA.tv koşulları özel/ticari olmayan izleme ile sınırlı; UEFA ayrıca video içeriğinin çıkarılması, kopyalanması ve dağıtılmasına kısıt koyuyor.
- Premier League koşulları, içerikten veritabanı oluşturma ve ticari yeniden kullanım için önceden yazılı onay istiyor.
- YouTube koşulları indirme/kopyalama ve otomatik erişimi açıkça izin verilen veya yazılı izin/lawful exception kapsamı dışında kısıtlıyor. 18 yaş altındaki hesap kullanımı için ebeveyn/yasal vasi izni şartı bulunuyor.
- Hudl Wyscout koşulları, otomatik/AI araçlarıyla hizmetten veri toplama/çıkarma ve Hudl içeriğiyle AI modeli geliştirmeyi açıkça izin veya yazılı onay olmadan kısıtlıyor.
- SoccerNet, korumalı videolar için NDA istiyor ve veri setini ticari olmayan araştırma amaçlı tanımlıyor; bu nedenle ticari Vel Scout video kaynağı sayılmıyor.
- Metrica örnek deposu anonim ve senkronize örnek veri sunuyor; README'de açık bir lisans metni belirtilmediğinden kullanım hakkı unknown kalıyor.

Kaynak bazında ayrıntı: [Resmî kullanım koşulları kontrolü](video-sources/VEL_SOURCE_REGISTRY_AND_RIGHTS_STANDARD_v1.0.md#31-resmî-kullanım-koşulları-kontrolü--12-kasım-2026).

### Canlı uygulama ve doğrulama

Migration: `20261112092105_create_video_source_registry_and_rights_assessments`.

- `video_sources` tablosunda 8 aday kaynak bulunuyor.
- Canlı sistemdeki 2 video kaydı korunuyor.
- Bu videolar için 6'şar olmak üzere toplam 12 kullanım hakkı kaydı oluşturuldu; tamamı `unknown`.
- Eski video kaynak adları doğrulanmış eşleşme olmadığı için otomatik biçimde `video_source_id` alanına bağlanmadı.
- Yeni video eklendiğinde altı bilinmeyen hak kaydı oluşturan tetikleyici kuruldu ve gerçek authenticated staff rolü altında transaction/rollback testiyle doğrulandı.
- Her iki yeni tabloda RLS etkin; anon SELECT ayrıcalığı yok.
- Kaynak kataloğu staff-only CRUD; hak geçmişi staff-only SELECT + INSERT. Hak kararları UPDATE/DELETE ile değiştirilemez; yeni kayıt eklenir.
- Security advisor'da bu migration kaynaklı yeni bir security linti görülmedi. Mevcut leaked-password protection uyarısı ayrı ve daha önce belgelenmiş plan/ayar konusu olarak duruyor. Performance advisor'daki 23 unindexed FK uyarısı mevcut genel şemanın bulgusudur; yeni kaynak/hak FK'ları için gerekli indeksler migration'da eklendi.

### Admin paneli

`admin.html` güncellendi:
- Kaynak kataloğu listeleme ve yeni sağlayıcı/indeks ekleme.
- Katalogdan sağlayıcı seçip videoya bağlama.
- Video başına altı kullanım hakkı özetini görme.
- Kanıt URL'si/notu, kullanım türü, karar durumu, dayanak ve bölge kapsamıyla yeni hak değerlendirmesi ekleme.
- Hak geçmişinin append-only listelenmesi.
- Anonim güvenlik tanılamasına `video_sources` ve `video_rights_assessments` eklendi; staff için bu tablolara Data API read kontrolü de eklendi.

Admin JS modülünün sözdizimi kontrolü geçti. **GitHub Pages dağıtımı ve gerçek tarayıcı/Data API kontrolü bu ortamda doğrulanmadı.** Admin panelindeki “Güvenlik testlerini çalıştır” kontrolü deploy sonrasında personel hesabıyla çalıştırılmalıdır; ayrıca authenticated non-staff hesabı için gerçek RLS sınır testi henüz yoktur.

### Durum

| İş | Durum |
|---|---|
| Kaynak katalog ve video hakkı standardı | Tamamlandı |
| 9 kaynak adayının kataloglanması | Tamamlandı — hepsi candidate |
| Kullanım hakları tablosu, trigger ve backfill | Tamamlandı — 12 mevcut hak satırı |
| RLS / grants / rollback trigger testi | SQL düzeyinde tamamlandı |
| Eksik 6 tarihsel migration'ın geri yüklenmesi | Tamamlandı — main dalında |
| Yeni migration SQL dosyasının repo ile eşleştirilmesi | Tamamlandı |
| Admin katalog ve hak geçmişi UI'si | Kod tamamlandı; canlı deploy/API testi bekliyor |
| Anonim browser ve staff Data API testi | Bekliyor |
| Authenticated non-staff RLS testi | Test hesabı olmadığı için bekliyor |
| Gerçek izinli maç videosu ile CV prototipi | Sonraki aşama |

Bu aşamada Davinson Sánchez pilotu, scouting oturumu, gözlem ve kriter puanları değiştirilmedi.


---

## 16. Kaynak kataloğu — ilk canlı veri bağlantısı ve kanıt kuralı (12 Kasım 2026)

Migration `20261112110547_link_existing_match_videos_and_require_rights_evidence` canlı Supabase'e uygulandı ve aynı SQL dosyası bu sürüm numarasıyla `main` dalına eklendi.

### Yapılanlar

- Kaynak kataloğu 9 adaya ulaştı (ilk 8 sağlayıcı/indeks + TRT Spor). Pilotun TRT Spor maç sayfası aday olarak eklendi; gerçek oynatım, tamlık ve süre doğrulanmış kabul edilmiyor.
- Mevcut UEFA.tv Re-Runs video kaydı, yalnızca kaynak adı ve URL birebir eşleştiği için `uefa-tv-reruns` sağlayıcısına bağlandı.
- TRT Spor video kaydı, birebir kaynak adı ve URL eşleşmesiyle `trt-spor` kaynağına bağlandı.
- Hiçbir video dosyası indirilmedi veya taşınmadı; yalnızca kaynak kataloğu ilişkisi kuruldu.
- `video_rights_assessments` tablosuna veritabanı seviyesinde kontrol eklendi: `granted` kararı için bilinen dayanak ve kanıt URL'si veya açıklaması zorunlu.
- Önceden kaydedilmiş hak geçmişi değiştirilmedi; iki pilot video için altı kullanım türünün tamamı `unknown` olarak kaldı (12 hak kaydı). Her iki pilot video da artık katalogdaki sağlayıcısına bağlı; kaynaksız video sayısı 0.

### Güvenlik doğrulaması

- `anon` rolünün `video_sources` ve `video_rights_assessments` tablolarında SELECT yetkisi yok.
- `authenticated` rolü kaynak kataloğunu okuyup yönetebilir.
- Hak değerlendirmelerinde `authenticated` yalnızca SELECT/INSERT yetkisine sahip; UPDATE/DELETE kapalı.
- Yeni `granted` kanıt kısıtı canlı katalogda doğrulanmış.
- Security Advisor'da bu değişiklikten kaynaklanan yeni bulgu görünmedi. Mevcut tek güvenlik uyarısı, projedeki sızdırılmış parola korumasının kapalı olmasıdır; bu, Free plan sınırlaması olarak daha önce not edilmiştir.
- Performance Advisor'daki 23 indeks uyarısı mevcut diğer ilişkilerle ilgilidir; bu migration yeni bir foreign-key indeks uyarısı eklemedi.

### Hâlâ bekleyenler

- Yönetim panelinin GitHub Pages üzerinde yayınlanmış sürümünde gerçek personel hesabıyla Data API testi.
- Ayrı personel olmayan Auth hesabıyla RLS sınırının uçtan uca testi.
- Kaynakların her maç için Türkiye erişimi, tamlık ve kullanım haklarının ayrı doğrulanması.
- Kullanım hakları ve kaynak adayları için yetkili personel inceleme süreci.

Bu aşamada Davinson Sánchez pilotunda hiçbir gözlem veya puan oluşturulmadı. Mevcut iki video kaydının kullanım hakları altı kategoride de `unknown` durumundadır.

---

## 17. Kaynak inceleme iş akışı ve legacy hak alanı düzeltmesi (12 Kasım 2026)

admin.html güncellendi:
- Mevcut kaynak kataloğu kaydı seçilip kullanım koşulları URL'si, resmîlik durumu, keşif yöntemi, kapsam notları ve inceleme durumu güncellenebiliyor.
- Bir kaynağı reviewed yapmak için kullanım koşullarının gerçekten incelendiğini işaretlemek zorunlu.
- Bu işaretleme yapıldığında terms_last_checked_at otomatik kaydediliyor.
- İnceleme formu, kaynak kaydını değiştirse de tek başına video kullanım hakkı tanımlamıyor.
- Yeni video kayıtlarında eski genel rights_status alanı salt okunur link_only olarak tutuluyor. Böylece altı ayrı kullanım hakkı unknown iken yanlışlıkla genel permission_granted seçilmesi engelleniyor.

### Canlı doğrulama

- Migration defterinde 10 kayıt var; ilk sekiz tarihsel migration dosyasının tamamı artık main dalında mevcut.
- Kaynak kataloğunda 9 aday kayıt var; hiçbiri otomatik olarak reviewed sayılmıyor.
- İki mevcut pilot videosunun ikisi de doğru kaynağa bağlanmış; kaynaksız video sayısı 0.
- 12 hak geçmişi satırı var: iki video için altı kullanım hakkının tamamı unknown.
- RLS testinde sahte personel olmayan authenticated kimliğiyle hem video_sources hem video_rights_assessments görünürlüğü 0 satır döndürdü.
- anon rolünün iki tabloda da SELECT yetkisi yok.
- authenticated rolünde hak geçmişi için SELECT/INSERT var; UPDATE/DELETE yok. Kaynak kataloğu yönetimi personel RLS politikasıyla sınırlandırılmış.
- Security Advisor'da bu iki tablo/migration kaynaklı yeni güvenlik uyarısı yok. Projedeki tek security uyarısı leaked-password protection ayarının kapalı olması.
- Performance Advisor'da 23 unindexed FK, 6 unused index ve mevcut diğer tablolarda 4 multiple-permissive-policy bildirimi var. Bunlar kaynak kataloğu tablolarından kaynaklanan yeni güvenlik açığı değil; genel performans/şema bakım backlog'udur.

### Bekleyen doğrulamalar

- admin.html güncellemesinin GitHub Pages'e dağıtıldığını ve gerçek personel tarayıcısında çalıştığını bu ortamda doğrulayamadık.
- Ayrı bir authenticated non-staff test hesabıyla gerçek istemci/API RLS testi henüz yapılmadı; SQL rol/claim simülasyonu 0 satır döndürdü.
- Kaynakların koşulları ve maç bazında kullanım izinleri yetkili incelemeden geçmedi.
- Davinson pilotunda gözlem/puan oluşturulmadı; iki videonun tüm kullanım hakları unknown kaldı.

---

## 18. İlk kaynak koşulları incelemesi ve video hak geçmişi (12 Kasım 2026)

Kaynak kataloğunda beş sağlayıcı için resmî koşul sayfası incelendi ve kaynak kaydına işlendi:
- UEFA.tv — https://www.uefa.com/uefatvtermsconditions/
- Premier League — https://www.premierleague.com/en/terms-and-conditions
- TRT Spor — https://www.trtspor.com.tr/kullanim-sartlari
- Hudl Wyscout — https://www.wyscout.hudl.com/terms
- SoccerNet — https://www.soccer-net.org/faq

Bu beş kaynağın review_status değeri reviewed ve terms_last_checked_at alanı kaydedildi. Bu, yalnızca kaynak/koşul sayfasının incelendiği anlamına gelir; Vel Scout'a kullanım lisansı verilmiş anlamına gelmez.

### Pilot videolarına işlenen kısıtlar

UEFA.tv ve TRT Spor kaynaklarına bağlı iki pilot video için, ilgili sağlayıcı koşullarında açıkça kısıtlanan kullanım türlerine kanıtlı kayıt eklendi:
- commercial_use: prohibited
- download_storage: prohibited
- clip_extraction: prohibited
- redistribution: prohibited

Her kayıt provider_terms dayanağı ve ilgili resmî koşul URL'siyle eklendi. Mevcut eski unknown kayıtlar silinmedi veya güncellenmedi; yeni değerlendirmeler append-only geçmişe eklendi. Böylece toplam 20 kayıt var: 8 açık kısıt kaydı ve 12 önceki unknown kaydı. En güncel değerlendirme esas alındığında her pilot video için dört kullanım türü prohibited, manual_scouting ve automated_analysis ise unknown durumunda.

**Önemli sınır:** UEFA.tv koşulları özel/ev içi ve ticari olmayan görüntülemeyle sınırlı; kopyalama/çıkarma/dağıtma ve ticari kullanımı yasaklıyor. TRT Spor koşulları içerik haklarını TRT'de tutuyor ve izinsiz kopyalama, taşıma, yeniden yayımlama, arşivleme ve ticari kullanımı kısıtlıyor. Bu nedenle otomatik analiz veya Vel Scout içinde ticari değerlendirme izni varsayılmadı. Nihai hukuki yorum ve özel lisans gereksinimi hak sahibiyle yazılı olarak doğrulanmalı.

Premier League koşulları kişisel/özel kullanım için sınırlı indirme imkânı tanırken ticari kullanım, yeniden kullanım/dağıtım ve içerikten veri tabanı oluşturmayı önceden yazılı onaya bağlıyor. SoccerNet FAQ araştırma kullanımına izin verirken veri setinin ticari amaçlı olmadığını ve videoların liglere ait telif içerikleri olduğunu açıkça belirtiyor. Hudl Wyscout koşulları ve ürün açıklaması profesyonel amaçlı lisanslı içerik modelini anlatıyor; Vel Scout'un dış sistemde otomatik işleme hakkı ayrıca sözleşmeyle doğrulanmalı.

### Kaynaklar

- UEFA.tv General Terms of Use: https://www.uefa.com/uefatvtermsconditions/
- Premier League Terms of Use: https://www.premierleague.com/en/terms-and-conditions
- TRT Spor Kullanım Şartları: https://www.trtspor.com.tr/kullanim-sartlari
- Hudl User Terms: https://www.wyscout.hudl.com/terms
- SoccerNet FAQ: https://www.soccer-net.org/faq

### Sıradaki adım

Kaynakların kalan dört adayı için koşul/lisans incelemesi tamamlanmalı; ardından yalnızca yazılı izin veya açıkça uygun lisans bulunan bir örnek video/data setiyle bilgisayarlı görü prototipi seçilmeli. UEFA.tv ve TRT Spor pilot videoları, otomatik analiz izni yazılı olarak netleşene kadar AI video işleme kaynağı olarak kullanılmayacak.

---

## 19. FIFA+ / YouTube koşulları ve video-veri kaynağı ayrımı (12 Kasım 2026)

### Ek koşul incelemeleri

FIFA+ ve TFF'nin YouTube kanalı için platform koşulları incelendi ve kaynak kayıtları reviewed olarak güncellendi:
- FIFA+: https://inside.fifa.com/terms-of-service-fifaplus
- YouTube: https://www.youtube.com/t/terms

FIFA+ koşulları platform ve içeriği kişisel, ticari olmayan kullanım için sınırlıyor; içerik çoğaltma/kopyalama/dağıtma ve ticari kullanım ayrı izin olmadan kapsam dışı. YouTube koşulları kişisel, ticari olmayan görüntülemeye ve gömülü oynatıcıya izin verirken içerik indirme/çoğaltma ve otomatik erişimi hizmet izni, yazılı izin veya uygulanabilir hukuk istisnası olmadıkça kısıtlıyor. TFF kanalındaki içeriklerin hak sahipliği ayrıca değerlendirilmelidir; kanalın resmî olması video işleme lisansı vermez.

### Video kaynağı ile yapılandırılmış veri kaynağı ayrımı

Metrica Sports Sample Data kaydı video kataloğunda inactive yapıldı. Resmî repo anonim tracking/event örnekleri sunuyor; isimli maç videosu arşivi değil ve README'de açık bir standart lisans metni bulunmuyor. Bu veri, ileride ayrı yapılandırılmış futbol verisi prototipi için değerlendirilebilir; video kaynağı gibi listelenmemeli.

StatsBomb Open Data da tam maç videosu değildir. Seçilmiş organizasyonlar için JSON competition/season, match, event, lineup ve bazı maçlarda 360 verisi sağlar. Resmî repo bu paylaşımı araştırma ve futbol analitiğine gerçek ilgi bağlamında tanımlıyor; yayımlanan analizlerde kaynak atfı istiyor. Bu nedenle Vel Scout'un video kataloğuna eklenmedi ve ticari ürün kullanım izni varsayılmadı.

Kaynaklar:
- FIFA+ Terms of Service: https://inside.fifa.com/terms-of-service-fifaplus
- YouTube Terms of Service: https://www.youtube.com/t/terms
- Metrica Sports Sample Data: https://github.com/metrica-sports/sample-data
- StatsBomb Open Data: https://github.com/hudl/open-data

### Son kaynak kataloğu durumu

- 7 kaynak: koşul/işlev incelemesi tamamlandı (reviewed).
- 1 kaynak: üçüncü taraf keşif indeksi olarak candidate; asıl yayıncı ve şartlar maç bazında doğrulanmalı.
- 1 kaynak: Metrica yapılandırılmış tracking/event örneği olduğu için video kataloğunda inactive.
- Mevcut UEFA.tv ve TRT Spor pilot videolarında otomatik analiz ve manuel scouting hakları unknown; açıkça kısıtlanan ticari kullanım, indirme/depolama, klip çıkarma ve dağıtım hakları prohibited olarak kaydedildi.


---

## 20. SoccerTrack v2 ile CV prototipine hazırlık (12 Kasım 2026)

### Veri seti kararı

SoccerTrack v2, Vel Scout'un bilgisayarlı görü veri hattını doğrulamak için birincil teknik prototip adayı olarak seçildi. 10 tam uzunlukta panoramik 4K üniversite düzeyi amatör maç, kare bazlı GSR saha/track anotasyonları ve 12 sınıflı BAS aksiyon etiketleri sunuyor. Bu veri, takip ve aksiyon algılama araçlarının teknik doğrulaması içindir; profesyonel/genç futbolcu arşivi veya oyuncu scouting kanıtı değildir.

Veri deposunun LICENSE-DATA dosyası CC BY 4.0 lisansı belirtiyor; atıf ve lisans bağlantısı korunarak ticari kullanıma izin veriliyor. Upstream depo, maçların üniversite etik kurulu onayı ve bilgilendirilmiş katılımla toplandığını, yayımlanan veride oyuncu isimlerinin bulunmadığını belirtiyor. Kaynak ve erişim notu Supabase video_sources kataloğuna soccertrack-v2 anahtarıyla eklendi:
- Supabase source id: 398e0038-a6d9-4944-863f-589220d2056e
- review_status: reviewed
- Güncel katalog: 10 kaynak; 8 reviewed, 1 candidate, 1 inactive
- terms_last_checked_at: 12 Kasım 2026
- Erişim: Hugging Face gated; veri sahibinin onayladığı erişim gerekir. CC BY 4.0, erişim kapısını ortadan kaldırmaz.
- Ham veri indirilmedi ve işlenmedi.

### Teknik sınırlamalar

Upstream dosyalarının gerçek şeması dokümantasyondan ayrılıyor. GSR, info/images/annotations/categories içeren büyük JSON nesneleri halinde yayımlanıyor; bazı yarı dosyaları yaklaşık 2,7 GB. Bu nedenle akışlı parser kullanılmalı. Upstream dokümanı ayrıca görüntü boyutu metadata'sında 10 maçın 9'u için uyuşmazlık, BAS olay anahtarı/etiket biçimi farkları ve ikinci yarı zaman eşlemesinde belirsizlik bildiriyor. Ham dönem/kare metadata'sı doğrulanmadan sabit 45 dakika çıkarımıyla kare eşlemesi yapılmayacak.

### Repoya eklenen dosyalar

- video-sources/VEL_CV_PROTOTYPE_DATASET_SELECTION_v1.0.md — kapsam, lisans, erişim kapısı ve kullanım sınırları.
- vision/soccertrack_v2/validate_dataset.py — büyük GSR dosyaları için ijson tabanlı akışlı kontrol; BAS actions/annotations uyumluluğu; isteğe bağlı ffprobe metadata kontrolü.
- vision/soccertrack_v2/test_validate_dataset.py — küçük sentetik BAS verileri için testler.
- vision/soccertrack_v2/README.md — erişim, kurulum ve çalıştırma notları.
- requirements-vision.txt — ijson bağımlılığı.
- supabase/seeds/010_soccertrack_v2_source.sql — kaynak katalog kaydını idempotent biçimde tekrar oluşturmak için referans seed.

### Sonraki karar kapısı

1. Veri sahibi erişim talebini onaylamadan indirme yapılmaz.
2. Onay sonrası tek maçlık örnek yerel ortamda doğrulanır; 10 maçın tamamı ilk adımda indirilmez.
3. GSR/BAS yapısı, video FPS/çözünürlük/süre ve gerçek zaman hizalaması doğrulanır.
4. Yalnızca veri kalitesi ve CV baseline değerlendirmesi yapılır. Hiçbir scouting puanı/raporu veya gerçek kişi kimlik eşlemesi oluşturulmaz.
5. Teknik doğrulama tamamlanınca gerçek maç videoları için ayrı hak/erişim çalışmasına geçilir.

**Durum:** Veri seti seçimi ve doğrulama aracı repoya eklendi; ham veri erişimi, gerçek veri üzerinde GSR/BAS testi ve CV model baseline'ı bekliyor. Sentetik BAS testleri repoya eklendi ancak bu oturumda gerçek gated veriyle çalıştırılmadı.


---

## 21. Ürün yönü değişikliği — Data-Driven Scouting MVP (12 Kasım 2026)

### Ürün kararı

Vel Scout'un ilk çalışan ürünü, kendi başına tam maç videosu izleyen bir yapay zekâya bağlı olmayacak. Video/CV çalışması ayrı ve sonraki bir araştırma hattına alındı. Ana ürün; erişim ve kullanım koşulları uygun yapılandırılmış futbol verilerini içeri aktaran, normalize eden, oyuncunun mevcut performansını mevki/rol bağlamında analiz eden ve her sonucu kaynağına bağlayan data-driven scouting platformu olacak.

Bu karar video analizini kalıcı olarak iptal etmez; ancak video erişimi, işleme ve lisans belirsizlikleri ilk MVP'nin ön koşulu olmaktan çıkar.

### İlk MVP'nin tek hedefi

Bir oyuncuyu seç → gerçek yapılandırılmış maç verisini içeri aktar → mevkiye uygun metrikleri hesapla → doğru akran grubuyla karşılaştır → kaynak, örneklem ve sınırlamaları gösteren yeniden üretilebilir taslak rapor oluştur.

İlk rapor güncel performans veri profili olacak; tek başına kesin scouting kararı, potansiyel puanı veya transfer tavsiyesi olmayacak.

### Veri kaynakları kararı

- StatsBomb Open Data: ilk olay-verisi prototipi için seçildi. Seçilmiş turnuva/sezonlara ait competition, match, lineup, event ve bazı maçlarda 360 JSON verisi sağlar. Araştırma/futbol analitiği amacı ve kaynak atfı şartı bulunur; ticari Vel Scout kullanımı lisanslı kabul edilmeyecek.
- Metrica Sports Sample Data: anonim tracking + event örneği olarak yalnızca teknik parser/koordinat/senkronizasyon testi için ayrıldı; isimli oyuncu scouting kaynağı değil, açık lisans net değil.
- API-Football Free: ileride hedef ligler için coverage probe adayı. Yayımlanan plan 100 istek/gün, mevcut endpoint listesinde oyuncu/event/lineup/statistics var; ücretsiz sezon ve gerçek veri kapsamı kısıtlı/değişken. İlk veri motorunun dayanağı yapılmayacak.
- football-data.org Free: fikstür, gecikmeli skor ve tablo için yardımcı metadata kaynağı olabilir; yayımlanan ücretsiz katman derin oyuncu istatistikleri sunmaya yetmiyor.

Kaynak ve kullanım sınırları: [Data-Driven Scouting Plan v1.0](strategy/VEL_DATA_DRIVEN_SCOUTING_PLAN_v1.0.md).

### Aşamalar ve çıkış ölçütleri

| Aşama | Çıktı | Tamamlanma ölçütü |
|---|---|---|
| 0. Kapsam/metric sözlüğü | İlk rol için tanımlı metrikler | Her metrik kaynak alanına ve formüle bağlı |
| 1. Veri alımı | StatsBomb örnek import hattı | Yeniden importta mükerrer yok; kalite özeti var |
| 2. Metrik motoru | Tek rol için testli metrikler | Bilinen input/output testleri geçiyor |
| 3. Akran karşılaştırma | Aynı rol/lig/sezon kıyasları | Grup büyüklüğü, dakika ve örneklem görünür |
| 4. Rapor | Kaynak bağlantılı oyuncu raporu | Her iddia metrik ve örnekleme kadar izlenebilir |
| 5. Pilot doğrulama | Baştan sona yeniden üretim | Örnek event'ler elle kontrol, hesaplar tekrar üretilebilir |
| 6. Kapsam genişletme | İkinci veri sağlayıcı/lig | Hedef lig ve sezon için gerçek coverage kanıtlı |
| 7. Sonraki video hattı | Tracking/CV | Ayrı izin ve veri kalitesi kapısı geçilmiş |

### İlk somut iş

Yeni migration veya admin ekranı yazmak değil. İlk olarak StatsBomb deposundaki gerçek competition/season kapsamı incelenecek; yeterli maç ve oyuncu katılımı bulunan tek bir örnek seçilecek; küçük bir veri örneği staging/yerel işleme hattına aktarılacak; match/player/appearance/event sayıları ve eksik alanlar raporlanacak. Bu kalite kontrolü geçtikten sonra ilk metrikler kodlanacak.

**Kapsam dışı:** İlk MVP'de tam maç videosu izleme, otomatik oyuncu takibi, event verisinde bulunmayan topsuz davranışlara ilişkin kesin hükümler, tüm dünya ligleri, potansiyel puanı ve transfer tavsiyesi yoktur.

**Başarı tanımı:** Admin paneline yeni sekmeler eklemek değil; oyuncu seçimi ile kanıtlı veri raporu üretimi arasındaki hattın uçtan uca çalışmasıdır.


---

## 22. StatsBomb importer v0.1 — sentetik ve gerçek tek maç doğrulaması (12 Kasım 2026)

### Kod

- `vision/statsbomb_open_data/import_open_data.py`: resmi StatsBomb Open Data JSON dosyalarını indirir/cache'ler, kaynak dosya SHA-256 ve boyutlarını kaydeder, kadro/olayları işler, oyuncu olay metrikleri için JSON rapor ve CSV üretir.
- `vision/statsbomb_open_data/METRIC_DICTIONARY_v1.0.md`: ilk olay bazlı metriklerin tanımı ve sınırlamaları.
- `vision/statsbomb_open_data/README.md`: kullanım ve kaynak hakları sınırları.
- `vision/statsbomb_open_data/test_import_open_data.py`: küçük sentetik fixture'larla metrik, kadro/appearance ayrımı, eksik oyuncu, cache hash ve JSON/CSV entegrasyon testleri.
- `.github/workflows/statsbomb-import-tests.yml`: CI syntax/unit testleri ve PR üzerinde tek maç gerçek veri smoke testi.

### Doğrulama

- GitHub Actions Python 3.11 ile importer derlemesini başarıyla tamamladı.
- 9 sentetik/entegrasyon testi geçti.
- StatsBomb 2022 FIFA World Cup final maçı (`match_id=3869685`) için competition/matches/lineups/events JSON dosyaları gerçek kaynaktan çekildi.
- Importer gerçek maçtan dolu bir oyuncu/olay raporu üretti; CI yalnızca başarılı smoke test sonucunu sakladı. Rapor/artifact yayımlanmadı, geçici runner dışında tutulmadı.
- Hiçbir Supabase migration veya veri yazımı yapılmadı.
- Per-90 metrikler üretilmedi; dakika alanı `null`. Kullanılmayan yedekler ile appearance kanıtı ayrı tutuluyor.

### Veri kapsamı uyarısı

12 Kasım 2026 tarihli StatsBomb `competitions.json` snapshot'ında 80 yarışma/sezon kaydı ve yalnızca bir `competition_youth=true` kaydı bulundu: FIFA U20 World Cup 1979. 2022 FIFA World Cup örneği yetişkin turnuvasıdır ve sadece teknik importer testi içindir. StatsBomb Open Data, mevcut hâliyle güncel genç oyuncu scouting kapsamı sağlamaz.

### Sonraki kapı

1. Üç maçlık sample ile aynı oyuncunun çoklu maç event aggregation'ını gerçek veri üzerinde test et.
2. İlk rolü seç ve yalnızca kaynakta gerçekten bulunan olaylardan ölçülebilir metrikleri tanımla.
3. Güncel genç oyuncu kapsamı ve Vel Scout'un hedef kullanımına izin veren veri kaynağı araştırmasını ayrı yürüt.
4. Kaynak hakları ve canlı veri modeli netleşmeden Supabase'e ham event import'u veya kamuya açık oyuncu raporu ekleme.

**Durum:** Tek maç gerçek veri smoke testi tamamlandı; çok maç gerçek veri smoke testi ve ilk rol metriği kalibrasyonu bekliyor.


---

## 23. Üç maçlık gerçek veri doğrulaması ve ilk CB event profili v0.1 (12 Kasım 2026)

### Üç maçlık gerçek veri testi

GitHub Actions, StatsBomb 2022 Dünya Kupası deposundan şu üç Arjantin maçının lineups/events JSON dosyalarını gerçek kaynaktan çekti:
- Arjantin 3–0 Hırvatistan — 13 Aralık 2022 — `3869519`
- Arjantin 3–3 Fransa — 18 Aralık 2022 — `3869685`
- Arjantin 2–1 Avustralya — 3 Aralık 2022 — `3869151`

Test, Lionel Messi (StatsBomb ID `5503`) için üç maçta appearance evidence ve aynı oyuncu ID'si altında birleşik olay profilini doğruladı. Ayrıca Cristian Romero (StatsBomb ID `20572`) üç maçta da centre-back etiketi ve oyuncuya bağlı event verisiyle `role_profiles.CB` alanına girdi.

Rapor sadece geçici GitHub Actions runner'ında üretildi. Artifact yüklenmedi, Supabase'e veri yazılmadı ve rapor herkese açık olarak yayımlanmadı.

### CB event profile v0.1

Importer `role_profiles.CB` nesnesi üretir. CB profili şu alanları ayrı ayrı gösterir:
- oyuncuya bağlanmış olay sayısı;
- pas denemeleri, tamamlanan paslar, pas tamamlama yüzdesi ve ortalama pas uzunluğu;
- top taşıma;
- baskı, top kapma, top kazanma, uzaklaştırma, blok ve tackle sayıları;
- kadro listelenme sayısı ve appearance evidence bulunan maç sayısı.

**Önemli sınırlar:** Bu profil savunma puanı, bileşik skor, sıralama, percentile veya 90 dakika başına değer üretmez. Defansif aksiyon sayıları dakika, takım topa sahip olma oranı, savunma fırsatı, maç durumu ve rakip kalitesiyle normalize edilmemiştir. Topsuz konumlanma, savunma hattı yüksekliği, tarama, vücut yönelimi ve iletişim bu veriden çıkarılmaz. Dakika hesaplaması henüz doğrulanmadığı için per-90 alanları null kalır.

### Test durumu

- GitHub Actions derleme kontrolü başarılı.
- **10 sentetik/entegrasyon testi başarılı.**
- Üç maçlık gerçek veri smoke testi başarılı.
- CB profili için gerçek veri smoke testi başarılı.
- Yeni Supabase migration veya canlı veritabanı yazımı yapılmadı.

### Sonraki kapı

1. Lineup position segmentleri ve substitution olaylarından dakika hesaplamasını doğrula; per-90 değerlerini bundan sonra aç.
2. Güncel genç oyuncu kapsamı ve Vel Scout'un hedef kullanımına izin veren lisanslı/açık veri sağlayıcısı bul.
3. Hedef lig/sezon için coverage matrisi hazırla.
4. Kaynak hakları ve normalize edilmiş veri eşlemesi netleşmeden Supabase'e ham olay verisi aktarma veya kamuya açık oyuncu raporu yayımlama.

**Durum:** Teknik StatsBomb import ve üç maçlık CB event profile doğrulandı. Ürün için güncel genç oyuncu veri kaynağı ve kullanım hakları hâlâ çözülmedi.

---

## 24. Afriskaut Dynasty Scouting League 2024 — genç oyuncu veri kaynağı değerlendirmesi (15 Kasım 2026)

### Kaynak ve lisans

Afriskaut'un resmî deposu, Dynasty Scouting League 2024 için maç olaylarını JSONL, maç/kadro/değişiklik bilgilerini JSON olarak yayımlıyor. Depo README'si veri setini Apache License 2.0 altında yayımladığını ve kamuya açık çalışmalarda Afriskaut'a atıf istediğini belirtiyor. Yayıncının duyurusu organizasyonu Nijerya'da 16–19 yaş grubuna yönelik bir gençlik ligi olarak tanımlıyor.

- Resmî depo: https://github.com/Afriskaut/dynasty-scouting-league-2024-open-data
- Lisans: https://github.com/Afriskaut/dynasty-scouting-league-2024-open-data/blob/main/LICENSE
- README: https://github.com/Afriskaut/dynasty-scouting-league-2024-open-data#readme
- Yayıncı duyurusu: https://www.linkedin.com/posts/afriskaut_pre-professional-african-football-open-data-activity-7450108442012323840-BNuP

Apache 2.0 beyanı teknik prototipte kullanım için olumlu bir sinyal. Bununla birlikte bu lisans kaydı, özellikle reşit olmayan oyuncuların isimli profillerini yayımlamak için gerekli mahremiyet, rıza, koruma ve yayın uygunluğu kontrollerinin yerine geçmez. Bu yüzden ilk prototip anonim/kurum içi teknik değerlendirme kapsamında tutulacak; oyuncu isimleri veya kamuya açık scouting profilleri yayımlanmayacak.

### Teknik kapsam ve doğrulama

PR #46 araştırması, veriyi geçici GitHub Actions ortamında inceledi; isim ve oyuncu kimliklerini loglara aktarmadı.

- 136 maç ve 84.214 olay kaydı incelendi.
- Yalnızca ilk 11/kadro listeleriyle yapılan eşleştirme bazı yedek oyuncuları dışarıda bırakıyordu.
- Aynı maçın açık değişiklik kayıtları da eşleştirmeye katılınca 84.193 olay, oyuncu ölçümü için güvenli biçimde eşleştirildi (%99,98).
- 21 olay aynı maçın kadro/değişiklik kimliğiyle doğrulanamadığı için oyuncu metriğine alınmadı.
- 725 farklı oyuncu kimliği en az bir eşleşmiş olaya sahipti.
- Stoper için 346 oyuncu-maç kaydı açık mevki etiketi ve eşleşmiş olaylarla ham olay profiline alınabildi.
- Mevki etiketi normalizasyonu ve takım seviyesi olayların bireysel oyuncu ölçümünden çıkarılması için sentetik testler eklendi.

Bu oran olayların oyuncuya bağlanabilirliğini gösterir; olay tanımlarının scout açısından doğru yorumlandığını veya metriklerin oyuncu kalitesini ölçtüğünü kanıtlamaz.

### Karar

**Durum: Sınırlı genç oyuncu pilotu ve parser/metric doğrulaması için uygun aday; Vel Scout'un tek veya ana veri sağlayıcısı olarak yeterli değil.**

Gerekçeler:
- Veri, 2024 Dynasty Scouting League ile sınırlı tek bir organizasyon örneklemi; küresel lig/sezon kapsamı sağlamıyor.
- Maç ve oyuncu dakikaları henüz güvenilir biçimde hesaplanıp doğrulanmadı; bu nedenle per-90 kıyasları açılmayacak.
- Olay sözlüğü ve etiketlerin anlamı, metriklere çevrilmeden önce yayıncının event-map dokümanıyla ayrıca eşleştirilmeli.
- Reşit olmayan oyuncular hakkındaki isimli verinin depolanması, işlenmesi ve yayımlanması için ayrı gizlilik/koruma incelemesi gerekiyor.

### Sonraki karar kapısı

1. Tek maçlık örnek üzerinde event-map tanımlarını gerçek JSON kayıtlarıyla karşılaştır; anlamı belirsiz olayları dışarıda tut.
2. Başlama/bitirme, periyot ve değişiklik alanlarını doğrula; dakika hesabı için sentetik testleri ve gerçek maç uzlaşmasını tamamla.
3. Yalnızca bu kapılar geçilirse anonim pilotta ilk rol metriklerini hesapla; sonuçları StatsBomb prototipinden ayrı tut.
4. Paralelde daha geniş lig/sezon kapsamı sunabilen ikinci bir kaynak araştır; Afriskaut'u ek bir genç oyuncu test kaynağı olarak konumlandır.

Ham veri Supabase'e aktarılmadı; canlı veritabanı, public site ve admin panelinde değişiklik yapılmadı.

---

## 25. Source-linked player performance report renderer (19 November 2026)

### Implemented in the feature branch

A new internal Markdown report renderer follows the existing StatsBomb import and metric pipeline. It accepts the importer's JSON report and an explicit source player_id plus one role code (CB, FB, CM, W, ST or GK).

The report brings together competition/season and selected-match context; source identity, team/position labels, appearances and verified minutes; data-quality, match-to-aggregate consistency, identity and review-readiness checks; role-specific raw metrics, verified per-90 values and leading/drawing/trailing context; same-role peer percentiles only where the existing minute, integrity and cohort gates pass; and source repository, source-file SHA-256 values, attribution and limitations.

### Safeguards

- Player selection uses the stable source ID, never display-name matching.
- Missing values and unavailable percentiles remain unavailable, not zero.
- Duplicate source IDs in a role or peer profile fail closed.
- Existing output files are not overwritten without an explicit flag.
- No overall rating, ranking, potential score or transfer recommendation is produced.
- The output is internal research material. It does not change public player profiles, write to Supabase or relax source-rights/youth-privacy restrictions.

### Validation

Seven focused renderer unit tests pass locally. Pull-request CI runs the complete StatsBomb/Afriskaut test discovery, the existing three-match StatsBomb real-data checks, and an end-to-end render check for every non-empty role profile in that real sample. Merge remains gated on successful CI.

### Next product gate

Connect the rendered artefact to a reviewed, reproducible player-report workflow only after source rights and target-competition coverage requirements are satisfied. Do not publish research-only StatsBomb profiles as production scouting reports.

## 26. Anonymous column-level privacy hardening (21 November 2026)

### Finding

A read-only audit of the live Supabase project found that the `anon` role had table-wide SELECT on `players` and `scout_reports`. Row-level security limited rows to published records, but any column of a published row, including `players.date_of_birth` and `scout_reports.created_by`, was readable through a direct Data API call even though `index.html` requests a fixed column list. No player was published at the time, so nothing had been exposed.

### Change

Migration `20261121080323_restrict_anon_column_access` replaces the table-level SELECT with column-level SELECT for `anon`, excluding `players.date_of_birth` and `scout_reports.created_by`. Columns used by RLS policies stay readable. Staff (`authenticated`) access is unchanged.

### Evidence

- Applied to the live project and recorded in the migration ledger (11 migrations).
- `information_schema.column_privileges` shows no `date_of_birth` or `created_by` for `anon`.
- Under the `anon` role, selecting either column fails with a permission error, and the exact column sets requested by `index.html` still run.
- Security Advisor shows no new finding after the change.
- Not yet verified: a real browser/HTTP Data API session with the deployed public site and a published test profile.


## 27. Database-level immutability for completed/locked scouting sessions (21 November 2026)

### Finding

The completed/locked session lock existed only in `admin.html`. A read-only audit of the live project found no trigger enforcing it (only `updated_at` and video-rights seeding triggers), so staff could still change a completed or locked session, its criterion scores, observations and video links directly through the Data API.

### Change

Migration `20261121080628_enforce_scouting_session_immutability` adds four triggers backed by two `SECURITY INVOKER` functions in the `private` schema (empty `search_path`, no EXECUTE for API roles):

- A locked session cannot be updated or deleted.
- A completed session cannot be deleted; it can only move to `in_review` (status and `completed_at` only, as the admin UI reopens it) or to `locked` (status only).
- `criterion_scores`, `observations` and `scouting_session_videos` of a completed or locked session cannot be inserted, updated or deleted. Legacy observations with a NULL `session_id` are not affected.

Locked sessions have no unlock path by design; unlocking would need a deliberate, reviewed migration.

### Evidence

- The migration and test were first run together in one rolled-back transaction against the live project, then the migration was applied and recorded in the ledger (12 migrations).
- `supabase/tests/scouting_session_immutability_test.sql` is a self-rolling-back test that uses the existing draft session. On the applied live schema it passed all 15 checks (draft writes allowed; score, observation and video writes and session edit/delete/downgrade blocked when completed; reopen-and-edit allowed; complete-then-lock allowed; locked reopen and score update blocked) with no `FAIL` entry. Afterwards the session was still `draft` with 0 scores and 0 observations and no test value was left behind.
- Security Advisor shows no new finding.
- Not yet verified: the same behaviour through a real staff browser session / HTTP Data API, and a full migration replay in a clean environment. The completed-session report RPCs were not exercised end to end because no completed session with scores exists yet.

## 28. Afriskaut match clocks and conservative player minutes (22 November 2026)

### What was checked (real data, CI runner, aggregate counts only)

All checks ran on the public Afriskaut Dynasty Scouting League 2024 sample (136 matches, 84,214 events) inside GitHub Actions. They print counts only: no player names, IDs, team names or per-player values, nothing is written to disk and Supabase is not touched.

- **Structure (PR #66):** each match has a starting eleven, a bench and a list of substitutions (`in`/`out`) that carries no minute. `match.json` has `match_start_time`, `first_half_end_time`, `second_half_start_time` and `match_end_time` as HH:MM:SS; extra-time and penalty fields are empty in all 136 matches. Events have `event_half` (0-2) and `event_start_time`/`event_stop_time` (HH:MM:SS) but no separate period field.
- **Clocks (PR #67):** all four match clock fields are present and ordered in 136/136 matches. 99.7% of `event_half = 1` events fall in the first-half window and 99.9% of `event_half = 2` events in the second-half window; the 91 events with `event_half = 0` are scattered and are not used. Regular-time played length is 46.3-91.9 minutes (median 81.4, halves of about 40 minutes), so 90 minutes is never assumed.
- **Substitutions (PR #67):** 796 `SUBSTITUTION` events against 572 listed substitutions. Event and list counts agree in only 57 matches (53 with more events, 26 with fewer). 492 events belong to the player going off, 8 to the player coming on, 291 to players not listed in the substitution list. Cards are recorded as `event_name = CARD` (event_type `FOUL` or `DISSENT`, outcome `YELLOW` or `RED`, where RED is a sending off in the publisher's event map): 228 card events, of which 15 are red (9 `FOUL`, 6 `DISSENT`). An earlier version of this section wrongly stated that the feed has no card events; it was corrected on 23 November 2026 after reading the publisher's event map.

### Minutes calculation (PR #68)

`vision/afriskaut_open_data/player_minutes.py` returns minutes only when the match clock, squad lists, listed substitutions and `SUBSTITUTION` events reconcile; the half-time break is excluded. Everything else is `None` with a reason.

- `verified`: starter substituted off, substitute coming on, or a player sent off by a single `RED` card event, each with a single consistent time.
- `derived_no_exit_recorded`: starter with no recorded exit. Never `verified`, because an injury without replacement cannot be detected. It is kept only in matches whose substitution records are fully consistent.
- `not_used_listed_bench`: listed bench player with no events (0 minutes).
- `unavailable`: `None` plus an explicit reason.

Result on the real sample (after red-card handling): substitution records are fully consistent in only 22 of 136 matches, so in the other 114 matches an unrecorded exit cannot be excluded. Player-match records: 893 `verified` (including 11 starters and 1 substitute ended by a red card), 214 `derived_no_exit_recorded`, 923 `not_used_listed_bench`, 2,208 `unavailable` (1,412 of them are starters withheld for incomplete match records). 1,039 of the 3,169 players with events (32.8%) have minutes. Ten players with two `YELLOW` cards and no `RED` event are withheld because a second yellow normally means a sending off but is not always coded as one.

Self-consistency check: a player whose own events fall outside the computed interval is withheld. At 10 s tolerance this affected 69 players (73 at 0 s, 64 at 60 s), so the result does not depend on clock noise; it points to inconsistent source records.

### Evidence and limits

- 75 unit tests pass locally and in CI (synthetic fixtures: half-time break, substitution times, missing or conflicting events, unlisted events, ambiguous players, unusable clocks); the real-data validator ran in CI on every push to the PR.
- Per-90 values are intentionally not produced yet. If used later, per-90 must use `verified` and `derived_no_exit_recorded` minutes only and must show the status.
- Not yet done: comparing the publisher's event-map definitions with the actual event labels, an anonymous role-metric sample with verified minutes only, and the privacy, consent and safeguarding review. No Afriskaut data was imported into Supabase and no named youth profile exists or is public.


## 29. Afriskaut centre-back metrics and the decision to pause scoring use (23 November 2026)

- **PR #72:** `vision/afriskaut_open_data/cb_profile.py` defines raw centre-back metrics by (`event_name`, `event_type`, `event_outcome`) following the publisher's event map, so FOUL card rows and throw-in/corner SHORT/LONG rows are not mixed into fouls and open-play passes. Outcomes are reported as "labelled successful"; no pass-completion percentage is produced because KEY_PASS/ASSIST semantics are undocumented. Per-90 needs `verified` or consistent-match `derived` minutes and at least 45 minutes; quartiles only for cohorts of 10 or more. 87 unit tests pass.
- **Real-data result (CI, aggregate only):** of 352 lineup centre-back player-matches, 312 have no usable minutes (substitution records are consistent in only 22 of 136 matches); 34 qualify for per-90. Medians for many metrics are 0 in that cohort.
- **Density check (PR #73):** event attribution is not the cause of the low counts (all 84,214 events have a player_id, 84,193 match the same-match squad). The sample simply holds about 275 PASS rows per match (median 16.6 per starter), far fewer than a real match, so it appears to be a coded subset rather than a full pass log. Centre-back PASS rows per lineup player-match average about 14 overall but about 5 in the 34 qualifying player-matches, which suggests matches with reliable minutes may also be sparser coded.
- **Decision:** Afriskaut stays a raw-count research source. It is not used for scores, rankings or any player-facing number, and its volume metrics are not interpreted as performance. Extending the same definitions to other positions is deferred. Work moves to the end-to-end staff scouting flow (session, observations, report). Privacy, consent and safeguarding review remains required before any Supabase import or named youth profile.

## 30. Foreign-key indexes (23 November 2026)

Migration `20261123155330_index_unindexed_foreign_keys` (applied live, additive) adds 22 covering indexes (plus `20261123155356`, one more for `scouting_sessions`, because an existing index name made `if not exists` skip it; the advisor re-run caught it) for foreign keys that had no usable leading index, matching the performance advisor warning. Rollback: `DROP INDEX IF EXISTS` for each index named in the migration file. Not changed: the 6 "unused index" notices (tables are nearly empty, so usage statistics are not meaningful yet), the 4 multiple-permissive-policy notices, and leaked-password protection (a Supabase plan feature).

### Multiple permissive policies: deliberately not changed (23 November 2026)

The four warnings (`clubs`, `players`, `scout_reports`, `user_roles`) come from a public-read SELECT policy next to a staff `FOR ALL` policy (and, for `user_roles`, an admin `FOR ALL` next to a read-own policy). Removing the warning means splitting each `FOR ALL` policy into separate INSERT/UPDATE/DELETE policies and rewriting SELECT, which edits live access rules for a performance notice on tables that hold a handful of rows. The behaviour is correct today and the cost is negligible at this size, so it is left as is. Revisit when a table passes roughly ten thousand rows, with a rolled-back RLS test per role before applying.

## 31. Scoring-anchor drafts for the six remaining roles (24 November 2026)

Draft criterion-level 1–10 anchors now exist in `methodology/` for fullback/wingback (29 criteria), defensive/central midfield (30), attacking midfield/number 10 (30), winger (31), striker (32) and goalkeeper (30), written in the structure of the centre-back anchors. A script check against each methodology's weight table found every criterion present with exactly six bands and weights summing to 100 in all six roles.

Status: **draft, not loaded into Supabase.** The anchors were written from the methodology documents without football-expert calibration, and the live database still has only the centre-back rubric (`CB-METH-0.8-ANCHORS-1.0`). Before a role goes live: expert review of the wording, a rubric seed migration (categories, criteria, anchors) tested on a rolled-back transaction, then a pilot status like the centre-back one. Nothing in the staff screen changes until then.

## 32. Report history protection (24 November 2026)

Migration `20261124071112_protect_report_history` (applied live): `report_versions` is append-only; a report's player, methodology version, evidence grade, general rating and creation fields cannot change after creation; a report that left draft keeps its written content frozen and can only move draft→review→published→archived (review can go back to draft; archived is final); only drafts can be deleted directly; links between reports and sessions cannot be edited or changed after the draft stage. Deleting the player cascades as before. Tested with `supabase/tests/report_history_protection_test.sql` in a rolled-back transaction (19/19 checks) before applying, and a short rolled-back check after applying. Rollback: see the comment block at the top of the migration file.

Open finding: erasing a player is blocked by the existing `scouting_sessions_player_match_fk` (and completed sessions cannot be deleted by design). A documented erasure procedure is still needed (see the youth data checklist, Q7).

## 33. Report status workflow in the staff panel (25 November 2026)

- **Database (applied live as `20261125105941_report_status_authorization`):** publishing or archiving needs the `admin` role (checked in the database trigger, so a direct API call by an editor fails with SQLSTATE 42501); a report without an evidence grade cannot be published; rows inserted through the API must start as `draft` (previously any staff user could insert a row already marked published). Maintenance connections (migrations, SQL editor) are not affected. Rollback steps are in the migration header.
- **Tests:** `supabase/tests/report_status_authorization_test.sql` ran in a rolled-back live transaction before applying: 16/16 checks passed with real API roles (`authenticated`, `anon`) and throw-away admin/editor users: editor draft↔review ok, editor publish/archive blocked, direct "published" insert blocked, admin publish/archive ok, null-grade publish blocked, anonymous users see only the published report and none after archiving, and the earlier history guards (frozen rating, append-only versions, frozen archived content, archived is final) still hold for API roles. Nothing persisted.
- **Panel (`admin.html`):** the report table has an action column: "İncelemeye al", "Taslağa döndür", "Yayınla", "Arşivle". Publish and archive are shown only to admins (cosmetic; the database decides) and ask for confirmation. An update is only reported as successful if exactly one row came back in the target status; database errors and silently ignored updates are shown as errors. "Düzeltme taslağı" pre-fills the report form from the stored snapshot of a report that left draft; the new report records `supersedes_report_id` in its snapshot, the full-match confirmation must be given again, and after the correction is published the panel offers to archive the old report. Evidence grade and rating are always recomputed by the report function.
- **Tests:** `tests/admin_report_workflow.test.mjs` (11 tests, `node --test tests/*.test.mjs`, also run by CI): role/status action matrix, guarded update request, error and zero-row handling, no request for forbidden or invalid transitions, correction draft fields.
- **Not covered / open:** the panel was not exercised in a real browser session with a staff login (needs a test account). Follow-up (25 November 2026, applied live as `20261125110354_report_creation_only_via_rpc`): the forged-grade hole is closed. `create_scout_report_bundle` sets a transaction-local flag around its insert and the insert guard requires it for the API roles, so reports can only be created through the report functions. Rolled-back live test before applying: 11/11 checks (reports still created by the real function as an editor, grades computed, flag reset afterwards, forged-grade and published inserts blocked, anonymous insert blocked); `supabase/tests/report_creation_guard_test.sql`. Rollback is in the migration header. Remaining: a staff user can still append an extra row to `report_versions` of their own draft (versions are append-only, so it stays visible as a later version).

## 34. Report history and methodology version in the staff panel (25 November 2026)

`admin.html` now has a "Geçmiş" action on every report. It lists the stored versions in order (version number, record time, methodology version, rubric code and scoring-anchor version, evidence grade, general rating or "no rating", number of sessions and full matches) and the correction chain in both directions ("correction of ..." / "corrected by ..."), read from `report_versions` through the existing staff policy (no database change). A version whose methodology differs from the report record, or a report without stored versions, is flagged instead of hidden. A missing rating is shown as such, never as a number. Dynamic text is escaped. Logic is covered by 16 Node tests in `tests/admin_report_workflow.test.mjs` (CI: Admin UI logic tests). Not verified in a real staff browser session; the PostgREST JSON containment filter (`contains` on `report_snapshot`) is standard supabase-js but was only tested against its database equivalent.

## 35. Session completion rules in the database (25 November 2026)

Finding: the completion rules (every criterion saved, at least one scored, a rationale on every row, an observation for every scored criterion, 9–10 needing a rationale of 50+ characters and two observations) lived only in `admin.html`; a direct API call could mark a session completed, even straight from draft. Also, a `scored` row with a NULL score passed the table CHECK (NULL counts as a pass).

Migration `20261125202823_enforce_session_completion_rules` (applied live): trigger `scouting_sessions_validate_completion` enforces those rules for the API roles (`authenticated`, `anon`) and allows completion only from `in_review`; constraint `criterion_scores_scored_requires_score` closes the NULL-score gap (table was empty). Maintenance connections are unaffected; the panel's behaviour is unchanged because it already applies the same rules. Test: `supabase/tests/session_completion_rules_test.sql`, run in a rolled-back live transaction with a real `authenticated` editor before applying: 17/17 checks passed (the first run found the NULL-score gap, fixed by the constraint). Rollback: header of the migration file.

## 36. Session status transitions in the database (25 November 2026)

Finding: the status path was enforced only by `admin.html`; through the API a session could jump draft→locked or in_review→locked, go back in_review→draft, or enter review with unsaved criteria. Migration `20261125203057_enforce_session_transition_rules` (applied live) replaces the body of `private.validate_scouting_session_completion()`: for the API roles only draft→in_review (every criterion saved), in_review→completed (full completion rules), completed→in_review and completed→locked are allowed; all else raises SQLSTATE 55000. Locked stays final through the existing immutability guard. Rolled-back live test before applying: 12/12 checks (`supabase/tests/session_transition_rules_test.sql`). Panel unchanged (it never used the blocked paths). Rollback: restore the previous function body from `20261125202823_enforce_session_completion_rules.sql`.

## 37. Clean-environment replay and player erasure: findings (25 November 2026)

**Clean replay does not work yet.** I replayed all 19 files in `supabase/migrations/` in order on an empty local PostgreSQL 16 (with stub `auth` schema and the `anon`/`authenticated`/`service_role` roles). The first migration already fails (`public.is_vel_admin()` missing) and the next ones fail on missing `players`, `matches`, `player_matches`, `videos`, `observations`, etc. The core tables, their RLS policies and the first helper functions were created in the Supabase dashboard before the migration ledger started, and the repository has no baseline schema file (only `vel_access_setup.sql` for grants/RLS and a snapshot of the report functions). Consequence: the repository alone cannot rebuild the database, and the later guard migrations were only ever verified against the live schema. Needed: a baseline snapshot of the live `public` schema (tables, constraints, indexes, RLS policies, helper functions) committed as the first migration/baseline file, then a CI replay on a throw-away database. This needs a schema dump (`supabase db dump --schema public` by the owner, or a reconstruction from the live catalog by me, which I would then verify by diffing the catalogs). Not started; no live change.

**Player erasure (checklist Q7), technical picture.** Foreign keys from a player: `player_matches` and `scout_reports` cascade; `scouting_sessions → player_matches` is RESTRICT, and sessions are protected by design (completed/locked sessions cannot be deleted; their scores, observations and video links have session-lock guards; reports' session links are RESTRICT). So a plain `delete from players` fails once a player has sessions. Personal fields on the player row: `full_name`, `date_of_birth`, `nationality`, `current_club_id`; free text that may name the player: `scouting_sessions.private_notes`, `observations.observation`, `videos.notes`, report content and `report_versions` snapshots. Options for the owner to decide once Q7 is answered: (a) hard erasure through an admin-only function that sets a transaction-local flag honoured by the guards, deletes reports, sessions and the player in one transaction and writes a data-less audit row; (b) anonymisation (blank name/birth date/nationality, redact free text, keep the evidence structure) which keeps methodology history but may not satisfy a deletion request. Neither is built: it touches six guards and needs the legal answer first. The live database currently holds 1 player, 1 session and 0 reports.

## 38. CI check for the public site (25 November 2026)

`tests/public_site_privacy.test.mjs` plus `.github/workflows/public-site-privacy.yml` (runs on every pull request and on main): `index.html` may read only `players` and `scout_reports`, both filtered to published rows; its select lists may not contain date of birth, private notes, video URLs, report snapshots, sessions, scores, observations, versions or roles; no tracked file may contain a `sb_secret_` key, a private key block or a service_role JWT; no raw data, dump or media file (csv/json/parquet/xlsx/zip/sqlite/mp4 ...) may be tracked. Checked by breaking each rule on purpose (forbidden field, unfiltered read, secret key): the test failed every time. Limits: it checks the code, not the live data (RLS and the published flags still decide what is returned), and it does not scan old CI logs.

## 39. Old public CI logs reviewed for small cells (25 November 2026)

The repository is public, so its Actions logs are public. I downloaded the logs of all 55 "StatsBomb import prototype tests" runs (212 step logs, 32 with Afriskaut probe output) and searched for personal identifiers and small cells. Result: no player names, player ids, birth dates or jersey numbers (the probes print `player_ids_exported: false` / `player_names_exported: false`; the large numbers seen, such as 84214, are event-row counts). Small counts that do appear are counts of event-type pairs in the dataset's own taxonomy. One real small cell: `validate_player_minutes.py` printed min/median/max for a group of one record (`substitute_sent_off`, n=1), a value describing a single anonymous record with no identifier. Low risk, but fixed going forward: `spread()` in `validate_player_minutes.py` and `diagnose_minutes_feasibility.py` now prints only `n` and `suppressed: true` below 5 records (`test_small_cell_suppression.py`; 90 Python tests pass). The old logs themselves are unchanged (they can be deleted from the repository's Actions settings by the owner if wanted). The 36 "pages build" runs and the other workflows were not scanned beyond their names.

## 40. Schema baseline and database tests in CI (26 November 2026)

Closes the §37 gap. `supabase/baseline/` holds a snapshot of the live schema (tables, constraints, indexes, functions, triggers, RLS, policies, grants, the two report bundle functions), generated from the live catalog. Verification: replayed on an empty PostgreSQL, a fingerprint query (`schema_fingerprint.sql`) returned identical counts and hashes to the live database for all eight categories, and the bundle function definitions match live. `.github/workflows/db-baseline-tests.yml` loads it into PostgreSQL 17 and runs five rolled-back test files (report creation guard, history protection, status authorization, session completion rules, session transition rules) via `scripts/replay_baseline.sh`; all five pass locally on PostgreSQL 16. Running them on a clean database also found two stale tests, fixed: the completion test predated the new draft→in_review rule, and two tests depended on live data (an existing staff user, a rubric), which a CI-only fixture now supplies (`supabase/tests/ci_fixture.sql`, never applied live). `scouting_session_immutability_test.sql` needs live data and stays manual. Limits: seed data (the real rubric, anchors) is not in the baseline; old migrations remain history, not a replay path; later migrations must update the baseline.

## 41. First browser test with a real staff account (26 November 2026)

Account: an editor test account created by the owner in Supabase Auth; role granted by Claude through the SQL tool (email only, no password shared). Test data is labelled `ZZ-TEST` (player, 2 clubs, 1 match, 1 session, 1 report). Results against `pilot/VEL_STAFF_BROWSER_TEST_PLAN_v1.0.md`:
- **Passed in the browser (owner):** A1 wrong password rejected, A2 editor login, A3 sign-out/refresh locks the panel, A4 anonymous window shows no data, B1 player saved and listed, D4 editor sees no Publish/Archive buttons (sees "Taslağa döndür", "Geçmiş", "Düzeltme taslağı"), the session list shows 37 criteria with 3 scored, the report shows "İncelemede" with a correct history (version 1, methodology 0.8, no rating).
- **Done by Claude as the editor role through the database (not clicked in the panel):** B2/B3 data (clubs, match, link, draft session), C2–C7 scoring of 3 criteria, 3 observations, draft → in_review → completed, D1–D3 draft report through `create_scout_report_bundle` and move to review. Result: evidence grade and general rating are empty (no full-match confirmation, coverage under 80%), as designed; no invented numbers.
- **Not tested in a browser:** the scoring form and the observation form clicks, error-message display for rejected completions (C4, C6), the correction-draft flow end to end, section F (offline / two windows), and all of section E (publish, public page, archive), which is deliberately postponed: a published report cannot be deleted (verified on live: published report → session → player chain is undeletable), so a publish test would leave a permanent record until the erasure decision.
- **Findings:** (1) the login error is Supabase's English text ("Invalid login credentials"); (2) "Yönetici erişimi doğrulandı" is a fixed message shown to editors too and the panel does not show the role; (3) completing a session needs a rationale on all 37 criteria rows, heavy for a scout (a bulk "not observed" option could help); (4) the plan lacked two required fields (main position, clubs), fixed in the plan; (5) the published-report permanence above.
- **Open test data:** the `ZZ-TEST` session is completed (cannot be deleted without reopening it) and the report is in review (deletable only as a draft: move it back to draft first). Cleanup is possible; no public record exists.

## 42. Login message and role display (28 November 2026)

From the browser test findings (§41): the login error is now Turkish ("E-posta veya şifre hatalı..."; also unconfirmed e-mail, rate limit and network cases), and the panel shows the real role ("Oturum: <e-posta> · Rol: Editör/Yönetici") instead of the fixed "Yönetici erişimi doğrulandı" text that editors also saw. Helpers are in the `LOGIN-UI` block of `admin.html`, covered by `tests/admin_login_ui.test.mjs` (4 tests; 25 Node tests in total pass). Not yet checked by eye in a browser.

## 43. Shared rationale for unscored criteria (2 December 2026)

Browser test finding 3 (a scout must write a rationale on all 37 criteria rows): the scoring panel now has a "Toplu gerekçe" field and an "Boş gerekçeleri doldur" button. It copies one shared reason into every criterion that is set to N/E or N/A and has an empty rationale; scored criteria and rationales already written are never touched, nothing is saved until the scout presses "Puanları kaydet", and completed or locked sessions are refused. The database rules are unchanged (every row still needs a rationale before completion). Logic is `bulkRationaleUpdates` (`BULK-RATIONALE` block), covered by `tests/admin_bulk_rationale.test.mjs` (4 tests; 29 Node tests pass). Not checked by eye in a browser.

## 44. Player erasure (2 December 2026)

Decision (delegated by the owner, "whichever is most sensible"): hard erasure rather than anonymisation. Anonymisation would leave identity traces in free text and in the append-only report snapshots, and the history guards block editing those anyway; erasure satisfies both readings of a deletion request. Migration `20261202111949_player_erasure` (applied live): `public.erase_player(player_id, confirm_name)` is admin-only and deletes the player's reports, report versions, report/session links, sessions, scores, observations, session videos, player-match links and the player, in one transaction; matches, clubs, videos and rubrics stay. A data-less row (counts and time) goes to `player_erasure_log` (admin-readable). The five history guards allow deletes only through `private.erasure_active()`: true only when the transaction flag `vel.erasure` is on **and** the current user is not an API role, so a user cannot forge the flag (tested). Rolled-back live test before applying: 13/13 (editor blocked, anonymous blocked, forged flag blocked for report and session, wrong name, unknown player, full chain erased including a published report and a locked session, bystander player untouched, log row, guards still on afterwards). The same test runs in CI on a clean database (`supabase/tests/player_erasure_test.sql`); baseline updated and fingerprint-identical to live (8/8). Panel: admins see "Kalıcı sil" on each player, must type the exact name, and get a count of what was removed (`tests/admin_erase_player.test.mjs`; 32 Node tests pass; the button was not clicked in a browser). Open: legal timing for erasure requests and Supabase backups (checklist Q7).

## 45. Altı geliştirme ve belge güncellemesi (15–26 Aralık 2026)

Ayrıntılı durum tablosu §0'dadır. Kısa kayıt: oyuncu profili yayınlama kuralları (`20261215083500`), herkese açık sayfada dayanak bilgisi ve sınırlamalar (`20261223080000`), rubrik durumu ve pilot uyarısı (`20261224090000`), sabit sürüm ifadelerinin veriye bağlanması, oturum akışının tamamlanması ve gözlem türü (`20261224120000`), rapor anlık görüntüsünde gözlem türleri (`20261225090000`). Her biri için DB testi ve Node testi eklendi; bilerek bozulmuş sürümlerle testlerin hatayı yakaladığı denendi. Hiçbiri GitHub'a gönderilmedi veya canlıya uygulanmadı. `README.md` ve `KURULUM.md` bu duruma göre yeniden yazıldı. Metodoloji, kriterler, ağırlıklar, çıpalar, puanlama hesabı ve `analytical_inference` değeri değiştirilmedi.

### 45a. Rubrik–mevki eşleşmesi veritabanında (26 Aralık 2026)

Regresyonda, eşleşmenin yalnızca panelde denetlendiği görüldü (API ile stoper rubriği kaleci oyuncuya verilebiliyordu). `20261226190000_enforce_session_rubric_position.sql`: `scouting_sessions` üzerinde INSERT ve `player_id`/`rubric_version_id` güncellemelerinde tetikleyici; yalnızca `authenticated`/`anon` için; `centre_back` ↔ `CB` (+ panel ile aynı takma adlar), kayıtsız mevki ve eşleşmesiz grup reddedilir (`23514`). Mevcut oturum ve raporlar değişmedi. Test: `supabase/tests/session_rubric_position_test.sql` (editör ve yönetici ayrı ayrı; 5 bilerek bozulmuş sürüm yakalandı) ve Node testleri (panel ile SQL aynı takma ad listesi). Panelde eşleşmesi olmayan rubrik grupları da artık seçilemez. Hiçbiri GitHub'a gönderilmedi veya canlıya uygulanmadı.
