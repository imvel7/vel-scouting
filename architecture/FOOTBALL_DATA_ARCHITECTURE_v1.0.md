# Futbol veri altyapısı (Aşama 2) — mimari, kaynaklar, lisans sınırları

Tarih: 28–29 Aralık 2026. Durum: kodda ve yerel testte; CI sonucu PR'da; **canlı Supabase'e uygulanmadı**.
Aşama 3 (puanlama/rapor motoru) bu çalışmanın kapsamı dışındadır ve başlatılmadı.

## 1. Tasarım ilkeleri
- **Eklemeli:** mevcut hiçbir tablo, sütun, politika veya fonksiyon değişmedi. Tek mevcut tabloya dokunan şey `players` üzerindeki silme tetikleyicisidir (aşağıda, silinen oyuncunun geri gelmesini önler).
- **Kaynak izlenebilir:** her satır hangi kaynaktan ve hangi içe aktarma çalışmasından geldiğini taşır.
- **Sessiz üzerine yazma yok:** bir kaynağın bildirdiği değer `source_field_values`'a kaynak ve zamanla yazılır. Kanonik satırlar (`players`, `clubs`, `matches`…) yalnızca yeni kayıt oluşurken doldurulur. İki kaynak çelişirse `data_conflicts` iki değeri de saklar; çözüm değeri silmez.
- **Uydurma yok:** `stat_origin` yalnızca `provider_reported` olabilir (CHECK). İstatistik sağlayıcı vermediyse tablo boş kalır. Oynama süresi, kaynakta yoksa hesaplanmaz.
- **Gizlilik:** tüm yeni tablolarda RLS açık, `anon` erişimi yok, personel yalnızca okur. İçe aktarılan oyuncular `draft` açılır; doğum tarihi `players`'a değil yalnızca personele açık `source_field_values`'a yazılır. İçe aktarma kimliği API'den çağrılamaz (`private.ingest_batch`, `anon`/`authenticated` için EXECUTE kapalı).

## 2. Yeni tablolar (14 + 6 + 1 görünüm)
| Alan | Tablolar |
|---|---|
| Referans | `countries`, `federations`, `competition_details`, `club_details`, `competition_seasons`, `teams` (mevcut `clubs`/`competitions`/`seasons`/`matches`/`players` yeniden kullanıldı) |
| Kaynak ve lisans | `data_sources` (tür, erişim yöntemi, lisans durumu, atıf, yeniden yayın, genel gösterim, reşit olmayan verisi, güvenilirlik katmanı, entegrasyon durumu) |
| İçe aktarma kayıtları | `ingestion_runs`, `ingestion_errors` |
| Kimlik eşleştirme | `source_entity_links` (kaynak kimliği → kanonik kayıt; gerçek FK'ler), `player_identity_candidates` (insanın karar vereceği olası kopyalar) |
| Kaynak değerleri ve çelişki | `source_field_values`, görünüm `current_source_field_values`, `data_conflicts`, `data_conflict_values` |
| Maç verisi | `lineup_entries`, `match_events` (gol, kendi kalesine gol, penaltı golü, sarı/ikinci sarı/kırmızı kart, oyuncu değişikliği), `player_match_stats`, `team_match_stats` |
| Kariyer | `player_team_history` |
| Güvenlik | `source_ingest_suppressions` |

Yaş grupları ve cinsiyet `competition_details`, `teams` ve `club_details` üzerinden taşınır; mevcut `matches.age_category` korunur.

## 3. Kimlik eşleştirme kuralları (`private.ingest_batch`)
1. Aynı kaynağın aynı dış kimliği her zaman aynı kanonik kayda gider (benzersiz kısıt).
2. Oyuncu: normalize ad (büyük/küçük harf, aksan, `ı`/`ß`) **ve** doğum tarihi tam eşleşir **ve** tek aday varsa → `auto_exact` bağlantı.
3. Aksi halde yeni `draft` oyuncu oluşur ve ad benzer adaylar `player_identity_candidates`'a `pending` yazılır. **Otomatik birleştirme yoktur**; birleştirme aracı bu aşamada yapılmadı.
4. Kulüp ve lig: normalize ad (+ülke) tek adayla eşleşirse `auto_probable`, birden çoksa yeni kayıt + uyarı. Maçlar yalnızca dış kimlikle bağlanır, tahmin edilmez.
5. Ad yazım farkları (ör. `Ömer Çelik` / `OMER ÇELİK`) çelişki sayılmaz; uyruk gibi diğer alanlardaki farklar sayılır.

## 4. Hata ve kaynak yönetimi
- Her kayıt kendi alt işleminde çalışır: kötü kayıt `ingestion_errors`'a yazılır, diğerleri etkilenmez; çalışma `partial` olur.
- Şekli bozuk toplu veri hiç çalışma kaydı bırakmadan reddedilir. Kaynak erişilemezse yükleyici `failed` çalışma kaydı yazar; başka kaynakların verisine dokunulmaz.
- Ağ katmanı yalnızca geçici hataları (ağ, 408/425/429/5xx) sınırlı sayıda ve artan beklemeyle yeniden dener; 4xx yeniden denenmez; yalnızca https.
- Aynı yük ikinci kez yüklenince hiçbir satır eklenmez/değişmez (`created=0`).
- **Silme güvenliği:** bir oyuncu silinince (ör. `erase_player`) kaynak kimlikleri `source_ingest_suppressions`'a (yalnızca kimlik, kişisel veri yok) yazılır; sonraki içe aktarma kişiyi sessizce yeniden oluşturmaz. Yönetici satırı silerek yeniden içe aktarmaya izin verebilir.

## 5. Veri kaynakları ve sınıflandırma
Katman (A–D), Vel Scout'un kendi değerlendirmesidir; sağlayıcı iddiası değildir. Belirtilmeyen her şey `unknown`/`unrated`.

| Kaynak | Tür / erişim | Kapsam | Lisans ve sınır | Durum |
|---|---|---|---|---|
| StatsBomb Open Data | açık veri, herkese açık dosya | Seçili yarışma/sezonlar (tüm ülke/lig değil); olay, kadro, maç | Yayıncı araştırma/analitik amaçlı olduğunu söylüyor, paylaşımda atıf istiyor. Vel Scout için ticari lisans **yok**; herkese gösterim/yeniden yayın kapalı | **Bağlı (adapter çalışıyor)**; gerçek veri kanıtı CI'da |
| Afriskaut Dynasty Scouting League 2024 | açık veri, dosya | Tek Nijerya genç ligi (bildirilen yaş 16–19) | Yayıncı Apache-2.0 bildiriyor; bu oyuncu/veli rızasını kapsamaz. Gizlilik/koruma incelemesi olmadan genel kullanım yok | Ayrıştırıcılar var (`vision/`), veritabanı adapter'ı **yok** |
| Openplay | API, yalnızca kalıcı olmayan prob | Bir sezon proba | Şartlar burada incelenmedi | Bağlı değil |
| Resmî federasyonlar, lig/kulüp siteleri, FIFA/UEFA | çoğu kez yalnızca web sayfası | Kaynağa göre değişir | Her biri için kullanım şartı ayrıca incelenmeli; kazıma varsayılan olarak **yapılmaz** | Bağlı değil; erişim/izin yok |
| Lisanslı sağlayıcılar (ücretli API) | sözleşme + anahtar | Genelde geniş | Ücretli; lisans ve yeniden yayın sözleşmeye bağlı | Bağlı değil; anahtar/sözleşme yok |

`data_sources` kaydı bu bilgileri taşır ve CHECK ile "genel gösterim yalnızca yeniden yayın açıkça `yes` ise" kuralını zorlar. Kayıt tohumu: `supabase/seeds/020_data_sources_registry.sql`. Ücretli bir hizmet ücretsiz gösterilmez; erişimi olmayan kaynak `not_connected` kalır ve veri üretilmez.

## 6. Durum ayrımı: çalışan / yalnızca mimari hazır / eksik
Kanıt sütunu: **CI** = GitHub Actions'ta çalıştı, **Yerel** = yalnızca yerel PostgreSQL 16 testi, **—** = kanıt yok.

| Alan | Gerçekten çalışan | Yalnızca mimari olarak hazır | Eksik (yapılmadı) |
|---|---|---|---|
| Veri modeli, RLS | Tablolar, kısıtlar, RLS, yetkiler (**CI**: 13/13 SQL testi) | — | Gerçek Supabase hesabıyla RLS testi, canlıya uygulama |
| Oyuncu kimliği | Kaynak kimliği→oyuncu bağlantısı; ad+doğum tarihi tam eşleşmede `auto_exact`; belirsizde yeni `draft` oyuncu + `pending` aday; personel bağlantıyı `manual_confirmed`/`rejected` işaretleyebilir ve adayı `same_person`/`different_person` olarak karara bağlayabilir (**CI**) | — | **Birleştirme akışı yok:** `same_person` kararı hiçbir şeyi birleştirmez, yalnızca karar kaydıdır. Çift oyuncu satırı elle çözülmek zorundadır. `rejected` bağlantı, aynı dış kimliğin otomatik yeniden bağlanmasını engeller (benzersiz kısıt; içe aktarma o kaydı hata olarak loglar, sessizce geçmez) |
| Kaynak değeri → kanonik profil | Kaynak değerleri kaynak/zamanla saklanır, çelişki kaydı açılır (**CI**) | Aşağıdaki tasarım (7. bölüm) | **Aktarım akışı yok:** hiçbir kaynak değeri `players`, `clubs`, `matches` sütunlarına otomatik veya elle aktarılmıyor (yalnızca kayıt ilk oluşurken ad/skor vb. yazılır) |
| Veri güncelleme | Aynı yükün tekrar yüklenmesi satır eklemez; değişen kadro/istatistik güncellenir ve `updated` sayılır (**CI**: 321 → ikinci çalıştırmada 321 `unchanged`; güncelleme yolu **Yerel/SQL testi**) | `ingestion_runs.status`, `connected_scheduled` durumu | **Zamanlanmış çalıştırma yok** (cron/Actions `schedule`, hedef veritabanı sırrı, bildirim yok). Canlı veritabanına yükleme yapılmadı. Kanonik satırlar kaynak değişince güncellenmez |
| Hata yönetimi | Kayıt bazlı izolasyon, `partial`/`failed` çalışma kaydı, sınırlı yeniden deneme (**CI**: birim + SQL) | — | Uyarı/izleme paneli, otomatik yeniden çalıştırma |
| Kaynak entegrasyonları | **StatsBomb Open Data**: gerçek dosyalar → PostgreSQL 17 test veritabanı (**CI**) | `data_sources` kayıtları (Afriskaut, Openplay) | Afriskaut DB adapter'ı; federasyon/lig/kulüp siteleri, FIFA/UEFA, lisanslı API'ler (erişim/izin/anahtar yok) |
| İstatistikler | Tablolar ve "yalnızca sağlayıcı bildirimi" kuralı (**CI**) | `player_match_stats`, `team_match_stats` | StatsBomb için veri yok (olay sayarak üretmek türetme olurdu); başka sağlayıcı bağlı değil |
| Kariyer geçmişi | — | `player_team_history` + `team_history` bölümü | Bunu dolduran gerçek kaynak yok |
| Ülke/federasyon | — | `countries`, `federations` tabloları | Tohum veri/kaynak yok; `country_id` şu an boş kalır |

### StatsBomb kanıtı ve sınırı (korunmuştur)
- **Kanıt (CI, PR #98):** 2022 Dünya Kupası'ndan 3 gerçek maç: 321 kayıt oluştu, 0 reddedildi; ikinci çalıştırmada 321 kayıt `unchanged`; gol olayları listelenen skoru yeniden üretti; oyuncular `draft`; `players.date_of_birth` boş.
- **Kanıtlanmayan:** ağ kesintisi gerçek ortamda denenmedi (yeniden deneme yalnızca birim testinde sahte hatalarla sınandı); CI'daki "kaynak hatası" adımı bulunmayan maç kimliğiyle `failed` kaydı yazmayı sınar; büyük hacim, çok sezon ve diğer yarışmalar denenmedi.
- **Lisans:** araştırma/analitik amaçlı açık veri, atıf gerekir; Vel Scout için ticari lisans yok; herkese gösterim ve yeniden yayın kapalı (`public_display_allowed=false`).

## 7. Kaynak değerinin kanonik profile aktarımı (TASARIM — uygulanmadı)
Amaç: hiçbir değer kaynağından kopmadan ve çelişkiyi örtmeden `players` gibi kanonik tabloya geçsin.
1. **Yalnızca yönetici** çağırabilen bir fonksiyon (ör. `promote_source_value(entity_type, entity_id, field_name, source_field_value_id)`); `anon`/editor çağıramaz.
2. Alan **beyaz liste**siyle sınırlı (ad, uyruk, ana mevki, ayak, boy). Doğum tarihi için ayrıca doğrulama düzeyi ve (reşit olmayan oyuncuda) gizlilik incelemesi şartı.
3. Alanın **açık çelişkisi** varsa önce çelişki çözülmeli; çözümde hangi kaynak değerinin seçildiği kaydedilir.
4. Yazılan değer, seçilen `source_field_values` satırına bağlı bir **denetim kaydıyla** (kim, ne zaman, eski değer, yeni değer) tutulur; geri alınabilir.
5. `players` üzerindeki mevcut korumalar (durum geçişi, silme, yayın) olduğu gibi çalışır; terfi yayın durumunu değiştirmez.
Bu akış Aşama 3'ün raporlama temeli için gereklidir ama bu PR'da **yoktur**; başka bir onaylı adımda ayrıca yapılmalıdır.

## 8. Diğer sınırlar
- Veri kapsamı: şu an yalnızca StatsBomb'un açık örneği. "Tüm ülkeler/ligler" hedefi altyapı olarak mümkündür, **veri olarak karşılanmamıştır**.
- Oynama süresi hesaplanmadı; maç tarihi yalnızca gün olarak alınır (kaynakta saat dilimi yok).
- Canlı Supabase'e uygulanmadı.

## 9. İnceleme düzeltmesi (29 Aralık)
Son kontrolde bir **kritik hata** bulundu ve düzeltildi: `players` üzerindeki silme tetikleyici fonksiyonu yetkisiz çalıştığı için personelin (editor) oyuncu silmesi `permission denied for table source_ingest_suppressions` ile başarısız oluyordu (Aşama 1 şemasında çalışıyordu). Fonksiyon `SECURITY DEFINER` yapıldı, regresyon testi eklendi (fonksiyondan `SECURITY DEFINER` kaldırılınca test başarısız olur — doğrulandı).
