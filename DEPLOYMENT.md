# Yayınlama, işletme ve geri dönüş (hazırlık belgesi)

**Durum:** Bu belge bir **prosedür taslağıdır**. Hiçbir adım canlı projede çalıştırılmadı; yedekleme/geri yükleme prosedürünün çalıştığı **kanıtlanmadı**.

## 1. Mimari
Statik site (GitHub Pages) + Supabase (Postgres + Auth + PostgREST). Sunucu kodu ve Edge Function yok. Tarayıcı yalnızca publishable anahtarla konuşur; güvenlik veritabanındaki RLS/yetkilerdedir.

## 2. Yapılandırma
- `index.html` ve `admin.html` içinde iki sabit vardır: `SUPABASE_URL`, `SUPABASE_PUBLIC_KEY` (publishable). Ortam değişkeni yoktur; değiştirmek için iki dosyadaki değer elle güncellenir. `service_role`/secret anahtarlar asla konmaz.
- supabase-js sürümü `@2.119.0` olarak sabitlenmiştir (esm.sh). Alt kaynak bütünlüğü (SRI) uygulanmadı; esm.sh bir güvenilir üçüncü taraftır. Daha sıkı bir seçenek: dosyayı depoya koymak (derleme adımı gerektirir; yapılmadı).
- GitHub Pages: Settings › Pages › kaynağı `main` kökü. **Özel alan adı** için DNS CNAME ve "Enforce HTTPS" açılmalı (GitHub Pages HTTPS sertifikasını kendisi verir). Alan adı henüz yapılandırılmadı.
- Önbellek: Pages kısa süreli (`max-age≈600`) önbellek kullanır; yayından sonra eski sayfa birkaç dakika görülebilir. Veri (Supabase) önbelleğe alınmaz.
- Hata kayıtları: ayrı bir hata izleme servisi **yoktur**. Tarayıcı konsolu ve Supabase panelindeki API/Postgres günlükleri kullanılır.

## 3. İlk kurulum (boş Supabase projesi) — canlı onay gerektirir
1. Yeni proje oluştur. **Authentication › Sign In / Providers: "Allow new users to sign up" kapat.**
2. `KURULUM.md` Yol A: `supabase/baseline/01…10_*.sql` dosyalarını sırayla çalıştır (`00_supabase_stubs.sql` **hariç**: yalnızca CI içindir). Baseline rubrik verisini taşımaz; merkez stoper rubriği `20261110174605_create_vel_scouting_sessions_and_rubrics.sql` içindeki `insert` ifadelerindedir. `ci_fixture.sql` ve `integration_seed.sql` canlıda **çalıştırılmaz**.
3. Admin hesabı: Authentication › Users › "Add user" (e-posta + parola, e-postayı onaylı işaretle). Kullanıcının UUID'sini kopyala ve SQL editöründe bir kez: `insert into public.user_roles(user_id, role) values ('<UUID>', 'admin');` Diğer personel yönetim panelindeki "Kullanıcı ve rol yönetimi"nden eklenir.
4. `index.html`/`admin.html` içindeki URL ve publishable anahtarı kontrol et, sayfaları yayınla.
5. Yönetim panelinde "Erişim testlerini çalıştır" ile anon sınırlarını doğrula.

## 4. Mevcut projede migration uygulama — canlı onay gerektirir
1. **Önce yedek al** (bölüm 5) ve uygulanmış migration listesini oku (salt okunur): hangi sürümlerin uygulandığını doğrula.
2. Eksikleri **sırayla, her birini bir kez** uygula (CLI `supabase db push` geçmişi izler; SQL editöründe elle uygulanıyorsa yinelemeyi sen önlemelisin). Eski bir migration'ı sonradan yeniden çalıştırma (sonraki fonksiyonları geri alır).
3. Aşama 5 için kritik: `20261230090000_restrict_public_reads_and_protect_last_admin.sql` (doğum tarihi sızıntısını kapatır).
3b. Herkese açık kulüp/lig/maç sayfaları için: `20261231120000_public_match_context_reads.sql`. Uygulanmadıysa bu sayfalar "veri okunamadı" gösterir; oyuncu sayfaları etkilenmez.
4. Uygulamadan sonra rolsüz bir hesapla `select date_of_birth from players` ile sızıntı kalmadığını doğrula; `KURULUM.md` içindeki salt okunur kontrolleri çalıştır.
5. Tamamlanmayacak oturum riski: `in_review` oturumlarda 20 karakterden kısa N/E–N/A gerekçesi varsa tamamlanamaz (migration 10); önce gerekçeleri uzat.

## 5. Yedekleme ve geri dönüş — **kanıtlanmamış hazırlık**
- Proje planı ve otomatik yedek durumu doğrulanmadı (Free planda otomatik yedek yok olabilir). Bunu panelde Database › Backups'tan kontrol et.
- Mantıksal yedek (öneri, çalıştırılmadı): bağlantı dizesi ile `pg_dump --format=custom --no-owner` (yalnız bilgisayar/CI ortamında; **bağlantı dizesi/parola repoya veya sohbete yazılmaz**). Telefon-only kullanımda bu adım için Supabase panelinin yedek özelliği veya depo dışı bir CI işi gerekir.
- Geri yükleme provası: ayrı bir boş projede (`vel-scouting-restore-test` bu amaçla açılmıştı) `pg_restore` ile yükle, ardından `supabase/baseline/schema_fingerprint.sql` ile şema parmak izini canlıyla karşılaştır ve satır sayılarını doğrula. **Henüz yapılmadı; bu yüzden geri yükleme çalışıyor diye iddia edilmez.**
- Geri dönüş (rollback): migration'lar ileri yönlüdür; geri dönüş = yedekten geri yükleme. Uygulama dosyaları için `main` önceki commit'ine dön (Pages yeniden yayınlar).
- Silme isteği (KVKK/GDPR): `erase_player` yönetici işlemidir; yedeklerde kopya kalabilir (süre/politika kararı açık).

## 6. Yayın öncesi kontrol listesi
- [ ] Açık kayıt kapalı · [ ] Migration 11 uygulandı · [ ] Yedek mevcut ve geri yükleme provası yapıldı · [ ] Anon testi yeşil · [ ] Personel girişi gerçek hesapla denendi · [ ] Alan adı + HTTPS (varsa) · [ ] Kullanıcı onayı (aşağıda).
