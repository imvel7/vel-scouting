# Aşama 4 — Platform arayüzü ve kullanıcı deneyimi (v1.0)

Dal: `stage4/platform-ui` (Aşama 3 dalının üzerine yığılı). Mimari korundu: statik `index.html` + `admin.html`, supabase-js (sürümü sabit), yeni teknoloji yok. Veritabanı, migration ve RLS **değişmedi**.

## Herkese açık site (`index.html`)
- Marka: mevcut kimlik (koyu zemin, turkuaz vurgu, "V" işareti) korundu; ana sayfa, platform özellikleri, metodoloji, hakkında, kurumsal footer.
- Veri: yalnızca yayınlanmış `players` (+ gömülü `clubs`), yayınlanmış `scout_reports` ve `public_report_basis()`. Doğum tarihi, gözlem, kriter puanı, rapor anlık görüntüsü anonim role kapalıdır ve çekilmez (gizlilik testi korundu).
- Keşif: ad/kulüp/ülke arama; ülke, mevki, ayak, kulüp, değerlendirme durumu, kanıt düzeyi filtreleri ve sıralama. Seçenekler yalnızca veride bulunan değerlerden üretilir. **Yaş ve lig filtresi yoktur**: herkese açık veride doğum tarihi ve lig bilgisi bulunmaz; sahte filtre eklenmedi.
- Oyuncu profili (`#/oyuncu/<uuid>`): temel bilgiler, kulüp, mevki, ayak, boy, puanlama özeti, yayınlanmış raporlar (genel puan, kanıt düzeyi, rol, güçlü yönler, gelişim alanları, dayanak, kayıt türleri, N/E–N/A açıklaması, pilot uyarısı, sınırlılıklar). Veri olmayan alanlar "Veri mevcut değil" der. Sayısal role-fit puanı üretilmez.
- Durumlar: yükleniyor (iskelet), boş, filtre sonucu yok, hata + "Tekrar dene", ağ kesildi bandı, profil bulunamadı, geçersiz adres.
- Erişilebilirlik: içeriğe geç bağlantısı, odak halkası, aria-live durumları, `prefers-reduced-motion`, odak yönetimi.
- Kayıt: herkese açık kayıt akışı **yok** (hesaplar yönetici tarafından açılır); sayfada bu açıkça yazılır.

## Yönetim paneli (`admin.html`)
Mevcut akışlar (oyuncu, kulüp, maç, oturum, puanlama, rapor üretme/inceleme/yayın/arşiv, geçmiş) değişmedi. Eklenenler:
- **Rapor ayrıntısı** (personel): Aşama 3 anlık görüntüsünden kategori ve kriter sonuçları, her değerlendiricinin durumu/puanı/gerekçesi, N/E ve N/A ayrı gösterim, değerlendirici farkları, sınırlılıklar, kaynak bildirimli veri sayıları, rubrik durumu (oluşturulduğu anda). Aşama 3 öncesi sürümlerde olmayan veri uydurulmaz.
- **Veri çelişkileri ve içe aktarma**: `data_conflicts` listesi, kaynak değerleri yan yana, gerekçeli (≥10 karakter) çözüldü/yok say kararı (RLS: yalnızca personel; değişen satır sayısı kontrol edilir). Karar profildeki değeri değiştirmez. Son içe aktarma çalıştırmaları.
- **Kullanıcı ve rol yönetimi** (yalnızca yönetici): rol listesi, rol değiştirme, yetki ekleme/kaldırma (UUID ile), kendi rolünü değiştirememe (arayüzde). Asıl koruma `user_roles` RLS politikasıdır (yalnızca yönetici).
- Mobil: "Hızlı gezinme" menüsü, dokunma hedefleri, taşma yok (390 px).

## Test durumu
- Node: 84 test (yeni: `public_discovery` 6, `admin_staff_insight` 7; iki kablolama testi yeni rapor kartına uyarlandı, korunan davranış aynı).
- Gerçek Chromium (Playwright), Supabase istemcisi **sahte** ile: genel site (masaüstü + 390 px; filtreler, profil, bulunamadı, geçersiz kimlik, hata durumu, XSS yükü kaçırıldı) ve yönetim paneli (yönetici/editör rolleri, rapor ayrıntısı, çelişki kararı, rol değişikliği, mobil). Bu denemeler CI'da çalışmaz ve gerçek Supabase'e bağlanmadı.

## Çalışan / yalnızca arayüz / eksik
**Çalışan (kod + test):** yukarıdaki ekranlar sahte istemciyle ve birim testleriyle doğrulandı; veritabanı kuralları Aşama 1–3 testlerindedir.
**Doğrulanmadı:** gerçek Supabase ile tarayıcıda uçtan uca kullanım (canlı proje doğrulanmadı), esm.sh üzerinden gerçek supabase-js yüklemesi, ekran okuyucu denemesi.
**Eksik:** oyuncu geçmişi/maç geçmişi/istatistik sayfaları (herkese açık veri yok), kaynak→profil aktarım ekranı, oyuncu birleştirme ekranı, rol yönetiminde e-posta gösterimi (auth.users okunamaz), herkese açık kayıt, lig ve yaş filtresi.
