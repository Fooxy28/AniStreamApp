# AniStreamApp

**AniStreamApp** adalah versi Android native (Flutter) dari **AniStreamWeb** dengan antarmuka *dark cinema UI* yang ringan, responsif, dan **bebas login**. Dirancang untuk pengalaman menonton anime sub Indo yang nyaman di perangkat Android 9+ tanpa gangguan popup maupun redirect iklan.

## Fitur Utama

- **Beranda**: Section *Sedang Tayang*, *Trending*, *Film Pilihan*, dan *Rekomendasi* dari backend AnimeLovers V3.
- **Jelajah Katalog & Genre**: Kategori ongoing, trending, film, dan rekomendasi dengan paginasi, plus daftar genre yang diagregasi dari API.
- **Tab Film**: Katalog film anime dengan paginasi.
- **Pencarian Cerdas**: Pencarian cepat dengan paginasi (10 hasil per halaman).
- **Detail Anime**: Sinopsis lengkap, informasi status, skor, genre, daftar episode, dan rekomendasi serupa.
- **Pemutar Video WebView**:
  - *Auto-fullscreen landscape* saat menonton.
  - Pemutar video langsung (MP4) dari jaringan streaming AnimeLovers.
  - Pilihan resolusi dan mirror server (AnimeKita, Pixeldrain, SJKT).
  - Tautan **Download** langsung per episode.
- **Pustaka Offline**: Simpan **Daftar Tonton (Watchlist)** dan lacak **Riwayat Tonton (History)** secara lokal di perangkat tanpa perlu akun.
- **API Terenkripsi**: Handshake X25519 + HKDF-SHA256 + AES-256-CBC (`Salted__`) ke `https://api.animeverse.id`. Tidak ada lagi ketergantungan pada API publik Otakudesu/AniList.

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
- [API_DOCS.md](API_DOCS.md) — Dokumentasi endpoint API dan struktur data.
