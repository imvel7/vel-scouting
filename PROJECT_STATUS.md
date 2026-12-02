# Vel Scout – Proje durumu ve devir notu (2 Aralık 2026)

## Çalışan ürün akışı (canlı)
Personel girişi (Supabase Auth, roller: yönetici/editör) → oyuncu, kulüp, maç, oyuncu-maç bağlantısı → scouting oturumu →
37 kriterli merkez stoper rubriğiyle kriter bazlı puanlama (puan 1–10, N/E, N/A, gerekçe, zaman damgalı gözlem) →
oturum incelemeye alma ve tamamlama → tek veya çok maçlık kanıta dayalı rapor taslağı → incelemeye alma →
yönetici yayını/arşivi → rapor geçmişi, metodoloji sürümü ve düzeltme taslağı zinciri → herkese açık sayfa (yalnızca yayınlanmış).

## Güvenceler (veritabanı seviyesinde, testli)
- Tüm tablolarda RLS; yayın ve arşiv yalnızca yönetici; yayınlanmış raporun içeriği ve kanıt derecesi değişmez; sürümler eklemeli.
- Oturum durum yolu ve tamamlama kuralları veritabanında zorunlu (API rolleri için); puanlı satır puansız olamaz.
- Rapor yalnızca rapor fonksiyonuyla oluşur; kanıt derecesi ve genel puan sunucuda hesaplanır, elle girilemez.
- Eksik veri uydurulmaz (genel puan yoksa "puan yok"). Genç oyuncu kişisel verisi herkese açık değildir.
- CI: veritabanı baseline'ı boş PostgreSQL'e kurulup 5 geri alınan güvenlik testi çalışır; yönetim paneli mantığı 29 Node testiyle; herkese açık sayfa için gizlilik ve gizli anahtar kontrolü; Afriskaut probe'ları yalnızca toplu çıktı, 5'ten az kayıtta bastırma.
- Denetlendi: canlı güvenlik uyarısı yalnızca "sızmış şifre koruması kapalı" (Supabase planına bağlı özellik).

## Gerçek kullanıcıyla doğrulananlar
Editör hesabıyla tarayıcıda: giriş/çıkış/kilit, oyuncu kaydı, rapor listesi ve geçmişi, editörde yayın/arşiv düğmesinin olmaması.
Veritabanı rolüyle: puanlama, gözlem, tamamlama, rapor oluşturma. Ayrıntı: ROADMAP §41.

## Bilerek bitirilmeyenler (proje sahibinin kararı gerekiyor)
1. **Oyuncu silme (yapıldı, 2 Aralık 2026)**: yönetici, panelde "Kalıcı sil" ile bir oyuncuyu raporları, sürümleri, oturumları, puanları, gözlemleri ve maç bağlantılarıyla birlikte siler; adı aynen yazarak onaylar. Geride yalnızca sayılardan oluşan kimliksiz bir kayıt kalır (`player_erasure_log`). Maçlar, kulüpler, videolar ve rubrikler paylaşılan kayıt olduğu için kalır. Hukuki cevap (kontrol listesi Q7) yine de proje sahibine aittir: silme hızı ve yedeklerin durumu (Supabase yedekleri silinen veriyi bir süre tutabilir) ayrıca değerlendirilmelidir.
2. **Genç oyuncu verisi** (Afriskaut ve benzeri): hukuki sorular Q1–Q8 ve kapılar G1–G6 (`vision/afriskaut_open_data/YOUTH_DATA_COMPLIANCE_CHECKLIST.md`). Gerçek genç oyuncu verisi, kapı G5 geçilmeden Supabase'e girmez.
3. **Diğer altı mevki rubriği**: çıpalar TASLAK (`methodology/VEL_*_SCORING_ANCHORS_v1.0.md`). Uzman onayı veya hakemler arası kalibrasyon (`..._CALIBRATION_PROTOCOL_v1.0.md`) olmadan canlıya alınmaz. Şu an canlıda yalnızca merkez stoper rubriği var.
4. **Gerçek maç ve video erişimi**: videolar yalnızca bağlantı olarak tutulur; yükleme/barındırma/otomatik işleme yoktur ve eklenmeyecektir. Gerçek scouting için scout'un maçı yasal yoldan izlemesi gerekir.
5. **Sızmış şifre koruması**: Supabase planı yükseltilirse panelden açılır.

## Teknik borç (küçük)
Tarayıcıda elle denenmeyenler: puanlama ve gözlem formlarının tıklanması, reddedilen tamamlamada hata mesajı, toplu gerekçe düğmesi, ağ kesintisi (ROADMAP §41–43). Yayın testi (silme artık mümkün olduğundan `ZZ-TEST` verisiyle yapılabilir, sonra silinir). Her yeni migration `supabase/baseline/` ile birlikte güncellenmeli.

## Nasıl devam edilir
`ROADMAP.md` §29–43 son çalışmaların ayrıntısını, `supabase/baseline/README.md` veritabanı yeniden kurulumunu, `pilot/VEL_STAFF_BROWSER_TEST_PLAN_v1.0.md` tarayıcı test planını anlatır. Kurallar: canlı veritabanında önce geri alınan test, sonra migration; küçük testli PR; CI geçmeden birleştirme yok; gizli anahtarlar koda girmez.
