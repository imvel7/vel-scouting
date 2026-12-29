# Aşama 3 — Puanlama ve Raporlama Motoru (v1.0)

Dal: `stage3/scoring-reporting-engine` (Aşama 2 dalının üzerine yığılı). Migration: `20261229090000_scoring_engine_integrity.sql`. Baseline: `09_scoring_engine.sql` + değişen `04_functions`, `07_report_functions`. Test: `supabase/tests/scoring_report_engine_test.sql`.

**Kapsam kuralı:** Metodoloji, 37 CB kriteri, ağırlıklar, çıpalar, kanıt derecesi, puan hesabı ve mevcut RLS/gizlilik korumaları değişmedi. Bu aşama yeni özellik değil, mevcut sistemin doğru çalıştığının kanıtlanması ve bulunan hataların kapatılmasıdır.

## 1. İncelenen mimari (değişmeyen kısım)
- Maç başına, kriter başına: değerlendirici oturumlarındaki `scored` satırların ortalaması. Durum: `scored` / `not_applicable` (tüm oturumlar N/A ve gerekçeli) / `not_observed`.
- N/A paydadan ağırlığı çıkarır; N/E ağırlığı paydada tutar (puan sıfır sayılmaz, kapsam düşer).
- Kategori puanı = puanlanan ağırlığın ağırlıklı ortalaması. Genel puan için kanıt derecesi A/B ve her kategoride kapsam ≥ %80 gerekir; aksi halde puan yoktur ("puan yok", tahmin yok).
- Kanıt derecesi A: onaylı tam maç incelemesi + ≥6 ayrı tam maç videosu; B: ≥3; C: ≥1 onaylı tam maç veya herhangi bir klip; aksi null.
- **Rol uygunluğu (role-fit) için onaylı bir sayısal formül metodolojide yoktur.** CB metodolojisi §5 niteliksel "role-fit kontrol profilleri" tanımlar. Bu nedenle sayısal bir role-fit puanı **uydurulmadı**. Rol sonucu niteliksel kalır (ana/alternatif rol, ≥3 maç ve ≥50 karakterlik gerekçe). Genel puana rol uygunluğu eklenmez. Bu bir **mimari boşluktur**, hata değildir.

## 2. Doğrulanan hatalar ve çözümleri
| # | Bulgu (Aşama 1/2 şemasında yerelde yeniden üretildi) | Çözüm |
|---|---|---|
| F1 | Aynı değerlendirici aynı oyuncu-maç + rubrik için iki oturum açabiliyordu; maç ortalamasında çift ağırlık. | Tetikleyici `scouting_sessions_validate_unique_evaluator` (tüm roller, 23505). Mevcut satırlara dokunulmaz. |
| F2 | Editör, oturumu olan rubriğin kriter ağırlığını ve durumunu değiştirebiliyordu (33→1, durum→retired); geçmiş raporlar yeniden hesaplanamaz hale geliyordu. | Kullanımda veya taslak dışı rubriğin tanım/kategori/kriter değişikliği engellenir (55000). Durum yalnızca yönetici ve yalnızca ileri (draft→pilot/active/retired, pilot→active/retired, active→retired). Kullanılmamış taslak düzenlenebilir. |
| F3 | N/E ve N/A gerekçesi yalnızca boş olmamalıydı (1 karakter kabul). | Tamamlamada ≥20 karakter. **20 bir mühendislik varsayılanıdır, metodoloji onaylı bir eşik değildir.** |
| F4 | Rapor anlık görüntüsündeki `criterion_scores`, `rubric*`, `sessions` istemciden geliyordu (doğrulanmamış). | Sunucu kurar, istemcinin gönderdiği aynı anahtarları ezer. |

## 3. Anlık görüntü şeması v2 (sunucu kurar)
`snapshot_schema_version`=2, `rubric` (oluşturma anındaki durumla), `rubric_categories`, `rubric_criteria` (çıpalar dahil), `sessions`, `criterion_scores` (her değerlendiricinin durum/puan/gerekçesi), `rater_comparison`, `distinct_evaluators`, `reliability_evidence`, `supporting_data` (Aşama 2 kadro/olay, `source_key` ve lisans durumu ile, "kaynak bildirimli" olarak etiketli), `limitations` (belirlenimci kodlar: rubric_not_active, fewer_than_three_matches, single_evaluator, evidence_grade_not_assigned / evidence_grade_c_limited, general_rating_withheld, criteria_not_observed, criteria_not_applicable, non_observed_records_present, no_source_reported_match_data). Eski rapor sürümleri yeniden yazılmaz ("kayıtlı değil" kalır); sürümler eklemeli kalır.

## 4. Değerlendiriciler arası güvenilirlik
Yalnızca **fark altyapısı** vardır: `public.session_rater_comparison(player_match_id)` (yalnızca staff) kriter başına min/maks/aralık ve uygulanabilirlik uyuşmazlığını döndürür. Kappa/ICC veya eşik **hesaplanmaz**. Durum: tek değerlendirici / iki değerlendirici (yalnızca operasyonel prova) / üç veya daha fazla (istatistik hesaplanmadı). 0,60/0,75/±2/%70-80-90 değerleri onaylı ölçüt değildir; kullanılmadı. Güvenilirlik çalışması için ≥3 bağımsız değerlendirici gerekir; simülasyon veya sahte sonuç yoktur.

## 5. Çalışan / yalnızca mimari / eksik
**Yerelde test edilerek çalışan (PostgreSQL 16; CI sonucu PR'da):** puan hesabı (N/E–N/A, çok değerlendirici, çok maç) ve sunucu kurulu anlık görüntü; istemci kurcalamasının ezilmesi; kanıt yokken puan üretmeme; eklemeli geçmiş; çift oturum engeli; rubrik değişmezliği ve durum yetkisi; N/E–N/A gerekçe kapısı; karşılaştırma fonksiyonu ve anon erişim reddi. Bozucu (mutation) denemeleri: çift oturum tetikleyicisi, rubrik koruyucuları, 20 karakter kapısı ve "istemci anlık görüntüsü kazanır" değişikliği testlerde yakalandı.
**Yalnızca mimari / tasarım:** kaynak→kanonik profil terfi akışı, güvenilirlik istatistiği.
**Eksik:** sayısal role-fit puanı (metodolojide yok), oyuncu birleştirme akışı, zamanlanmış güncelleme, gerçek Supabase üzerinde doğrulama, 12 bölümlü rapor için arayüz (Aşama 4).

## 6. Etki ve sıra bağımlılığı
- Migration 5, 7 ve 8'e bağlıdır (7'nin fonksiyon gövdesi, 8'in Aşama 2 tabloları `supporting_data` için).
- `in_review` durumunda kısa N/E/N/A gerekçesi olan mevcut oturumlar tamamlanamaz; gerekçe uzatılmalıdır. Mevcut tamamlanmış oturumlar ve eski rapor sürümleri değişmez.
- Canlıya uygulanmadı; canlı veritabanı durumu doğrulanmadı.
