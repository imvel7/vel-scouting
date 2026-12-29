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

## 6. Mevcut sınırlar (dürüst durum)
- Veri kapsamı şu an: StatsBomb'un açık örneği. "Tüm ülkeler/ligler" hedefi altyapı olarak mümkündür (genişletilebilir adapter + model), **veri olarak karşılanmış değildir**.
- Kanonik satırlar sonradan kaynak değerleriyle **güncellenmez**; güncel değerler `source_field_values`'ta durur. Kanonik satıra terfi (promote) akışı yapılmadı.
- Oyuncu birleştirme aracı, `countries` tohumu (ülke kodları), federasyon verisi, zamanlanmış çalıştırma (cron/Actions zamanlayıcı) ve sezonluk özet istatistik yapılmadı.
- StatsBomb olay dosyaları hazır istatistik içermez; olay sayarak istatistik üretmek "türetilmiş" olurdu, bu yüzden `player_match_stats` bu kaynakta boştur. Oynama süresi hesaplanmadı.
- Maç tarihi yalnızca gün olarak alınır (kaynaktaki saat dilimi bilinmiyor).
- Canlı Supabase'e uygulanmadı; gerçek hesapla RLS testi yapılmadı.
