# AniStreamApp — Dokumen Desain v1 (Android Mobile)

Dokumen ini merupakan hasil sesi brainstorming terstruktur untuk membangun **AniStreamApp**, versi aplikasi mobile Android dari `AniStreamWeb`. Sejak pembaruan API v2, seluruh data katalog, detail, pencarian, dan URL streaming diambil dari backend **AnimeLovers V3** (`https://api.animeverse.id`, terenkripsi X25519 + AES-256-CBC) — bukan lagi API publik Otakudesu/AniList. Detail protokol ada di `API_DOCS.md`.

---

## 1. Understanding Summary

- **Apa yang dibangun**: **AniStreamApp**, aplikasi mobile Android native-feel sebagai versi HP dari `AniStreamWeb` untuk streaming anime subtitle Indonesia.
- **Tujuan**: Menghadirkan pengalaman menonton anime yang ringan, halus, dan mudah digunakan di layar HP dengan pola navigasi khas Android (Bottom Navigation Bar).
- **Target Pengguna & Distribusi**: Komunitas / publik secara luas melalui distribusi file **APK / GitHub Releases** (tanpa akun/login).
- **Cakupan Fitur (API v2)**:
  - **Beranda** (Lanjut Tonton, Sedang Tayang, Trending, Film Pilihan, Rekomendasi), **Pencarian** paginasi, **Detail Anime** (info lengkap, sinopsis, daftar episode searchable/sortable, rekomendasi), **Pemutar Video** (WebView memutar MP4 langsung + ganti server/resolusi + link Download), **Jelajah** (Katalog kategori + Genre), **Tab Film**, dan **Pustaka** (Daftar Tonton & Riwayat lokal).
- **Pengalaman Pemutar & Download**: Pemutar **WebView terintegrasi** dengan auto-fullscreen landscape, pemblokir popup/redirect domain asing, tombol fallback *"Buka di Browser"*, serta tombol **Download** yang membuka link eksternal di browser HP.
- **Identitas Visual & Target Perangkat**: Tema **dark cinema** khas `AniStreamWeb` (`#111113` + aksen vermilion `#c62828`), menyasar HP Android modern (**min Android 9.0 / API 28**) dengan animasi halus dan tampilan kaya.
- **Explicit Non-Goals (v1)**:
  - Akun pengguna / login / cloud sync
  - Backend server sendiri
  - Download manager internal (unduhan didelegasikan ke browser HP)
  - Pelacakan timestamp detik pemutaran video (keterbatasan cross-origin iframe)
  - Light Mode / Material You dynamic color
  - Dukungan iOS & rilis Google Play Store

---

## 2. Asumsi & Non-Functional Requirements (NFR)

- **Performa**: Cold start cepat (< 2 detik di HP Android modern), scroll daftar poster 60fps dengan image memory/disk cache terukur, dan ukuran APK rilis ringkas menggunakan `--split-per-abi` (~18–22 MB).
- **Skala & Trafik**: Aplikasi memanggil API AnimeLovers langsung dari perangkat tanpa server perantara. Satu handshake X25519 berlaku 24 jam dan menghasilkan passphrase sesi AES-256-CBC; sesi disimpan di `SharedPreferences` dan dipakai ulang sampai kedaluwarsa. Cache in-memory TTL **5 menit** untuk seluruh katalog/detail/episode mengurangi panggilan jaringan dan handshake ulang.
- **Keamanan & Privasi**: Zero telemetry/analytics/tracking; Daftar Tonton dan Riwayat tersimpan 100% lokal di perangkat; WebView memblokir popup/redirect ke domain pihak ketiga; permintaan gambar poster tidak mengirim header `Referer`.
- **Reliabilitas**: Penanganan offline, timeout, HTTP `429`, dan mirror video mati secara elegan tanpa mengeluarkan pengguna dari layar pemutar.
- **Maintenance**: Seluruh UI menggunakan Bahasa Indonesia (konsisten dengan `AniStreamWeb`). Proyek mudah di-build ulang dari perangkat lokal menggunakan Flutter 3.50.2 + OpenJDK 17 + Android SDK 36 yang sudah terpasang.

---

## 3. Decision Log

| # | Keputusan | Alternatif yang Dipertimbangkan | Alasan Dipilih |
|---|---|---|---|
| 1 | **Framework**: Flutter (Dart) + Integrated Android WebView (`flutter_inappwebview`) | Native Android (Kotlin + Jetpack Compose); Hybrid Web Wrapper (Capacitor) | Toolchain Flutter 3.50.2 + JDK 17 + Android SDK 36 sudah terpasang & lulus `flutter doctor`; animasi halus 60–120fps di Android 9+; kontrol WebView (fullscreen & anti-redirect) matang; maintenance satu codebase lebih cepat dan aman dibanding nested iframe di Capacitor. |
| 2 | **Cakupan Fitur**: Beranda 4 section + Jelajah Katalog/Genre + Tab Film + Pencarian paginasi | Tanpa tab Film; tanpa Jelajah Genre | Backend AnimeLovers menyediakan endpoint `ongoing`, `trending`, `movie`, `recommendation`, filter `genre/status/type`, dan pencarian berhalaman. |
| 3 | **Pemutar Video**: `flutter_inappwebview` + auto-fullscreen landscape + pemblokir popup/redirect + Download via browser | Ekstraksi stream native ExoPlayer | Backend AnimeLovers mengembalikan URL MP4 direct (`storage.animekita.org`, `pixeldrain.com`), sehingga WebView cukup memuat URL video langsung tanpa resolver embed. |
| 4 | **Target Perangkat**: Minimum Android 9.0 (API 28), fokus animasi halus & UI kaya | Android 7.0 (API 24) entry-level; Ultra-ringan <5 MB wrapper | Sesuai target HP Android modern pengguna saat ini; mempermudah dukungan WebView modern dan animasi lancar. |
| 5 | **Visual & Navigasi**: Dark cinema (`#111113` + `#c62828`) + 4-tab Bottom Navigation Bar | Tambah toggle Light Mode; Material You dynamic color | Mempertahankan identitas kuat `AniStreamWeb` sekaligus memberikan ergonomi jempol khas aplikasi Android (Beranda, Jelajah, Film, Pustaka). |
| 6 | **Arsitektur & Paket**: Feature-First Layered + `flutter_riverpod` + `go_router` + `dio` + `cached_network_image` + `shared_preferences` | BLoC + SQLite/Drift; Provider + http mentah | Ringan, YAGNI, minim boilerplate; `shared_preferences` cukup untuk Bookmark & maks. 50 Riwayat tanpa overhead database relasional. |

---

## 4. Desain Final

### 4.1 Arsitektur & Struktur Direktori

```text
lib/
├── main.dart
├── app.dart                  # MaterialApp.router + tema dark cinema
├── core/
│   ├── theme/                # AppColors, AppTypography, AppTheme (#111113, #c62828)
│   ├── network/              # AnimeVerseClient (X25519/AES), AnimeVerseCrypto, SessionStore, MemoryTtlCache, AppApiException
│   ├── storage/              # LocalLibraryStore (SharedPreferences JSON)
│   └── utils/                # EpisodeNormalizer, BatchFilter, DefensiveJson
├── data/
│   ├── models/               # Model data AnimeLovers (series, episode, stream)
│   └── repositories/         # AnimeRepository
└── features/
    ├── shell/                # StatefulShellRoute + 4-tab Bottom Navigation Bar
    ├── home/                 # Beranda + layar Lihat Semua (Ongoing / Complete / Trending / Recommendation)
    ├── explore/              # Tab Katalog (kategori) & Tab Genre
    ├── search/               # Pencarian global (debounce 400ms, paginasi)
    ├── detail/               # Detail Anime, Sinopsis, Episode List, Rekomendasi
    ├── player/               # WebView player, fullscreen, server/resolusi, Download
    └── library/              # Daftar Tonton (Bookmark) & Riwayat Tontonan
```

### 4.2 Sistem Visual & Navigasi

- **Palet Warna**:
  - Canvas: `#111113` | Surface: `#19191d` | Elevated: `#222228` | Border: `#2a2a32` / `#3e3e4a`
  - Aksen Vermilion: Fill `#c62828`, Hover/Pressed `#b71c1c`, Text `#f0544f`, Cue `#e53935`
  - Teks: Primary `#f4f2ee`, Muted `#a8a5b0`, On-Accent `#ffffff`
- **Tipografi & Radius**: `Bricolage Grotesque` (heading) & `Plus Jakarta Sans` (body), sudut tegas `6dp`–`10dp`.
- **4 Tab Bottom Navigation Bar** (`StatefulShellRoute` agar posisi scroll terjaga):
  1. **Beranda**: Logo `AniStream` + tombol Cari → *Lanjut Tonton* (horizontal), *Sedang Tayang* (grid + *Lihat Semua*), *Trending*, *Film Pilihan*, *Rekomendasi* (list horizontal + *Lihat Semua*).
  2. **Jelajah**: Sub-tab **Katalog** (chip *Sedang Tayang / Trending / Film / Rekomendasi* dengan paginasi) & Sub-tab **Genre** (chip genre → daftar anime per genre dengan pagination).
  3. **Film**: Katalog film anime berhalaman (`/api/v1/series/movie`) → tap kartu ke Detail.
  4. **Pustaka**: Sub-tab **Daftar Tonton** (hapus per-item) & **Riwayat Tontonan** (maks. 50 item, deduplikasi per anime/episode, tombol hapus semua).
- **Layar Sekunder (Fullscreen Stack tanpa Bottom Nav)**: **Pencarian**, **Detail Anime**, **Pemutar Video**, dan **Daftar Anime (Ongoing / Complete / Trending / Rekomendasi / Genre)**.

### 4.3 Alur Data, Caching & Penyimpanan Lokal

- **AnimeLovers API** (`https://api.animeverse.id`):
  - Handshake `POST /api/v1/auth/handshake` (`X-Enc-Ver: 2`) → `session_id` + `server_public_key` X25519.
  - Semua request data memakai `X-Enc-Ver: 3` + `X-Enc-Session`; body OpenSSL `Salted__` AES-256-CBC.
  - Cache in-memory TTL **5 menit** untuk `home`, `ongoing`, `complete`, `catalog`, `search`, `genres`, `genre`, `series/{slug}`, dan `episodes/{id}`. Pull-to-refresh dapat bypass cache.
  - Sesi disimpan di `SharedPreferences` (`animeverse_enc_session_v3`); `HTTP 428 ENC_SESSION_REQUIRED` memicu handshake ulang otomatis lalu retry satu kali.
- **Poster Images**: `cached_network_image` tanpa header `Referer`.
- **Penyimpanan Lokal** (`shared_preferences`):
  - `anistream_bookmarks_v1`: daftar anime tersimpan (`animeId`, `title`, `poster`, `status`, `savedAt`).
  - `anistream_history_v1`: daftar riwayat tontonan (`episodeId`, `episodeTitle`, `animeId`, `animeTitle`, `poster`, `watchedAt`), maks. 50 item. Data `animeId`, `animeTitle`, dan `poster` diteruskan lewat route extra dari Detail/Riwayat ke Player.

### 4.4 Pemutar Video WebView & Download

- **Area Video 16:9** menggunakan `flutter_inappwebview`:
  - `javaScriptEnabled: true`, `domStorageEnabled: true`, `mediaPlaybackRequiresUserGesture: false`, `supportMultipleWindows: false`, `javaScriptCanOpenWindowsAutomatically: false`.
  - Memuat `defaultStreamingUrl` (URL MP4 langsung dari `storage.animekita.org` / `pixeldrain.com`) dengan header `Referer` kosong.
- **Auto-Fullscreen Landscape**:
  - `onEnterFullscreen`: mengunci orientasi landscape (`SystemChrome.setPreferredOrientations`) dan mengaktifkan mode immersive (`SystemUiMode.immersiveSticky`).
  - `onExitFullscreen`: mengembalikan ke portrait dan menampilkan system UI.
  - Menangkap tombol Back Android (`PopScope`) agar keluar fullscreen terlebih dahulu sebelum keluar dari layar Player.
- **Pemblokir Popup & Redirect Iklan**:
  - `shouldOverrideUrlLoading` hanya mengizinkan navigasi main-frame pada host yang sama dengan URL embed aktif; redirect ke domain asing diblokir (`NavigationActionPolicy.CANCEL`).
- **Kontrol Player**:
  - Tombol *Episode Sebelumnya* / *Berikutnya*, pemilih **Server & Resolusi** (`Default`, `360p`, `480p`, `720p`), tombol fallback *"Buka di Browser"*, bottom sheet **Download** (membuka link via `url_launcher` di browser eksternal), dan daftar episode ringkas.

### 4.5 Error Handling, Edge Cases & Risiko Utama

- **Error Handling**:
  - HTTP `429`: pesan ramah Bahasa Indonesia + tombol *Coba Lagi*.
  - Offline / Timeout: state offline dengan *Muat Ulang*; tab **Pustaka** tetap berfungsi penuh offline.
  - Mirror gagal muat: overlay error di area player dengan tombol *Muat Ulang*, *Ganti Server*, atau *Buka di Browser* tanpa menutup layar player.
- **Edge Cases**:
  - Parsing defensif untuk `episodes` (`int`/`String`/`null`) dan alias field JSON (`paragraphs`/`paragraphList`, `qualities`/`qualityList`, `urls`/`urlList`, `url`/`details.url`).
  - Filter `[batch]` / `-batch` di Pencarian; normalisasi judul episode via regex `/(?:episode|eps?)\s*([0-9]+(?:\.[0-9]+)?)/i`.
  - Lifecycle WebView: pause/stop audio saat app masuk background atau halaman di-dispose.
- **Risiko Utama yang Diakui**:
  1. **Perubahan/downtime API pihak ketiga** (`sankavollerei.web.id` atau mirror embed): dimitigasi dengan parser defensif, pesan error jelas, multi-mirror switching, dan tombol fallback browser.
  2. **Perilaku iframe embed beragam** (beberapa host embed mungkin memakai redirect internal sebelum memuat video): whitelist host di `shouldOverrideUrlLoading` perlu mengizinkan subdomain host embed aktif serta fallback aman ke browser bila diblokir.
  3. **Rate limit 30 req/menit**: dimitigasi dengan TTL cache 5–10 menit, debounce pencarian 400ms, dan menghindari prefetch berlebihan.

### 4.6 Strategi Verifikasi & Testing

1. **Unit Tests (`flutter test`)**: Parser JSON defensif (Otakudesu & AniList), filter `[batch]`, normalizer episode, TTL cache + handling `429`, serta `LocalLibraryStore` (Bookmark & Riwayat).
2. **Widget Tests**: Navigasi 4 tab Bottom Nav, state loading/error/empty, filter/sort daftar episode, dan interaksi switch server/download.
3. **Static Analysis & Release Build**: `flutter analyze` bersih tanpa error/warning + `flutter build apk --release --split-per-abi` untuk memastikan AndroidManifest, izin internet, orientasi layar, dan ukuran APK rilis sesuai target.
