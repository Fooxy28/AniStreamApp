# API Documentation — AnimeLovers V3 (`api.animeverse.id`)

Dokumen ini menggantikan dokumentasi API publik lama. Mulai versi ini AniStreamApp
mengambil seluruh data katalog, detail, pencarian, dan URL streaming dari backend
AnimeLovers V3 (`com.aniverseid.animelovers` 1.3.6) dengan transport terenkripsi.

- **Base URL**: `https://api.animeverse.id`
- **Prefix router**: `/api/v1`
- **User-Agent**: `AnimeLovers/1.3.6`
- **Implementasi klien**: `lib/core/network/animeverse_client.dart`
- **Kripto**: `lib/core/network/animeverse_crypto.dart`
- **Repository**: `lib/data/repositories/anime_repository.dart`

---

## 1. Transport Encryption

Semua body JSON request/response (kecuali router 404 polos) dibungkus format
OpenSSL `Salted__` lalu base64:

```
body = base64("Salted__" || salt8 || AES-256-CBC-PKCS7(plaintext))
```

Kunci dan IV diturunkan dengan **EVP_BytesToKey MD5**:

```
D1 = MD5(passphrase || salt)
D2 = MD5(D1 || passphrase || salt)
D3 = MD5(D2 || passphrase || salt)
key = D1 || D2        (32 byte, AES-256)
iv  = D3              (16 byte, CBC)
```

### Header

| Header | Nilai | Dipakai saat |
|---|---|---|
| `X-Enc-Ver` | `2` | handshake |
| `X-Enc-Ver` | `3` | semua request sesi |
| `X-Enc-Session` | `<session_id>` | semua request sesi |
| `Content-Type` | `text/plain` | request ber-body (handshake/POST) |
| `Accept` | `application/json` | semua request |

---

## 2. Handshake & Sesi

### 2.1 Request handshake

```http
POST /api/v1/auth/handshake
X-Enc-Ver: 2
Content-Type: text/plain
User-Agent: AnimeLovers/1.3.6

<base64(AES-Salted(JSON, STATIC_KEY))>
```

Plaintext:

```json
{"client_public_key":"<base64 raw X25519 public key 32 byte>"}
```

`STATIC_KEY` (64 karakter, embedded di `libapp.so`):

```
TIR9cVnmr1rxOqtGIztdGy2UX704PbZ2EHoJAhyeojolU3IZxZ4YEaPQcawSXvLq
```

### 2.2 Response handshake

Didekripsi dengan `STATIC_KEY` yang sama:

```json
{
  "success": true,
  "message": "Handshake berhasil",
  "data": {
    "session_id": "BKjwjmkPTrTbJIYHkjso0nXpb2ShuBNb",
    "server_public_key": "0yDBNO3DQ3pDnDxuQO5vp4SdOVeHLtOJCpCsDBCUe14=",
    "expires_in": 86400,
    "expires_at": 1798300749,
    "version": 3
  },
  "timestamp": 1798214349
}
```

### 2.3 Derivasi passphrase sesi

```
shared   = X25519(client_private, server_public_key_raw)
sess_key = HKDF-SHA256(
             ikm  = shared,
             salt = client_public_key_raw || server_public_key_raw,  // 64 byte
             info = "anilovers-enc-session-v3",
             L    = 32)
passphrase = base64(sess_key)
```

- Sesi berlaku 86.400 detik (`expires_in`).
- `HTTP 428` dengan `error.code == "ENC_SESSION_REQUIRED"` berarti sesi tidak
  valid/kedaluwarsa → ulangi handshake satu kali lalu retry request.
- Klien menyimpan state sesi (`private_key`, `public_key`, `session_id`,
  `server_public_key`, `passphrase`, `expires_at`) di `SharedPreferences`
  dengan key `animeverse_enc_session_v3`.

---

## 3. Endpoint

Semua endpoint data memakai `X-Enc-Ver: 3` + `X-Enc-Session`. Envelope respons:

```json
{"success": true, "message": "...", "data": ..., "timestamp": 1798215390}
```

| Method | Path | Query | Fungsi |
|---|---|---|---|
| GET | `/api/v1/series/ongoing` | `page` | Daftar series ongoing |
| GET | `/api/v1/series/trending` | `page` | Daftar trending |
| GET | `/api/v1/series/movie` | `page` | Daftar film |
| GET | `/api/v1/series/recommendation` | `page` | Rekomendasi |
| GET | `/api/v1/series` | `search`, `page` | Pencarian |
| GET | `/api/v1/series` | `status`, `type`, `genre`, `sort`, `page` | Filter katalog |
| GET | `/api/v1/series/{slug}` | — | Detail series + seluruh episode + related |
| GET | `/api/v1/episodes/lookup` | `url=<episode_url>` | Metadata episode berdasarkan slug |
| GET | `/api/v1/episodes/{id}` | — | Detail episode + **URL streaming** |
| GET | `/api/v1/episodes/{id}/skip-times` | — | Data skip opening (`op`) |

Catatan filter:

- `search=<kata>` (bukan `q`/`query`) untuk pencarian.
- `genre=<Nama Genre>` (mis. `Slice of Life`), `status=Completed|Ongoing`,
  `type=Movie|TV`, `sort=asc|desc`.
- `page` dimulai dari 1; tiap halaman berisi 10 item (trending dapat
  mengembalikan 20 item).
- `slug` series adalah field `url` pada payload (kadang berakhiran `/` —
  klien menormalkannya dengan membuang slash di akhir).

### 3.1 Bentuk item daftar

`/series/ongoing` dan `/series/movie` (ringkas):

```json
{
  "id": 154284,
  "url": "hyouken-suberu-s2-sub-indo",
  "judul": "Hyouken no Majutsushi ga Sekai wo Suberu Season 2",
  "cover": "https://...jpg",
  "image_loading": "https://...png",
  "last_ch": "Ep 12",
  "last_up": "Baru di Upload"
}
```

`/series/trending`, `/series/recommendation`, `/series?search=...`, `/series?genre=...`
(penuh):

```json
{
  "id": 153308,
  "url": "black-clover",
  "judul": "Black Clover",
  "cover": "https://...jpg",
  "score": "8.14",
  "type": "TV",
  "status": "Completed",
  "rilis": "03 Oktober 2017",
  "studio": "Studio Pierrot",
  "sinopsis": "...",
  "genre": ["Action", "Fantasy"],
  "total_episode": 170,
  "titleAlt": "...",
  "relations": [{"id": 86123, "relationType": "ADAPTATION"}],
  "related": [
    {
      "id": 154261,
      "url": "blk-clver-s2-sub-indo",
      "judul": "Black Clover Season 2",
      "cover": "https://...jpg",
      "type": "TV",
      "status": "Ongoing",
      "relation": "SEQUEL"
    }
  ]
}
```

### 3.2 Detail series — `GET /api/v1/series/{slug}`

Field utama: `id, url, judul, cover, titleAlt, score, type, status, rilis,
studio, sinopsis, genre[], total_episode, related[], relations[], episodes[]`.

`episodes[]` berisi seluruh episode (urut naik):

```json
{
  "id": 148630,
  "series_id": 153308,
  "episode": "1",
  "indexEps": 1,
  "url": "al-153308-1",
  "time": 0,
  "time_update": "1791482415",
  "thumbnail": "https://...jpg",
  "title": null,
  "views": 27548
}
```

### 3.3 Detail episode + streaming — `GET /api/v1/episodes/{id}`

```json
{
  "id": 148630,
  "views": 27550,
  "series_id": 153308,
  "episode": "1",
  "url": "al-153308-1",
  "reso": ["480p", "720p"],
  "reso_label": [
    {"reso": "480p", "label": "480p", "size": null, "size_label": "Unknown Size"},
    {"reso": "720p", "label": "720p", "size": null, "size_label": "Unknown Size"}
  ],
  "stream": [
    {
      "reso": "480p",
      "video_data": [
        {"provide": 871, "reso": "480p", "size": null,
         "data": "https://storage.animekita.org/ro/bf62-1775380055227.mp4"},
        {"provide": 99, "reso": "480p", "size": null,
         "data": "https://pixeldrain.com/api/file/dnexkgqU?download"}
      ]
    },
    {
      "reso": "720p",
      "video_data": [
        {"provide": 871, "reso": "720p", "size": null,
         "data": "https://storage.animekita.org/ro/1ec5-1775377950732.mp4"},
        {"provide": 99, "reso": "720p", "size": null,
         "data": "https://pixeldrain.com/api/file/w6H7vqwx?download"}
      ]
    }
  ],
  "series": {
    "id": 153308,
    "url": "black-clover",
    "judul": "Black Clover",
    "cover": "https://...jpg",
    "status": "Completed",
    "type": "TV",
    "rilis": "03 Oktober 2017",
    "studio": "Studio Pierrot",
    "genre": ["Action", "Fantasy"]
  }
}
```

`series` pada payload episode **tidak** menyertakan `episodes[]`; repository
mengambil `GET /api/v1/series/{series.url}` (cache 5 menit) untuk daftar episode
dan navigasi prev/next.

### 3.4 Provider video (`provide`)

| `provide` | Host | Tipe URL |
|---|---|---|
| `871` | `storage.animekita.org` | MP4 langsung `/ro/<4hex>-<epoch_ms>.mp4` |
| `15` | `sjkt.animekita.org` | MP4 langsung |
| `11`, `99` | `pixeldrain.com` | `/api/file/<id>?download` |

URL video dapat diakses tanpa login dan mendukung HTTP Range
(`Accept-Ranges: bytes`).

Pemilihan stream default di aplikasi:

1. Urutkan resolusi: `720p` → `1080p` → `480p` → `360p` → lainnya.
2. Dalam resolusi yang sama, prioritaskan provider: `871` → `15` → `11` → `99`.
3. URL pertama dipakai sebagai `defaultStreamingUrl`; seluruh kombinasi tetap
   ditampilkan di pemilih server dan sheet download.

---

## 4. Pemetaan ke Model Aplikasi

| Model | Sumber | Catatan |
|---|---|---|
| `HomeData` | 4 endpoint katalog | `ongoing`, `trending`, `movies`, `recommendations` |
| `OngoingAnimeItem` | `/series/ongoing` | `episodes` dari `last_ch` (`Ep 12` → `12`) |
| `CompletedAnimeItem` | trending / movie / recommendation | `score`, `episodes` dari `total_episode` |
| `SearchAnimeItem` | `/series?search=`, `genre`, `status`, dll. | `genres` dari `genre[]` |
| `GenreItem` | `genre[]` | `genreId` = slug, `title` = nama asli |
| `AnimeDetail` | `/series/{slug}` | `episodes[]` → `episodeList`; `related[]` → `recommendedAnimeList` |
| `EpisodeItem` | `episodes[]` | `episodeId` = numeric `id`; `title` = `Episode N` |
| `EpisodeDetail` | `/episodes/{id}` + series detail | `stream[]` → `serverQualities` + `downloadQualities` |
| `ServerMirror.serverId` | `video_data[].data` | berisi URL MP4 langsung (tanpa resolver terpisah) |

Pagination: backend tidak mengirim metadata total halaman. `PaginationInfo`
menandai `hasNextPage = items.length >= 10`; halaman kosong berikutnya
menandai akhir daftar.

---

## 5. Pemakaian di Kode

```dart
final repository = ref.read(animeRepositoryProvider);

// Beranda
final home = await repository.getHome();

// Katalog & pencarian (mendukung page)
final ongoing = await repository.getOngoingAnime(page: 1);
final trending = await repository.getCatalogList('trending', page: 1);
final search = await repository.searchAnime('black', page: 1);

// Detail & streaming
final detail = await repository.getAnimeDetail('black-clover');
final firstEpisode = detail.episodeList.first; // episodeId = '148630'
final episode = await repository.getEpisodeDetail(firstEpisode.episodeId);
print(episode.defaultStreamingUrl); // URL MP4 langsung
for (final group in episode.serverQualities) {
  for (final mirror in group.serverList) {
    print('${group.title} ${mirror.title} ${mirror.serverId}');
  }
}
```

Semua method repository dibungkus cache TTL 5 menit (`MemoryTtlCache`) dan
melempar `AppApiException` dengan pesan Indonesia untuk kondisi offline,
rate-limit (`429`), `404`, dan gangguan server (`5xx`).
