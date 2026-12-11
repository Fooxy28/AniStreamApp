# AniStreamApp

**AniStreamApp** adalah versi Android native (Flutter) dari **AniStreamWeb** dengan antarmuka *dark cinema UI* yang ringan, responsif, dan **bebas login**. Dirancang untuk pengalaman menonton anime sub Indo yang nyaman di perangkat Android 9+ tanpa gangguan popup maupun redirect iklan.

## Fitur Utama

- **Beranda**: Rekomendasi anime *ongoing*, rilisan terbaru, dan anime populer langsung dari tampilan utama.
- **Jelajah Musim & Genre**: Filter katalog anime berdasarkan musim tayang (*season*) dan kategori genre.
- **Jadwal Rilis**: Daftar jadwal tayang harian anime yang sedang berjalan.
- **Pencarian Cerdas**: Pencarian cepat yang otomatis menyaring hasil `[batch]` agar lebih rapi dan relevan.
- **Detail Anime**: Sinopsis lengkap, informasi status, skor, genre, serta daftar episode yang mudah dinavigasi.
- **Pemutar Video WebView**:
  - *Auto-fullscreen landscape* saat menonton.
  - Pemblokir popup dan redirect otomatis untuk mencegah iklan mengganggu.
  - Pilihan server & resolusi (**360p**, **480p**, **720p**).
  - Tautan **Download** langsung per episode.
- **Pustaka Offline**: Simpan **Daftar Tonton (Watchlist)** dan lacak **Riwayat Tonton (History)** secara lokal di perangkat tanpa perlu akun.

## Unduh & Instalasi

Unduh berkas APK rilis terbaru melalui halaman **[GitHub Releases](https://github.com/Fooxy28/AniStreamApp/releases)**:

1. Buka [https://github.com/Fooxy28/AniStreamApp/releases](https://github.com/Fooxy28/AniStreamApp/releases).
2. Pilih rilis terbaru, lalu unduh **`app-arm64-v8a-release.apk`** *(direkomendasikan untuk mayoritas ponsel Android 9+ modern)*.
   - Jika perangkat menggunakan arsitektur 32-bit lama, gunakan `app-armeabi-v7a-release.apk`.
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
- [API_DOCS.md](API_DOCS.md) — Dokumentasi endpoint API dan struktur data.
