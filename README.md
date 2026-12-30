# AniStreamApp

**AniStreamApp** adalah aplikasi Android (Flutter) dengan antarmuka *dark cinema UI* yang ringan, responsif, dan **bebas login**. Dirancang untuk pengalaman menonton anime & donghua subtitle Indonesia yang nyaman di perangkat Android 9+.

## Fitur Utama

- **Beranda**: *Lanjut Tonton* dengan progress bar, *Sedang Tayang* (grid 3×3), *Genre* (2 baris scroll ke samping + halaman Semua Genre), *Trending*, *Movie Pilihan*, dan *Rekomendasi* personal (5 daftar vertikal berdasarkan tontonan terakhir).
- **Sedang Tayang**: Dikelompokkan per hari rilis Indonesia (*Hari Ini*, *Kemarin*, nama hari) untuk 1 minggu terakhir.
- **Top 30 Trending**: Tampilan peringkat vertikal dengan desain podium khusus untuk Top 1–3 dan kartu aksen untuk Top 4–10.
- **Jelajah (All Anime)**: Filter lengkap multi-genre, tipe konten (*Anime / Donghua*), format (*TV/Series, Movie, Special, OVA, ONA*), status, musim rilis, tahun rilis, dan urutan.
- **Movie**: Katalog movie dalam bentuk list card vertikal dengan pengurutan (*Terbaru Rilis, Skor Tertinggi, A–Z, Z–A, Terlama Rilis*) serta filter genre dan tahun rilis.
- **Pencarian**: Pencarian cepat dengan paginasi.
- **Detail Anime**:
  - Zoom cover layar penuh (*pinch-to-zoom*).
  - Chip genre yang langsung menuju halaman genre terkait.
  - Tombol *Mulai Nonton / Lanjut* & *Terbaru* di samping cover.
  - Bookmark di pojok kanan atas.
  - Unduhan episode satuan maupun massal (mode seleksi banyak episode).
- **Pemutar Video Native**:
  - Kontrol overlay responsif, auto-hide cepat, *double-tap* kiri/kanan untuk maju/mundur (aktif saat overlay tampil maupun tersembunyi), dan gesture geser kecerahan/volume.
  - Kunci layar (*screen lock*), kecepatan pemutaran, dan mode fullscreen landscape yang tetap terkunci saat berpindah episode (*Next / Previous*).
  - Pemilihan resolusi & server ringkas (`Server 1`, `Server 2`, dst.).
  - Tetap berjalan saat membuka menu notifikasi.
  - **Bottom Mini-Player** gaya YouTube saat menekan *Detail Anime* ketika video berjalan.
  - Fitur **Skip Intro & Outro** (otomatis maupun manual) yang dapat diatur di halaman Pengaturan.
- **Download Offline In-App**:
  - Video disimpan secara privat di dalam aplikasi (tidak masuk ke galeri) dan diputar langsung menggunakan pemutar aplikasi.
  - Otomatis memilih server optimal sesuai resolusi pilihan.
  - Halaman **Antrean Unduhan** untuk memantau progres download aktif.
  - Otomatis mengarahkan ke halaman **Download Offline** saat aplikasi dibuka tanpa koneksi internet.
- **Pustaka & Progress Episode**:
  - Tab **Tonton**, **Riwayat**, dan **Download** dengan filter pemisah **Semua / Anime / Donghua**.
  - Bar persentase tontonan dan penanda abu-abu untuk episode yang sudah ditonton.
- **Pengaturan**: Auto Skip Intro/Outro, estimasi skip, auto-play episode berikutnya, durasi double-tap skip, resolusi default streaming/download, opsi unduh hanya via Wi-Fi, serta pembersih cache & penyimpanan.

## Unduh & Instalasi

Unduh berkas APK rilis terbaru melalui halaman **[GitHub Releases](https://github.com/Fooxy28/AniStreamApp/releases)**:

1. Buka [https://github.com/Fooxy28/AniStreamApp/releases](https://github.com/Fooxy28/AniStreamApp/releases) dan pilih rilis terbaru.
2. Pilih file APK sesuai perangkat kamu:

| File APK | Cocok untuk Perangkat | Keterangan |
| --- | --- | --- |
| **`app-arm64-v8a-release.apk`** | Mayoritas HP Android modern (64-bit, Android 9+, keluaran ~2018 ke atas) seperti Samsung, Xiaomi/Redmi/POCO, OPPO, vivo, Realme, Infinix, Google Pixel, dll. | **Direkomendasikan** |
| **`app-armeabi-v7a-release.apk`** | HP Android 32-bit lama atau perangkat *entry-level*/RAM kecil yang menjalankan OS Android 32-bit. | Gunakan jika versi `arm64-v8a` gagal dipasang |
| **`app-x86_64-release.apk`** | Emulator Android di PC/laptop (BlueStacks, LDPlayer, Android Studio Emulator), Windows Subsystem for Android (WSA), atau Chromebook berprosesor Intel/AMD. | Khusus perangkat x86_64 |

> **Tips cepat:** Bingung pilih yang mana? Unduh **`app-arm64-v8a-release.apk`** terlebih dahulu. Jika muncul pesan *"Aplikasi tidak terpasang"*, baru coba **`app-armeabi-v7a-release.apk`**.

3. Buka berkas APK yang telah diunduh dan izinkan instalasi dari sumber tidak dikenal (*Install unknown apps*) jika diminta oleh sistem Android.

## Build Lokal

Pastikan **Flutter SDK (stable)** dan **Android SDK / Java 17** sudah terpasang, lalu jalankan perintah berikut dari direktori root proyek:

```bash
# 1. Unduh dependensi
flutter pub get

# 2. Jalankan unit & widget test
flutter test

# 3. Build APK release per-ABI
flutter build apk --release --split-per-abi
```

Berkas APK hasil build akan tersimpan di `build/app/outputs/flutter-apk/`.

## Dokumentasi

- [DESIGN.md](DESIGN.md) — Spesifikasi desain UI/UX dan arsitektur aplikasi.
