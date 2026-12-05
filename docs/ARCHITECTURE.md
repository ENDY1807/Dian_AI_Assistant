# DIAN AI — Architecture & Master Technical Specification

> **Digital Intelligent Assistant Network (DIAN)**  
> *"Your Digital Companion, Your Connected World."*  
> Personal AI Assistant, Smart Home Controller, & PC/Server Management (Future OS: **DIAN OS**)

---

## 1. Analisis Kebutuhan Project

### 1.1 Tujuan & Ruang Lingkup
DIAN adalah pusat kendali digital pribadi berbasis **Android Application** (tahap pertama) yang terhubung ke **DIAN Backend** (di host yang selalu aktif seperti PC/mini-server) dan **PC Agent** (Windows 11). Aplikasi ini mengintegrasikan 5 sistem utama:
1. **AI Assistant** — Percakapan teks, context management, tool calling, streaming response.
2. **Voice Assistant** — Speech-to-Text (STT) & Text-to-Speech (TTS) hemat baterai (push-to-talk di tahap awal).
3. **Smart Home Controller** — Integrasi Home Assistant (lampu, kipas, speaker, automasi berbasis kapabilitas perangkat nyata).
4. **PC & Server Management** — Dell OptiPlex 3080 (Windows 11, BIOS 2.36.0) via Wake-on-LAN, monitoring resource, remote control terautentikasi, serta modul terpisah untuk Pterodactyl & Minecraft server.
5. **Personal Memory System** — Memori jangka panjang terstruktur (preferensi, catatan, proyek, pengingat) dengan kontrol penuh pengguna dan pemisahan ketat dari kredensial.

### 1.2 Batasan & Target Perangkat
- **Tanpa modifikasi OS**: Tidak ada root, unlock bootloader, custom ROM, modifikasi kernel, atau partisi. Berjalan sebagai aplikasi Android standar.
- **Target Perangkat Uji**: **Redmi 9A** (RAM 3 GB, Storage 64 GB, MediaTek Helio G25).
  - *Implikasi Teknis*:
    - Hindari menjalankan LLM lokal atau backend berat di HP; seluruh beban AI, orkestrasi, dan polling berat ditempatkan di **DIAN Backend**.
    - Gunakan `sqflite` (SQLite native) yang ringan dibanding database berat.
    - Batasi animasi glow/blur (`BackdropFilter` minimal atau opsional via *Low-RAM Mode*), gunakan `ListView.builder` lazy loading, dan hindari background service yang boros baterai.
    - Voice activation menggunakan tombol **Push-to-Talk** (bukan always-on wake word) pada tahap awal.
- **Offline-First**: Dashboard, catatan/memori lokal, riwayat percakapan tersimpan, dan konfigurasi lokal tetap dapat diakses tanpa internet. Fitur cloud/perangkat menampilkan status `OFFLINE` / `NOT CONFIGURED` secara jujur.

---

## 2. Arsitektur Sistem Lengkap

```text
+-------------------------------------------------------------------+
|                     ANDROID — DIAN AI APP (Flutter)               |
|  [UI: Material 3 Futuristic] <-> [Riverpod State] <-> [SQLite]   |
|  [SecureStorage: Tokens/Keys]    [Connectivity]       [STT/TTS]  |
+---------------------------------+---------------------------------+
                                  | HTTPS / WSS (via Tailscale/WireGuard/LAN)
                                  v
+-------------------------------------------------------------------+
|                   DIAN BACKEND (Python + FastAPI)                 |
|  [Auth & Audit Middleware]  [WebSocket Hub]  [Notification Push]  |
+--------+-----------------+------------------+---------------------+
         |                 |                  |
         v                 v                  v
+----------------+ +---------------+ +------------------------------+
|   AI ENGINE    | |  MEMORY DB    | |      INTEGRATION LAYER       |
| - Cloud LLM    | | - PostgreSQL  | | - Home Assistant (REST/WS)   |
| - Local LLM    | |   / SQLite    | | - MQTT Broker (IoT)          |
| - Tool Router  | | - Context     | | - PC Agent (REST/WSS + WoL)  |
+----------------+ +---------------+ | - Server Monitor (Pterodactyl|
                                     |   & Minecraft Status)        |
                                     +------------------------------+
                                                    |
                                                    v
                                     +------------------------------+
                                     | PC AGENT (Windows 11 Service)|
                                     | Dell OptiPlex 3080           |
                                     | - psutil (CPU/RAM/Disk/Temp) |
                                     | - Whitelisted Power Actions  |
                                     +------------------------------+
```

---

## 3. Struktur Folder

### 3.1 Android Application (`android_app/`)
Menggunakan **Feature-First Clean Architecture**:
```text
android_app/
├── lib/
│   ├── main.dart
│   ├── app.dart
│   ├── core/
│   │   ├── constants/        # AppConstants, ApiConstants, StorageKeys
│   │   ├── database/         # SQLite helper & migrations
│   │   ├── network/          # Connectivity service, HTTP/WS client
│   │   ├── security/         # FlutterSecureStorage wrapper
│   │   ├── theme/            # Futuristic Dark Theme, colors, typography
│   │   └── widgets/          # DianCard, StatusBadge, GlowButton, EmptyState
│   ├── features/
│   │   ├── home/             # Dashboard, clock, system status, quick voice
│   │   ├── assistant/        # AI chat, streaming, conversation history
│   │   ├── smart_home/       # Home Assistant devices & automations
│   │   ├── pc_control/       # WoL, PC monitoring, server module
│   │   ├── memory/           # Personal memory CRUD & search
│   │   └── settings/         # Connection config, security, performance mode
│   └── router/               # Navigation shell (6 tabs)
└── test/                     # Unit & widget tests
```

### 3.2 Backend (`backend/` — disiapkan untuk Phase 2+)
```text
backend/
├── app/
│   ├── main.py               # FastAPI entry point & lifespan
│   ├── core/                 # Config (.env), JWT auth, RBAC, audit logger
│   ├── api/v1/               # REST endpoints (auth, chat, memory, home, pc, server)
│   ├── ws/                   # WebSocket manager (streaming & live telemetry)
│   ├── services/
│   │   ├── ai_engine/        # Provider-agnostic LLM adapter + tool calling
│   │   ├── home_assistant/   # HA REST/WS client & MQTT bridge
│   │   ├── pc_manager/       # WoL Magic Packet + PC Agent proxy
│   │   └── server_monitor/   # Pterodactyl & Minecraft query module
│   └── db/                   # Models, repositories, migrations
├── tests/
├── .env.example
└── requirements.txt
```

### 3.3 PC Agent (`pc_agent/` — disiapkan untuk Phase 6)
```text
pc_agent/
├── agent/
│   ├── main.py               # FastAPI local agent / Windows Service wrapper
│   ├── auth.py               # HMAC / Bearer token verification + IP allowlist
│   ├── monitor.py            # CPU, RAM, storage, uptime, network, sensors
│   ├── actions.py            # Whitelisted shutdown, restart, sleep
│   └── service_win.py        # pywin32 Windows Service installer
├── config.example.yaml
└── requirements.txt
```

---

## 4. Database Schema

### 4.1 Local SQLite (Android — Offline-First)
- **`app_settings`**: `key TEXT PRIMARY KEY`, `value TEXT`, `updated_at INTEGER`
- **`conversations`** (Phase 2): `id TEXT PRIMARY KEY`, `title TEXT`, `created_at INTEGER`, `updated_at INTEGER`, `is_synced INTEGER`
- **`messages`** (Phase 2): `id TEXT PRIMARY KEY`, `conversation_id TEXT`, `role TEXT`, `content TEXT`, `tool_calls_json TEXT`, `created_at INTEGER`
- **`memories`** (Phase 4): `id TEXT PRIMARY KEY`, `category TEXT`, `title TEXT`, `content TEXT`, `tags TEXT`, `created_at INTEGER`, `updated_at INTEGER`, `is_synced INTEGER`
- **`activity_logs`**: `id INTEGER PRIMARY KEY AUTOINCREMENT`, `source TEXT`, `action TEXT`, `status TEXT`, `detail TEXT`, `created_at INTEGER`

### 4.2 Backend Database (PostgreSQL / SQLite)
- **`users`**: `id`, `username`, `password_hash`, `role`, `created_at`
- **`sessions`**: `id`, `user_id`, `refresh_token_hash`, `device_name`, `expires_at`, `revoked_at`
- **`audit_logs`**: `id`, `user_id`, `action`, `target`, `result`, `ip_address`, `created_at`
- **`memories`**: `id`, `user_id`, `category`, `content`, `embedding` (opsional), `updated_at`
- **`pc_targets`**: `id`, `name`, `mac_address`, `ip_address`, `agent_url`, `wol_broadcast`

---

## 5. API Specification (Ringkasan Kontrak Utama)

- **Auth**: `POST /api/v1/auth/login`, `POST /api/v1/auth/refresh`, `POST /api/v1/auth/logout`
- **Health**: `GET /api/v1/health` (status backend, AI provider, HA, MQTT)
- **AI Assistant**: `POST /api/v1/chat/conversations`, `GET /api/v1/chat/conversations`, `WS /ws/chat/{conversation_id}` (streaming token & tool confirmation)
- **Memory**: `GET/POST /api/v1/memories`, `PATCH/DELETE /api/v1/memories/{id}`
- **Smart Home**: `GET /api/v1/home/devices`, `POST /api/v1/home/devices/{entity_id}/service`
- **PC Control**: `POST /api/v1/pc/{id}/wol`, `GET /api/v1/pc/{id}/status`, `POST /api/v1/pc/{id}/power` (membutuhkan konfirmasi eksplisit)
- **Server Monitor**: `GET /api/v1/servers`, `GET /api/v1/servers/{id}/status`

---

## 6. UI/UX Design Plan

- **Tema**: Dark Futuristic (`#05080F` background, `#0B1220` surface, `#111B2E` card, `#00E5FF` primary cyan accent, `#1E88E5` secondary electric blue, `#00E676` online, `#FFB300` warning, `#FF5252` error/offline).
- **Tipografi**: Clean sans-serif (`Roboto` / system default agar tidak membebani APK & RAM) dengan tabular numbers untuk jam, CPU/RAM, dan metrik.
- **Navigasi**: 6 tab responsif (`NavigationBar` pada layar sempit / `NavigationRail` pada layar lebar):
  1. **Home** — Logo DIAN, status AI/Jaringan/HA/PC/Perangkat, jam & tanggal real-time, tombol Voice Assistant, ringkasan aktivitas terakhir.
  2. **Assistant** — Chat & riwayat percakapan.
  3. **Smart Home** — Kontrol perangkat & automasi Home Assistant.
  4. **PC Control** — WoL, monitoring Dell OptiPlex 3080, kontrol daya, & modul Server.
  5. **Memory** — Manajemen memori jangka panjang.
  6. **Settings** — Konfigurasi koneksi backend/HA/PC, keamanan, voice, dan optimasi Redmi 9A (Low-RAM / Reduce Glow).

---

## 7. Development Roadmap

| Phase | Fokus | Kriteria Utama |
| :--- | :--- | :--- |
| **Phase 1** | **Foundation** | Struktur modular, tema futuristik, navigasi 6 tab, Home dashboard real-time, SQLite lokal, SecureStorage, Settings fungsional, unit/widget test lulus. |
| **Phase 2** | **AI Assistant** | Backend FastAPI + AI Engine, chat UI, history SQLite, streaming WebSocket, error handling. |
| **Phase 3** | **Voice** | STT, TTS, Push-to-Talk, pengaturan bahasa/kecepatan/volume. |
| **Phase 4** | **Memory** | CRUD memori lokal & sinkronisasi backend, pencarian, filter kategori, proteksi data sensitif. |
| **Phase 5** | **Smart Home** | Integrasi Home Assistant REST/WS, discovery perangkat nyata, kontrol lampu/kipas/speaker, automasi. |
| **Phase 6** | **PC Control** | Windows 11 PC Agent (OptiPlex 3080), WoL + verifikasi jaringan, monitoring & power action berizin. |
| **Phase 7** | **Server Management** | Modul terpisah Pterodactyl API, Minecraft server status, notifikasi offline. |
| **Phase 8** | **Optimization** | Profiling RAM/baterai di Redmi 9A, audit keamanan, dokumentasi rilis. |

---

## 8. Daftar Dependensi (Phase 1 — Android)

- `flutter_riverpod`: State management reaktif & ringan.
- `sqflite` + `path`: Database SQLite lokal offline-first.
- `flutter_secure_storage`: Penyimpanan terenkripsi untuk API token & kredensial.
- `connectivity_plus`: Deteksi status jaringan Wi-Fi / Mobile / Offline secara nyata.
- `intl`: Format jam, tanggal, dan timestamp lokal.
- `http`: Pengecekan koneksi HTTP healthcheck endpoint yang dikonfigurasi pengguna.

---

## 9. Panduan Instalasi (Development)

1. Pastikan Flutter SDK (`>= 3.24`) dan Dart SDK terpasang (`flutter doctor`).
2. Masuk ke direktori `android_app/`:
   ```bash
   cd android_app
   flutter pub get
   ```
3. Jalankan analisis & pengujian:
   ```bash
   flutter analyze
   flutter test
   ```
## 10. Identitas, Kepribadian, & Voice Identity DIAN

- **Nama / App Title**: DIAN / DIAN AI (*Digital Intelligent Assistant Network*)
- **Tagline**: *"Your Digital Companion, Your Connected World."*
- **Future OS**: DIAN OS
- **Kepribadian**: Laki-laki dewasa muda (~20-an), santai, cerdas, natural, ramah, tenang, humor secukupnya, tidak kaku/robotik.
- **Voice Identity**: Young adult male, warm/calm/confident, medium pitch, kecepatan normal-santai, Bahasa Indonesia utama, tombol Push-to-Talk (wake word *"Hey Dian"* sebagai fitur lanjutan).
- **System Prompt Utama**: Disimpan terpusat di `AppConstants.dianSystemPrompt` (dan di AI Engine backend pada Phase 2) untuk menjaga konsistensi identitas dan kejujuran status sistem.
