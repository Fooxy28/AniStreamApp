# Dokumentasi API AniStream (Untuk Aplikasi Android)

Dokumen ini merangkum seluruh API yang digunakan oleh **AniStream** agar mudah diimplementasikan kembali pada versi aplikasi Android (Kotlin/Jetpack Compose, Java, maupun Flutter/React Native).

---

## 1. Ringkasan Base URL

| Kebutuhan | Base URL | Protokol & Auth |
|---|---|---|
| **Katalog, Pencarian, Detail, & Streaming (Otakudesu)** | `https://www.sankavollerei.web.id/anime` | REST (GET), tanpa API key |
| **Filter Musim / Season Catalog (AniList)** | `https://graphql.anilist.co` | GraphQL (POST), tanpa API key |

### Catatan Penting untuk Implementasi Android
1. **Rate Limit**: API `sankavollerei.web.id` memiliki batas sekitar **30 request/menit** per IP. Terapkan cache lokal (minimal 5 menit untuk Home/Search/Detail/Episode, 10 menit untuk AniList Season) di OkHttp/Retrofit atau in-memory repository, dan tangani HTTP `429` dengan pesan ramah.
2. **Header Request**: Selalu kirim `Accept: application/json` dan `User-Agent` standar (jangan mengakses halaman root HTML `/anime/` dari kode).
3. **Memuat Gambar Poster (Coil / Glide / Image.network)**: Jangan mengirim header `Referer` ke domain `otakudesu.blog` agar tidak terblokir hotlink check.
4. **Pemutar Video (`WebView`)**:
   - Semua tautan streaming (`defaultStreamingUrl` dan hasil `/server/{serverId}`) adalah URL halaman embed (`iframe`).
   - Di Android `WebView`, aktifkan `settings.javaScriptEnabled = true`, `settings.domStorageEnabled = true`, `settings.mediaPlaybackRequiresUserGesture = false`, dan pasang `WebChromeClient` (`onShowCustomView` / `onHideCustomView`) agar tombol **Fullscreen** berfungsi.
   - Simpan riwayat tontonan (`WatchHistory`) dan daftar tonton (`Bookmark`) secara lokal memakai **Room / DataStore / SharedPreferences / Hive**.

---

## 2. Endpoint Otakudesu REST API

Base URL: `https://www.sankavollerei.web.id/anime`

Semua respons Otakudesu dibungkus dalam envelope standar:
```json
{
  "status": "success",
  "creator": "Sanka Vollerei",
  "statusCode": 200,
  "statusMessage": "OK",
  "message": "",
  "ok": true,
  "data": { "...": "..." },
  "pagination": null
}
```

---

### 2.1 Beranda (Sedang Tayang & Tamat)
- **Endpoint**: `GET /home`
- **Fungsi**: Mengambil daftar anime `ongoing` dan `completed` untuk halaman Beranda.

**Contoh Response (`data`)**:
```json
{
  "ongoing": {
    "animeList": [
      {
        "title": "Hyouken no Majutsushi ga Sekai wo Suberu Season 2",
        "poster": "https://otakudesu.blog/wp-content/uploads/2026/10/159644.jpg",
        "episodes": 10,
        "releaseDay": "Jumat",
        "latestReleaseDate": "11 Des",
        "animeId": "hyouken-suberu-s2-sub-indo"
      }
    ]
  },
  "completed": {
    "animeList": [
      {
        "title": "Yomi no Tsugai",
        "poster": "https://otakudesu.blog/wp-content/uploads/2026/12/Yomi-no-Tsugai-Sub-Indo.jpg",
        "episodes": 24,
        "score": "7.80",
        "lastReleaseDate": "04 Des",
        "animeId": "yomi-tsugai-sub-indo"
      }
    ]
  }
}
```
> **Catatan tipe data (Android/Kotlin)**: Field `episodes` dapat berupa `Int`, `String`, atau `null`. Parse secara aman sebagai `String?` atau custom serializer.

---

### 2.2 Pencarian Anime
- **Endpoint**: `GET /search/{keyword}`
- **Contoh**: `GET /search/one%20piece`
- **Fungsi**: Mencari seri anime (sudah murni seri/movie, tanpa episode satuan).

**Contoh Response (`data`)**:
```json
{
  "animeList": [
    {
      "title": "One Piece Subtitle Indonesia",
      "poster": "https://otakudesu.blog/wp-content/uploads/2021/05/One-Piece-Sub-Indo.jpg",
      "status": "Ongoing",
      "score": "8.54",
      "animeId": "1piece-sub-indo",
      "genreList": [
        { "title": "Action", "genreId": "action" },
        { "title": "Adventure", "genreId": "adventure" }
      ]
    }
  ]
}
```
> **Filter opsional yang disarankan**: Abaikan item jika `title` mengandung `[batch]` atau `animeId` mengandung `-batch`.

---

### 2.3 Detail Anime & Daftar Episode
- **Endpoint**: `GET /anime/{animeId}`
- **Contoh**: `GET /anime/hyouken-suberu-s2-sub-indo`
- **Fungsi**: Mengambil informasi lengkap anime, sinopsis, genre, daftar episode, dan rekomendasi serupa.

**Contoh Response (`data`)**:
```json
{
  "title": "Hyouken no Majutsushi ga Sekai wo Suberu Season 2",
  "poster": "https://otakudesu.blog/wp-content/uploads/2026/10/159644.jpg",
  "japanese": "冰剣の魔術師が世界を統べるII",
  "score": "6.81",
  "producers": "Nichion, Bit grooove promotion",
  "type": "TV",
  "status": "Ongoing",
  "episodes": null,
  "duration": "24 Menit",
  "aired": "Okt 09, 2026",
  "studios": "Zero-G",
  "batch": null,
  "synopsis": {
    "paragraphs": ["Paragraf sinopsis 1...", "Paragraf sinopsis 2..."]
  },
  "genreList": [
    { "title": "Action", "genreId": "action" }
  ],
  "episodeList": [
    {
      "title": "Hyouken no Majutsushi ga Sekai wo Suberu Season 2 Episode 10 Subtitle Indonesia",
      "episodeId": "hnmgsws-s2-episode-10-sub-indo"
    }
  ],
  "recommendedAnimeList": [
    {
      "title": "Judul Rekomendasi",
      "poster": "https://...",
      "animeId": "slug-rekomendasi"
    }
  ]
}
```
> **Tips UI Daftar Episode**:
> - Urutan bawaan `episodeList` dari API adalah **terbaru ke terlama** (Episode terakhir di indeks `0`, Episode 1 di indeks terakhir).
> - Untuk menampilkan label ringkas `"Episode N"` saja, ekstrak angka dengan regex `/(?:episode|eps?)\s*([0-9]+(?:\.[0-9]+)?)/i` dari `title` (fallback ke `episodeId`).

---

### 2.4 Detail Episode & Daftar Resolusi/Server
- **Endpoint**: `GET /episode/{episodeId}`
- **Contoh**: `GET /episode/hnmgsws-s2-episode-10-sub-indo`
- **Fungsi**: Mengambil URL pemutar default, daftar server per resolusi (`360p`, `480p`, `720p`), tombol Prev/Next episode, daftar episode, dan tautan unduh.

**Contoh Response (`data`)**:
```json
{
  "title": "Hyouken no Majutsushi ga Sekai wo Suberu Season 2 Episode 10 Subtitle Indonesia",
  "animeId": "hyouken-suberu-s2-sub-indo",
  "releaseTime": "Release on 12:52 am",
  "defaultStreamingUrl": "https://desustream.net/dstream/odcdn/?id=...",
  "hasPrevEpisode": true,
  "prevEpisode": {
    "title": "Prev",
    "episodeId": "hnmgsws-s2-episode-9-sub-indo"
  },
  "hasNextEpisode": false,
  "nextEpisode": null,
  "server": {
    "qualities": [
      {
        "title": "360p",
        "serverList": [
          { "title": "filedon", "serverId": "75DABD-5-8B5u" },
          { "title": "vidhide", "serverId": "75DABD-6-8B5u" },
          { "title": "mega", "serverId": "75DABD-7-8B5u" }
        ]
      },
      {
        "title": "480p",
        "serverList": [ ... ]
      },
      {
        "title": "720p",
        "serverList": [ ... ]
      }
    ]
  },
  "downloadUrl": {
    "qualities": [
      {
        "title": "Mp4_360p",
        "size": "45.6 MB",
        "urls": [
          { "title": "Filedon", "url": "https://..." },
          { "title": "GoFile", "url": "https://..." }
        ]
      }
    ]
  },
  "info": {
    "credit": "...",
    "encoder": "...",
    "duration": "24 Menit",
    "type": "TV",
    "genreList": [ ... ],
    "episodeList": [
      { "title": "Episode 10", "episodeId": "hnmgsws-s2-episode-10-sub-indo" }
    ]
  }
}
```

---

### 2.5 Resolve URL Mirror Server (Ganti Resolusi / Server)
- **Endpoint**: `GET /server/{serverId}`
- **Contoh**: `GET /server/75DABD-5-8B5u`
- **Fungsi**: Mengubah `serverId` dari `/episode/{episodeId}` menjadi URL embed pemutar video.
- **Caching**: Jangan cache terlalu lama (URL token embed kadang memiliki masa berlaku).

**Contoh Response (`data`)**:
```json
{
  "url": "https://filedon.co/embed/ELq9vCo4BO"
}
```

---

### 2.6 Endpoint Otakudesu Tambahan (Opsional)
Endpoint berikut juga tersedia dan sudah terverifikasi aktif jika suatu saat dibutuhkan di Android:

| Fitur | Endpoint | Query / Path |
|---|---|---|
| Semua Ongoing (Paginasi) | `GET /ongoing-anime?page={page}` | `page` (default `1`) |
| Semua Tamat (Paginasi) | `GET /complete-anime?page={page}` | `page` (default `1`) |
| Jadwal Rilis Mingguan | `GET /schedule` | `data`: array `{ day, anime_list: [{ title, slug, poster }] }` |
| Daftar Semua Genre | `GET /genre` | `data.genreList`: `{ title, genreId }` |
| Anime per Genre (Paginasi) | `GET /genre/{genreId}?page={page}` | `genreId`, `page` |
| Detail Unduh Batch | `GET /batch/{batchId}` | `data.downloadUrl.formats[].qualities[].urls` |

---

## 3. Endpoint Filter Musim (AniList GraphQL API)

Karena Otakudesu tidak memiliki endpoint `/season`, filter musim menggunakan **AniList GraphQL API** yang cepat, gratis, dan tanpa autentikasi.

- **Endpoint**: `POST https://graphql.anilist.co`
- **Headers**:
  - `Content-Type: application/json`
  - `Accept: application/json`

**Request Body (JSON)**:
```json
{
  "query": "query ($season: MediaSeason, $year: Int, $page: Int, $sort: [MediaSort]) { Page(page: $page, perPage: 20) { pageInfo { currentPage lastPage hasNextPage } media(type: ANIME, season: $season, seasonYear: $year, sort: $sort, isAdult: false) { id title { romaji english } coverImage { large } averageScore episodes format } } }",
  "variables": {
    "season": "FALL",
    "year": 2026,
    "page": 1,
    "sort": ["POPULARITY_DESC"]
  }
}
```

**Nilai Variabel yang Valid**:
- `season`: `"WINTER"` (Jan-Mar), `"SPRING"` (Apr-Jun), `"SUMMER"` (Jul-Sep), `"FALL"` (Okt-Des)
- `year`: Integer (misal `2000` sampai tahun berjalan)
- `page`: Integer mulai dari `1`
- `sort`: `["POPULARITY_DESC"]` (Terpopuler) atau `["SCORE_DESC"]` (Skor Tertinggi)

**Contoh Response (`data.Page`)**:
```json
{
  "pageInfo": {
    "currentPage": 1,
    "lastPage": 5,
    "hasNextPage": true
  },
  "media": [
    {
      "id": 195539,
      "title": {
        "romaji": "Cyberpunk: Edgerunners 2",
        "english": "Cyberpunk: Edgerunners 2"
      },
      "coverImage": {
        "large": "https://s4.anilist.co/file/anilistcdn/media/anime/cover/medium/bx195539-4LdfmKIHzuxr.png"
      },
      "averageScore": 82,
      "episodes": 10,
      "format": "ONA"
    }
  ]
}
```
> **Konversi Skor**: `averageScore` dari AniList berskala 0-100, bagi `10` (misal `82 -> "8.2"`) agar seragam dengan skala skor Otakudesu.
> **Integrasi ke Pemutar Otakudesu**: Saat pengguna mengetuk item dari halaman Musim, arahkan ke layar Pencarian dengan query `title.romaji` (`GET /search/{romaji}`) untuk membuka versi sub-Indo di Otakudesu.

---

## 4. Alur Navigasi Data yang Direkomendasikan di Android

```text
[HomeScreen]  --> GET /home
    |-- klik anime      --> [DetailScreen] --> GET /anime/{animeId}
    |-- klik cari       --> [SearchScreen] --> GET /search/{keyword}
    |-- klik musim      --> [SeasonScreen] --> POST graphql.anilist.co
    |                           |-- klik anime --> [SearchScreen(query = title.romaji)]
    |-- klik lanjut     --> [PlayerScreen] --> GET /episode/{episodeId}

[DetailScreen] --> GET /anime/{animeId}
    |-- klik "Episode N" --> [PlayerScreen] --> GET /episode/{episodeId}

[PlayerScreen] --> GET /episode/{episodeId}
    |-- default load    --> WebView.loadUrl(defaultStreamingUrl)
    |-- pilih 360p/480p/720p server --> GET /server/{serverId} --> WebView.loadUrl(data.url)
    |-- simpan lokal    --> Room/DataStore (WatchHistory)
```

---

## 5. Penanganan Error Standar

| Kondisi | Kode HTTP / Kasus | Aksi di Aplikasi Android |
|---|---|---|
| Rate limit tercapai | `429` | Tampilkan pesan: *"Batas permintaan tercapai, tunggu 1 menit lalu coba lagi."* + tombol Coba Lagi |
| Tidak ada koneksi / timeout | `IOException` / `SocketTimeoutException` | Tampilkan state offline + tombol Muat Ulang |
| Data kosong | `animeList` kosong | Tampilkan Empty State yang mengarahkan ke pencarian / beranda |
| Mirror server gagal | `/server/{id}` error atau `url` kosong | Jangan tutup player; tampilkan snackbar/pesan agar user memilih mirror atau resolusi lain |
