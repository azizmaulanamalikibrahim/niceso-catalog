# CHANGELOG v2 - NICESO CATALOG

## File yang diubah / ditambah
| File | Status | Isi |
|---|---|---|
| `www/index.html` | DIUBAH | Semua perubahan aplikasi (scanner, populer, favorit, sidebar, login, dashboard admin) |
| `migration_v2.sql` | BARU | Tambahan database (jalankan 1x di Supabase SQL Editor) |
| `CHANGELOG_v2.md` | BARU | File ini |

Tidak diubah: `capacitor.config.json`, `package.json`, `.github/workflows/build.yml`, `schema.sql`, `config.js`, tab bar bawah, database/backend (tetap Supabase).

## Cara memasang (urut)
1. Supabase -> SQL Editor -> New query -> tempel isi `migration_v2.sql` -> Run. (Aman diulang. Tidak menghapus data.)
2. GitHub: ganti `www/index.html` dengan versi baru, tambahkan `migration_v2.sql` -> commit.
3. Actions -> Build APK -> Run workflow -> unduh APK.
4. Buka Dashboard Admin -> Pengaturan -> "Status fitur database" harus tertulis **Aktif**.

Aplikasi tetap jalan walau langkah 1 belum dilakukan; fitur baru yang butuh database (populer berbasis aktivitas, analitik, pengguna, urutan kategori, barcode tambahan) akan nonaktif dan menampilkan petunjuk.

## Perubahan per bagian
1. **Scanner**: BarcodeDetector (EAN-13/8, UPC-A/E, Code 128) -> cadangan ZXing; satu stream kamera (1280x720), satu proses deteksi, jeda 120 ms; indeks SKU/barcode di memori (pencocokan instan, nol di depan dinormalkan); barcode sama diabaikan 2,5 dtk; kotak + garis pindai, kotak hijau saat berhasil; senter & ganti kamera (muncul hanya bila didukung); barcode tidak ditemukan -> panel info + "Pindai lagi" + "Cari manual"; kamera berhenti saat tutup / pindah tab / app ke latar belakang. Hasil tampil di daftar pencarian, detail tidak otomatis terbuka.
2. **Produk populer**: tabel `product_activity`, fungsi `log_activity` (antrean, kirim tiap 3 dtk, anti-duplikat 30 dtk di HP dan server), `popular_products(days)`. Skor = pencarian x1 + klik x2. Filter 7 hari / 30 hari / sepanjang waktu di halaman "Produk Populer". Data lama `product_views` ikut dihitung di "sepanjang waktu".
   - Pencarian yang dicatat: hasil scan yang cocok, dan pencarian ketik (setelah berhenti mengetik, min. 3 huruf, hasil <= 5 produk).
3. **Ikon favorit**: kartu beranda disamakan dengan tab Favorit (32 px, ikon 18 px, garis 2); animasi pop saat tambah, mengecil saat hapus. Logika favorit tidak diubah.
4. **Logo sidebar**: memakai `icon-logo.png` (square), `object-fit: contain`, 52x52.
5. **Profil & login**: tab bar tetap tampil saat admin login; Dashboard Admin dibuka dari Profil; ikon mata; "Ingat Saya" (aktif = localStorage, nonaktif = sessionStorage, password tidak pernah disimpan); logout menghapus sesi; pantau sesi tidak valid (SIGNED_OUT -> keluar dari dashboard); tombol loading + animasi fade/slide-up + kartu bertahap.
6. **Dashboard admin**: Overview, Produk, Kategori, Produk Populer, Analitik, Pengguna, Pengaturan. Sidebar permanen >= 900 px, geser buka/tutup di HP. Header: logo square, judul, nama admin, tanggal, status koneksi, keluar.
7. **Responsif**: diuji lebar 390 px dan 1280 px, tanpa overflow horizontal.

## Perubahan database (migration_v2.sql)
- Tambah kolom: `categories.sort_order`, `categories.priority`, `products.barcode`.
- Tambah tabel: `product_activity` (hanya admin yang bisa membaca; penulisan lewat fungsi), `product_views` (jika belum ada).
- Tambah fungsi: `log_activity`, `popular_products`, `admin_overview`, `admin_activity_daily`, `admin_list_users`, `admin_set_role` (cek `is_admin()`; tidak bisa mencabut admin diri sendiri / admin terakhir).

## Catatan jujur
- "Total produk aktif": tabel produk tidak punya kolom aktif/nonaktif, jadi kartu yang ditampilkan adalah **Produk Promo Aktif**. Tidak ada data dummy.
- "Total produk favorit": favorit tersimpan di HP masing-masing. Setelah migrasi, tiap tambah/hapus favorit dicatat; angka yang tampil hanya mencakup favorit sejak migrasi.
- Tanggal grafik memakai zona waktu Asia/Jakarta.

## Status pengujian
| Fitur | Status |
|---|---|
| Syntax JavaScript, tidak ada error console (kecuali file yang dibuat saat build) | BERHASIL (browser headless, Supabase & kamera disimulasikan) |
| Scanner: ditemukan / tidak ditemukan / barcode berulang / UPC-A vs EAN-13 / kamera berhenti | BERHASIL (simulasi) |
| Scanner di HP Android sungguhan (kecepatan, senter) | BELUM DIUJI |
| Favorit, logo sidebar, ikon mata, Ingat Saya, login & logout | BERHASIL (simulasi) |
| Dashboard 7 menu di 390 px dan 1280 px, sidebar HP | BERHASIL (simulasi) |
| `migration_v2.sql` di Supabase asli | BELUM DIUJI (belum bisa dijalankan di sini) |
| Produk populer dengan beberapa akun/perangkat | TERGANTUNG MIGRASI |
| Upload / ganti foto produk, import-export Excel | BELUM DIUJI (kode lama tidak diubah, hanya pemanggil refresh) |
| Build APK | BELUM DIUJI |

Catatan: Android WebView kemungkinan belum mendukung BarcodeDetector, sehingga APK memakai jalur cadangan ZXing; di browser Chrome Android/laptop jalur cepat dipakai.
