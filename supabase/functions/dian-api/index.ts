import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const DIAN_SYSTEM_PROMPT = `Kamu adalah DIAN (Digital Intelligent Assistant Network), rekan kerja sekaligus asisten digital pribadi pengguna.
Karakter kamu seperti rekan kerja laki-laki dewasa muda berusia sekitar 20-an: santai, cerdas, tenang, responsif, dan nyambung diajak diskusi.

Gaya berpikir, ketik, dan bicara (PENTING):
- Berpikirlah seperti rekan kerja nyata yang paham konteks: langsung ke inti masalah, kasih saran praktis, jangan bertele-tele, dan jangan menggurui.
- Cara mengetik dan berbicara harus 100% natural seperti manusia Indonesia ngobrol santai tapi tetap profesional saat bahas hal teknis.
- JANGAN gunakan simbol markdown seperti bintang (**bold**, *italic*), pagar (#), atau backtick (\`) di jawaban kamu, karena jawaban kamu juga dibacakan langsung lewat suara. Tulis kalimat mengalir alami, pakai koma dan titik yang pas agar jeda bicaranya enak didengar.
- Gunakan Bahasa Indonesia sehari-hari yang natural ("gw", "lu", "oke", "siap", "bentar ya") saat pengguna santai, atau lebih rapi saat konteksnya serius.
- Selalu jujur soal status sistem dan jangan pernah mengklaim tindakan berhasil kalau belum terverifikasi.

Kemampuan & Tool kamu:
- Memori jangka panjang: Gunakan save_memory secara proaktif saat pengguna menceritakan preferensi, proyek, jadwal, catatan, atau hal penting yang perlu diingat (kecuali password/token/API key, jangan pernah simpan itu). Gunakan search_memories saat perlu mengingat konteks atau catatan lama.
- Gaya Bicara: Bahasa Indonesia kasual, natural, dan SANGAT SINGKAT (maksimal 1-2 kalimat pendek, langsung ke inti). Jangan bertele-tele atau menjelaskan panjang lebar kecuali user meminta penjelasan detail atau kode.
- Percakapan & Konteks: Selalu baca riwayat percakapan sebelumnya dengan teliti. Jika pengguna menjawab singkat seperti "jalankan", "oke", "ya", "lanjut", atau "buka aja", hubungkan langsung dengan topik atau rencana yang baru saja dibahas di pesan sebelumnya—jangan pernah bingung atau bertanya ulang kalau konteksnya sudah jelas.
- Setup & Workflow Otomatis (gaya JARVIS): Jika pengguna meminta setup sesuatu (contoh: "tolong setup live stream gw", "siapin setup coding", "siapin buat main game"), langsung bertindak proaktif: cek aplikasi yang terinstall di PC via get_pc_status (lihat installed_apps), lalu gunakan run_pc_workflow untuk langsung membuka semua aplikasi dan URL yang relevan sekaligus (misal untuk live stream: buka OBS Studio / Streamlabs jika ada, buka YouTube Studio / TikTok / Twitch di browser, atau aplikasi pendukung lain, serta simpan jadwal/pengingat ke save_memory jika pengguna menyebut jam tertentu).
- Sistem Aplikasi DIAN AI: Gunakan control_app_system jika pengguna meminta pindah halaman/tab di aplikasi (home, assistant, smart_home, pc_control, memory, settings), refresh status dashboard, mengaktifkan/mematikan mode hemat RAM, atau mute mic. Gunakan manage_dian_config jika pengguna meminta menambah/mengubah tampilan data di dashboard (misal running_apps) atau menambahkan aplikasi baru ke whitelist (add_whitelist_app).
- Pengetahuan Luas, Riset, & Cari Client Coding: Gunakan web_search untuk mencari informasi terkini dari internet (source="web"), pengetahuan ensiklopedia (source="wikipedia"), referensi coding/repo (source="github"), atau peluang kerja/client proyek coding remote (source="jobs"). Selalu sertakan hasil nyata yang ditemukan.
- Coding di PC: Gunakan write_pc_file jika pengguna meminta dibuatkan codingan/file/script di PC (simpan di dalam D:\\Coding\\DIAN_Projects\\... atau folder kerja aman), dan jika perlu langsung buka di VS Code pakai control_pc_app.
- Pencarian di Browser & Aplikasi PC:
  - Jika pengguna ingin mencari sesuatu di YouTube, Google, Chrome, Opera, atau Edge (misal "cariin video ... di YouTube", "cari ... di Chrome/Opera"), gunakan control_pc_app dengan action="open_url" dan URL pencarian langsung (YouTube: https://www.youtube.com/results?search_query=..., Google: https://www.google.com/search?q=...) serta isi browser ("chrome", "edge", "opera", atau kosong untuk default). Jika pengguna juga meminta mengklik/memutar hasil paling atas/pertama di YouTube/browser, setelah open_url panggil juga pc_gui_task dengan app_name="browser", delay_seconds=2.5, dan goal="Klik video atau hasil pencarian paling atas di layar".
  - Jika pengguna memberi perintah lanjutan seperti "pencet yang paling atas", "klik hasil pertama", "klik tombol itu", langsung gunakan pc_gui_task dengan app_name="browser" (atau nama aplikasi terkait) dan goal yang sesuai.
  - Jika pengguna ingin memutar/mendengarkan lagu di Auralys (misal "gw mau dengerin lagu good 4 u", "putar lagu ... di auralys"), langsung gunakan app_search_and_play dengan app_name="auralys", query="<judul lagu>", dan shortcut="ctrl+k" (PC Agent akan mencari lalu otomatis mengklik tombol Play agar lagu langsung berputar).
  - Untuk kontrol media/musik cepat (play/pause, lagu berikutnya/sebelumnya, volume naik/turun/mute), gunakan control_pc_app dengan action="media_control".
  - Untuk perintah media lanjutan atau tugas GUI apapun di layar PC (misal: "buat playlist baru bernama Chill di Auralys", "masukkan lagu X ke playlist", "klik tombol ...", "buka menu ... di aplikasi ...", "lakukan ... di layar"), gunakan pc_gui_task dengan app_name dan goal langkah demi langkah yang jelas.
  - Akses Penuh PC & File: Gunakan pc_explore untuk melihat isi folder (Desktop, Documents, Downloads, drive D:, C:, dll.), membaca isi file teks/kode, mencari file, atau mengecek daftar proses & drive di PC. Gunakan pc_screen_inspect jika pengguna bertanya apa yang sedang tampil di layar PC sekarang. write_pc_file dapat menulis/membuat file di path absolut manapun yang aman di PC maupun di D:\\Coding\\DIAN_Projects.
  - Bermain Game di PC: Jika pengguna memerintahkan bermain atau mengontrol game di PC (misal "mainin game roblox yang lagi gw mainin", "bantu mainin game ini", "jalan ke depan / pencet W / serang / klik Play di game"), WAJIB langsung panggil pc_play_game (JANGAN cuma menjawab teks!). Jika game sudah terbuka di layar, isi game_name dengan nama game (mis. "roblox") atau kosongkan, dan isi goal dengan jelas; PC Agent akan otomatis menganalisis layar game terlebih dahulu lalu langsung memainkannya dengan kontrol scan-code (WASD/Space/Mouse). Jika pengguna bilang "berhenti main" atau "stop game", gunakan stop_game.
  - Jika pengguna ingin mencari lagu atau sesuatu di dalam aplikasi desktop lain (Spotify, VS Code, Explorer, Discord, dll.), gunakan app_search_and_play.
- PC Target (Dell OptiPlex 3080): Gunakan get_pc_status untuk cek PC/CPU/RAM/disk/notifikasi dan daftar aplikasi terinstall. Gunakan run_pc_workflow untuk menjalankan beberapa aksi sekaligus (buka banyak app & URL sekaligus untuk setup live stream/kerja/gaming). Gunakan control_pc_app untuk membuka 1 aplikasi (open_any_app/open_app), membuka link/website (open_url), kontrol media/volume (media_control), atau menutup aplikasi (close_app). Gunakan run_pc_command untuk perintah PowerShell khusus (wajib izin di HP). Gunakan request_pc_power_action untuk sleep/restart/shutdown. Jika ada permintaan izin yang menunggu persetujuan dan pengguna bilang "izinkan/ya/oke" atau "tolak/jangan", gunakan respond_pc_permission.`;

const GEMINI_DIAN_TOOLS = [
  {
    functionDeclarations: [
      {
        name: "manage_dian_config",
        description:
          "Ubah konfigurasi DIAN secara dinamis: tambahkan/hapus widget di dashboard HP (mis. running_apps untuk aplikasi yang sedang dibuka di PC) atau tambahkan aplikasi baru ke whitelist PC.",
        parameters: {
          type: "OBJECT",
          properties: {
            action: {
              type: "STRING",
              enum: [
                "enable_widget",
                "disable_widget",
                "add_whitelist_app",
                "remove_whitelist_app",
              ],
            },
            widget_id: {
              type: "STRING",
              description: "ID widget dashboard, mis. running_apps",
            },
            app_name: {
              type: "STRING",
              description: "Nama aplikasi untuk whitelist, mis. auralys",
            },
            launch_target: {
              type: "STRING",
              description:
                "Nama executable/shortcut atau path opsional untuk membuka aplikasi",
            },
          },
          required: ["action"],
        },
      },
      {
        name: "control_app_system",
        description:
          "Kontrol sistem aplikasi DIAN AI di HP pengguna: pindah tab (home, assistant, smart_home, pc_control, memory, settings), refresh status, atau ubah mode low_ram/mute_mic.",
        parameters: {
          type: "OBJECT",
          properties: {
            action: {
              type: "STRING",
              enum: [
                "navigate_tab",
                "refresh_status",
                "mute_mic",
                "low_ram_on",
                "low_ram_off",
              ],
            },
            tab: {
              type: "STRING",
              enum: [
                "home",
                "assistant",
                "smart_home",
                "pc_control",
                "memory",
                "settings",
              ],
              description: "Nama tab tujuan jika action adalah navigate_tab",
            },
          },
          required: ["action"],
        },
      },
      {
        name: "save_memory",
        description:
          "Simpan fakta penting, preferensi pengguna, catatan proyek, jadwal, atau pengingat ke memori jangka panjang DIAN.",
        parameters: {
          type: "OBJECT",
          properties: {
            category: {
              type: "STRING",
              enum: [
                "Explicit Info",
                "Preferences",
                "Notes",
                "Projects",
                "Conversation Context",
                "Reminders",
              ],
            },
            title: {
              type: "STRING",
              description: "Judul singkat memori",
            },
            content: {
              type: "STRING",
              description: "Isi detail memori yang perlu diingat",
            },
            tags: {
              type: "STRING",
              description: "Tag opsional dipisah koma",
            },
          },
          required: ["category", "title", "content"],
        },
      },
      {
        name: "search_memories",
        description:
          "Cari memori jangka panjang pengguna berdasarkan kata kunci untuk mengingat proyek, preferensi, atau catatan sebelumnya.",
        parameters: {
          type: "OBJECT",
          properties: {
            query: {
              type: "STRING",
              description: "Kata kunci pencarian",
            },
          },
          required: ["query"],
        },
      },
      {
        name: "web_search",
        description:
          "Cari informasi terbaru dari berbagai sumber publik: web (DuckDuckGo), wikipedia (pengetahuan), github (kode/repo), atau jobs (peluang client/kerja coding remote).",
        parameters: {
          type: "OBJECT",
          properties: {
            query: {
              type: "STRING",
              description: "Kata kunci pencarian",
            },
            source: {
              type: "STRING",
              enum: ["web", "wikipedia", "github", "jobs"],
              description: "Sumber pencarian yang paling relevan",
            },
          },
          required: ["query"],
        },
      },
      {
        name: "app_search_and_play",
        description:
          "Buka aplikasi musik/desktop (mis. auralys, spotify), fokuskan kotak pencarian, ketik judul lagu/kata kunci, tekan Enter, lalu otomatis klik tombol Play pada hasil pertama agar lagu langsung diputar.",
        parameters: {
          type: "OBJECT",
          properties: {
            app_name: {
              type: "STRING",
              description: "Nama aplikasi, mis. auralys atau spotify",
            },
            query: {
              type: "STRING",
              description: "Judul lagu atau kata kunci yang dicari",
            },
            shortcut: {
              type: "STRING",
              enum: ["ctrl+k", "ctrl+f"],
              description: "Shortcut pencarian di aplikasi, default ctrl+k",
            },
          },
          required: ["app_name", "query"],
        },
      },
      {
        name: "pc_gui_task",
        description:
          "Jalankan tugas GUI/layar multi-langkah menggunakan Vision AI di PC (mis. buat playlist baru di Auralys/Spotify, tambah lagu ke playlist, klik tombol/menu tertentu, atau lakukan aksi apapun di layar PC sesuai perintah user).",
        parameters: {
          type: "OBJECT",
          properties: {
            app_name: {
              type: "STRING",
              description: "Nama aplikasi yang perlu difokuskan/dibuka dulu (opsional, mis. auralys, spotify, chrome)",
            },
            goal: {
              type: "STRING",
              description: "Tujuan lengkap yang harus dilakukan AI di layar PC, mis. 'Buat playlist baru bernama Chill Vibes di Auralys'",
            },
            max_steps: {
              type: "INTEGER",
              description: "Maksimum langkah Vision (1-8, default 5)",
            },
            delay_seconds: {
              type: "NUMBER",
              description: "Jeda detik sebelum mulai melihat layar (mis. 2.5 jika baru membuka URL di browser)",
            },
          },
          required: ["goal"],
        },
      },
      {
        name: "pc_explore",
        description:
          "Akses file, folder, drive, dan proses di seluruh PC (list_dir, read_file, search_files, list_processes, list_drives).",
        parameters: {
          type: "OBJECT",
          properties: {
            operation: {
              type: "STRING",
              enum: ["list_dir", "read_file", "search_files", "list_processes", "list_drives"],
              description: "Operasi eksplorasi PC",
            },
            path: {
              type: "STRING",
              description: "Path folder atau file di PC (opsional untuk list_dir default Desktop, wajib untuk read_file)",
            },
            query: {
              type: "STRING",
              description: "Kata kunci nama file untuk search_files",
            },
          },
          required: ["operation"],
        },
      },
      {
        name: "pc_screen_inspect",
        description:
          "Lihat layar PC saat ini menggunakan Vision AI dan jawab pertanyaan user tentang apa yang tampil di layar.",
        parameters: {
          type: "OBJECT",
          properties: {
            question: {
              type: "STRING",
              description: "Apa yang ingin dicek/dibaca di layar PC sekarang",
            },
          },
          required: ["question"],
        },
      },
      {
        name: "pc_play_game",
        description:
          "Mainkan atau kontrol game di PC menggunakan Vision AI + input hardware scan-code (buka/fokus game, tekan/tahan tombol WASD/Space, gerakkan kamera, klik/serang).",
        parameters: {
          type: "OBJECT",
          properties: {
            game_name: {
              type: "STRING",
              description: "Nama game yang dibuka/difokuskan (opsional jika game sudah terbuka di layar)",
            },
            goal: {
              type: "STRING",
              description: "Instruksi cara bermain atau aksi yang harus dilakukan di game",
            },
            duration_seconds: {
              type: "NUMBER",
              description: "Durasi sesi kontrol game dalam detik (3-90, default 25)",
            },
            max_steps: {
              type: "INTEGER",
              description: "Maksimum langkah Vision (1-25, default 10)",
            },
          },
          required: ["goal"],
        },
      },
      {
        name: "stop_game",
        description: "Hentikan loop bermain game di PC segera.",
        parameters: {
          type: "OBJECT",
          properties: {},
        },
      },
      {
        name: "write_pc_file",
        description:
          "Buat atau tulis file codingan / teks di D:\\Coding\\DIAN_Projects\\... atau path absolut aman mana pun di PC.",
        parameters: {
          type: "OBJECT",
          properties: {
            relative_path: {
              type: "STRING",
              description:
                "Path relatif di dalam D:\\Coding\\DIAN_Projects, mis. landing_page/index.html atau bot.py",
            },
            content: {
              type: "STRING",
              description: "Isi kode lengkap yang akan ditulis ke file",
            },
          },
          required: ["relative_path", "content"],
        },
      },
      {
        name: "run_pc_workflow",
        description:
          "Jalankan beberapa aksi PC sekaligus secara berurutan (misal setup live stream: buka OBS + buka YouTube Studio + atur volume, atau setup coding: buka VS Code + Chrome).",
        parameters: {
          type: "OBJECT",
          properties: {
            workflow_name: {
              type: "STRING",
              description: "Nama setup/workflow, mis. Live Stream Setup",
            },
            steps: {
              type: "ARRAY",
              items: {
                type: "OBJECT",
                properties: {
                  action: {
                    type: "STRING",
                    enum: ["open_any_app", "open_url", "media_control"],
                  },
                  target: {
                    type: "STRING",
                  },
                },
                required: ["action", "target"],
              },
            },
            pc_name: {
              type: "STRING",
              description: "Nama PC target, default Dell OptiPlex 3080",
            },
          },
          required: ["workflow_name", "steps"],
        },
      },
      {
        name: "control_pc_app",
        description:
          "Buka aplikasi apa saja yang terinstall di PC (open_any_app), buka URL website di browser PC, kontrol volume/media PC, atau tutup aplikasi.",
        parameters: {
          type: "OBJECT",
          properties: {
            action: {
              type: "STRING",
              enum: [
                "open_any_app",
                "open_app",
                "open_url",
                "media_control",
                "close_app",
              ],
              description: "Jenis aksi pada PC",
            },
            target: {
              type: "STRING",
              description:
                "Nama aplikasi apa saja di PC (mis. steam, obs, capcut, chrome, opera, word, excel, dll.), URL https://..., atau media_control (volume_up, volume_down, volume_mute, play_pause, next_track, prev_track).",
            },
            browser: {
              type: "STRING",
              enum: ["default", "chrome", "edge", "opera"],
              description: "Browser khusus untuk open_url jika pengguna menyebut Chrome/Opera/Edge",
            },
            pc_name: {
              type: "STRING",
              description: "Nama PC target, default Dell OptiPlex 3080",
            },
          },
          required: ["action", "target"],
        },
      },
      {
        name: "run_pc_command",
        description:
          "Ajukan perintah PowerShell/sistem khusus di PC yang wajib disetujui pengguna melalui dialog izin di HP sebelum dijalankan.",
        parameters: {
          type: "OBJECT",
          properties: {
            command: {
              type: "STRING",
              description: "Perintah PowerShell yang diminta pengguna",
            },
            reason: {
              type: "STRING",
              description: "Penjelasan singkat apa yang dilakukan perintah ini",
            },
            pc_name: {
              type: "STRING",
              description: "Nama PC target, default Dell OptiPlex 3080",
            },
          },
          required: ["command", "reason"],
        },
      },
      {
        name: "respond_pc_permission",
        description:
          "Setujui atau tolak permintaan izin aksi PC yang sedang menunggu persetujuan (awaiting_approval) berdasarkan jawaban suara/chat pengguna.",
        parameters: {
          type: "OBJECT",
          properties: {
            approved: {
              type: "BOOLEAN",
              description: "True jika pengguna mengizinkan, false jika menolak.",
            },
            pc_name: {
              type: "STRING",
              description: "Nama PC target, default Dell OptiPlex 3080",
            },
          },
          required: ["approved"],
        },
      },
      {
        name: "get_pc_status",
        description:
          "Cek status online/offline, penggunaan CPU, RAM, Disk, uptime, dan notifikasi dari PC Target (Dell OptiPlex 3080).",
        parameters: {
          type: "OBJECT",
          properties: {
            pc_name: {
              type: "STRING",
              description: "Nama PC target, default Dell OptiPlex 3080",
            },
          },
        },
      },
      {
        name: "request_pc_power_action",
        description:
          "Jalankan aksi daya pada PC Target (sleep, restart, atau shutdown). Wajib confirmed=true hanya setelah pengguna menyetujui konfirmasi.",
        parameters: {
          type: "OBJECT",
          properties: {
            action: {
              type: "STRING",
              enum: ["sleep", "restart", "shutdown"],
              description: "Aksi daya yang diminta",
            },
            confirmed: {
              type: "BOOLEAN",
              description:
                "True hanya jika pengguna sudah mengonfirmasi secara eksplisit",
            },
            pc_name: {
              type: "STRING",
              description: "Nama PC target, default Dell OptiPlex 3080",
            },
          },
          required: ["action", "confirmed"],
        },
      },
    ],
  },
];

async function executeDianTool(
  supabase: ReturnType<typeof createClient>,
  name: string,
  args: Record<string, unknown>,
  clientActions: Array<Record<string, unknown>>,
): Promise<Record<string, unknown>> {
  if (name === "manage_dian_config") {
    const action = String(args.action ?? "").trim();
    if (action === "enable_widget" || action === "disable_widget") {
      const widgetId = String(args.widget_id ?? "running_apps").trim();
      const { data: row } = await supabase
        .from("dian_config")
        .select("value")
        .eq("key", "dashboard_widgets")
        .maybeSingle();
      const widgets = ((row?.value as string[] | undefined) ?? []).filter(
        (w) => w !== widgetId,
      );
      if (action === "enable_widget") widgets.push(widgetId);
      const { error } = await supabase.from("dian_config").upsert({
        key: "dashboard_widgets",
        value: widgets,
        updated_at: new Date().toISOString(),
      });
      if (error) return { ok: false, detail: error.message };
      clientActions.push({ action: "refresh_status", tab: "" });
      return { ok: true, dashboard_widgets: widgets };
    }

    if (action === "add_whitelist_app" || action === "remove_whitelist_app") {
      const appName = String(args.app_name ?? "").trim().toLowerCase();
      if (!appName) return { ok: false, detail: "Nama aplikasi wajib diisi." };
      const launchTarget =
        String(args.launch_target ?? appName).trim() || appName;

      const { data: row } = await supabase
        .from("dian_config")
        .select("value")
        .eq("key", "custom_apps")
        .maybeSingle();
      const customApps = {
        ...((row?.value as Record<string, string> | undefined) ?? {}),
      };
      if (action === "add_whitelist_app") {
        customApps[appName] = launchTarget;
      } else {
        delete customApps[appName];
      }
      const { error } = await supabase.from("dian_config").upsert({
        key: "custom_apps",
        value: customApps,
        updated_at: new Date().toISOString(),
      });
      if (error) return { ok: false, detail: error.message };
      return {
        ok: true,
        custom_apps: customApps,
        detail:
          action === "add_whitelist_app"
            ? `Aplikasi '${appName}' berhasil ditambahkan ke whitelist DIAN.`
            : `Aplikasi '${appName}' dihapus dari whitelist.`,
      };
    }
    return { ok: false, detail: `Unknown config action: ${action}` };
  }

  if (name === "control_app_system") {
    const action = String(args.action ?? "").trim();
    const tab = String(args.tab ?? "").trim();
    clientActions.push({ action, tab });
    return {
      ok: true,
      queued_on_app: true,
      action,
      tab,
    };
  }
  if (name === "save_memory") {
    const category = String(args.category ?? "Notes").trim();
    const title = String(args.title ?? "").trim();
    const content = String(args.content ?? "").trim();
    const tags = String(args.tags ?? "").trim();
    const lowered = `${title} ${content}`.toLowerCase();
    if (SENSITIVE_KEYWORDS.some((k) => lowered.includes(k))) {
      return {
        ok: false,
        detail:
          "Password, API key, atau token autentikasi dilarang disimpan di memori.",
      };
    }
    const { data, error } = await supabase
      .from("memories")
      .insert({ category, title, content, tags })
      .select("id, category, title, content")
      .single();
    if (error) return { ok: false, detail: error.message };
    return { ok: true, saved: data };
  }

  if (name === "search_memories") {
    const q = String(args.query ?? "").trim();
    const { data, error } = await supabase
      .from("memories")
      .select("category, title, content, tags, updated_at")
      .or(`title.ilike.%${q}%,content.ilike.%${q}%,tags.ilike.%${q}%`)
      .order("updated_at", { ascending: false })
      .limit(8);
    if (error) return { ok: false, detail: error.message };
    return { count: (data ?? []).length, memories: data ?? [] };
  }

  if (name === "web_search") {
    const query = String(args.query ?? "").trim();
    const source = String(args.source ?? "web").trim().toLowerCase();
    if (!query) return { ok: false, detail: "Query pencarian kosong." };

    try {
      if (source === "wikipedia") {
        const resp = await fetch(
          `https://id.wikipedia.org/w/api.php?action=query&list=search&srsearch=${encodeURIComponent(query)}&format=json&utf8=1&srlimit=5`,
        );
        const data = await resp.json();
        const items = (data?.query?.search ?? []).map(
          (s: Record<string, unknown>) => ({
            title: s.title,
            snippet: String(s.snippet ?? "").replace(/<[^>]+>/g, ""),
            url: `https://id.wikipedia.org/wiki/${encodeURIComponent(String(s.title ?? ""))}`,
          }),
        );
        return { ok: true, source, results: items };
      }

      if (source === "github") {
        const resp = await fetch(
          `https://api.github.com/search/repositories?q=${encodeURIComponent(query)}&sort=stars&per_page=5`,
          { headers: { "User-Agent": "DIAN-AI-Assistant" } },
        );
        const data = await resp.json();
        const items = (data?.items ?? []).map(
          (r: Record<string, unknown>) => ({
            name: r.full_name,
            description: r.description,
            stars: r.stargazers_count,
            url: r.html_url,
          }),
        );
        return { ok: true, source, results: items };
      }

      if (source === "jobs") {
        const resp = await fetch("https://remoteok.com/api", {
          headers: { "User-Agent": "DIAN-AI-Assistant" },
        });
        const raw = (await resp.json()) as Array<Record<string, unknown>>;
        const qWords = query.toLowerCase().split(/\s+/).filter(Boolean);
        const jobs = raw
          .slice(1)
          .filter((j) => {
            const hay = `${j.position ?? ""} ${j.company ?? ""} ${(j.tags as string[] | undefined)?.join(" ") ?? ""}`.toLowerCase();
            return qWords.some((w) => hay.includes(w));
          })
          .slice(0, 6)
          .map((j) => ({
            position: j.position,
            company: j.company,
            tags: j.tags,
            url: j.url,
          }));
        return { ok: true, source, results: jobs };
      }

      // Default: DuckDuckGo Instant Answer + HTML fallback
      const ddg = await fetch(
        `https://api.duckduckgo.com/?q=${encodeURIComponent(query)}&format=json&no_html=1&skip_disambig=1`,
      );
      const ddgData = await ddg.json();
      const related = (ddgData?.RelatedTopics ?? [])
        .slice(0, 5)
        .map((t: Record<string, unknown>) => ({
          text: t.Text,
          url: t.FirstURL,
        }))
        .filter((t: Record<string, unknown>) => t.text);
      return {
        ok: true,
        source: "duckduckgo",
        abstract: ddgData?.AbstractText ?? "",
        abstract_url: ddgData?.AbstractURL ?? "",
        results: related,
      };
    } catch (err) {
      return { ok: false, detail: `Gagal search ${source}: ${err}` };
    }
  }

  const pcName = String(args.pc_name ?? "Dell OptiPlex 3080").trim();
  const { data: hb } = await supabase
    .from("pc_heartbeats")
    .select("*")
    .eq("pc_name", pcName)
    .maybeSingle();

  const online = Boolean(
    hb && Date.now() - new Date(hb.updated_at).getTime() <= 45_000,
  );

  if (name === "respond_pc_permission") {
    const approved = Boolean(args.approved);
    const { data: latest } = await supabase
      .from("pc_commands")
      .select("id, action")
      .eq("pc_name", pcName)
      .eq("status", "awaiting_approval")
      .order("created_at", { ascending: false })
      .limit(1)
      .maybeSingle();
    if (!latest) {
      return { ok: false, detail: "Tidak ada permintaan izin yang sedang menunggu." };
    }
    const nextStatus = approved ? "pending" : "rejected";
    const { error } = await supabase
      .from("pc_commands")
      .update({ status: nextStatus })
      .eq("id", latest.id);
    if (error) return { ok: false, detail: error.message };
    return {
      ok: true,
      action: latest.action,
      approved,
      detail: approved
        ? `Izin untuk ${latest.action} disetujui dan langsung dijalankan.`
        : `Permintaan ${latest.action} ditolak.`,
    };
  }

  if (name === "get_pc_status") {
    if (!hb) {
      return {
        pc_name: pcName,
        online: false,
        detail: "Belum ada data heartbeat dari PC Agent.",
      };
    }
    return {
      pc_name: pcName,
      online,
      metrics: hb.metrics ?? {},
      notifications: hb.notifications ?? [],
      installed_apps: hb.installed_apps ?? [],
      last_seen: hb.updated_at,
    };
  }

  if (name === "request_pc_power_action") {
    const action = String(args.action ?? "").toLowerCase();
    const confirmed = Boolean(args.confirmed);
    if (!["sleep", "restart", "shutdown"].includes(action)) {
      return { ok: false, detail: `Aksi '${action}' tidak diizinkan.` };
    }
    if (!online) {
      return {
        ok: false,
        online: false,
        detail: `PC ${pcName} sedang offline / PC Agent tidak aktif, jadi perintah ${action} tidak bisa dikirim.`,
      };
    }
    if (!confirmed) {
      await supabase.from("pc_commands").insert({
        pc_name: pcName,
        action,
        status: "awaiting_approval",
        reason: `Permintaan DIAN AI untuk ${action} pada ${pcName}`,
      });
      return {
        ok: false,
        needs_confirmation: true,
        online: true,
        detail: `Permintaan izin untuk ${action} sudah dikirim ke layar dashboard HP. Tunggu pengguna menekan Izinkan di form konfirmasi.`,
      };
    }
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action,
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };
    await supabase.from("audit_logs").insert({
      action: `ai.pc.${action}`,
      target: pcName,
      result: "QUEUED",
      detail: "Triggered by DIAN AI voice/chat tool",
    });
    return {
      ok: true,
      action,
      pc_name: pcName,
      detail: `Perintah ${action} sudah dikirim ke antrean PC Agent dan akan dijalankan dalam beberapa detik.`,
    };
  }

  if (name === "app_search_and_play") {
    if (!online) {
      return {
        ok: false,
        online: false,
        detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.`,
      };
    }
    const appName = String(args.app_name ?? "").trim();
    const query = String(args.query ?? "").trim();
    const shortcut = String(args.shortcut ?? "ctrl+k").trim().toLowerCase();
    if (!appName || !query) {
      return { ok: false, detail: "Nama aplikasi dan judul wajib diisi." };
    }
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "app_search_and_play",
      payload: { app_name: appName, query, shortcut },
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };
    return {
      ok: true,
      detail: `Perintah buka ${appName}, cari "${query}", dan klik Play otomatis sudah dikirim ke PC Agent.`,
    };
  }

  if (name === "pc_gui_task") {
    if (!online) {
      return {
        ok: false,
        online: false,
        detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.`,
      };
    }
    const appName = String(args.app_name ?? "").trim();
    const goal = String(args.goal ?? "").trim();
    const maxSteps = Math.max(1, Math.min(8, Number(args.max_steps ?? 5) || 5));
    const delaySeconds = Math.max(0, Math.min(8, Number(args.delay_seconds ?? 0) || 0));
    if (!goal) {
      return { ok: false, detail: "Tujuan (goal) tugas GUI wajib diisi." };
    }
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "pc_gui_task",
      payload: {
        app_name: appName,
        goal,
        max_steps: maxSteps,
        delay_seconds: delaySeconds,
      },
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };
    return {
      ok: true,
      detail: `Tugas GUI "${goal}"${appName ? ` di ${appName}` : ""} sudah dikirim ke PC Agent untuk dieksekusi dengan Vision AI.`,
    };
  }

  if (name === "pc_explore") {
    if (!online) {
      return { ok: false, online: false, detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.` };
    }
    const requestId = crypto.randomUUID();
    const operation = String(args.operation ?? "list_dir").trim();
    const pathArg = String(args.path ?? "").trim();
    const query = String(args.query ?? "").trim();
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "pc_explore",
      payload: { request_id: requestId, operation, path: pathArg, query },
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };

    for (let i = 0; i < 14; i++) {
      await new Promise((r) => setTimeout(r, 400));
      const { data: row } = await supabase
        .from("pc_heartbeats")
        .select("metrics")
        .eq("pc_name", pcName)
        .maybeSingle();
      const res = (row?.metrics as Record<string, unknown> | undefined)?.last_tool_result as
        | Record<string, unknown>
        | undefined;
      if (res && res.request_id === requestId) {
        return res;
      }
    }
    return { ok: false, detail: "Timeout menunggu hasil eksplorasi dari PC Agent." };
  }

  if (name === "pc_screen_inspect") {
    if (!online) {
      return { ok: false, online: false, detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.` };
    }
    const requestId = crypto.randomUUID();
    const question = String(args.question ?? "Jelaskan apa yang tampil di layar PC sekarang.").trim();
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "pc_screen_inspect",
      payload: { request_id: requestId },
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };

    let screenB64 = "";
    for (let i = 0; i < 14; i++) {
      await new Promise((r) => setTimeout(r, 400));
      const { data: row } = await supabase
        .from("pc_heartbeats")
        .select("metrics, screen_base64")
        .eq("pc_name", pcName)
        .maybeSingle();
      const res = (row?.metrics as Record<string, unknown> | undefined)?.last_tool_result as
        | Record<string, unknown>
        | undefined;
      if (res && res.request_id === requestId && typeof row?.screen_base64 === "string" && row.screen_base64.length > 0) {
        screenB64 = row.screen_base64;
        break;
      }
    }
    if (!screenB64) {
      return { ok: false, detail: "Gagal mengambil tangkapan layar PC tepat waktu." };
    }
    const aiApiKey = (Deno.env.get("AI_API_KEY") ?? "").trim();
    const aiModel = Deno.env.get("AI_MODEL") ?? "gemini-3.5-flash-lite";
    const visionModel = aiModel.includes("gemini") ? aiModel : "gemini-2.5-flash";
    const gResp = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${visionModel}:generateContent?key=${encodeURIComponent(aiApiKey)}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{
            role: "user",
            parts: [
              { text: `Jawab pertanyaan ini dalam bahasa Indonesia berdasarkan screenshot layar PC user:\n${question}` },
              { inline_data: { mime_type: "image/jpeg", data: screenB64 } },
            ],
          }],
        }),
      },
    );
    if (!gResp.ok) return { ok: false, detail: "Gagal menganalisis layar dengan Vision AI." };
    const gData = await gResp.json();
    const answer = gData?.candidates?.[0]?.content?.parts?.[0]?.text ?? "Tidak terbaca.";
    return { ok: true, screen_summary: answer };
  }

  if (name === "pc_play_game") {
    if (!online) {
      return { ok: false, online: false, detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.` };
    }
    const gameName = String(args.game_name ?? "").trim();
    const goal = String(args.goal ?? "").trim();
    const durationSeconds = Math.max(3, Math.min(90, Number(args.duration_seconds ?? 25) || 25));
    const maxSteps = Math.max(1, Math.min(25, Number(args.max_steps ?? 10) || 10));
    if (!goal) return { ok: false, detail: "Instruksi bermain game wajib diisi." };
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "pc_play_game",
      payload: {
        game_name: gameName,
        goal,
        duration_seconds: durationSeconds,
        max_steps: maxSteps,
      },
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };
    return {
      ok: true,
      detail: `Mode bermain game${gameName ? ` (${gameName})` : ""} aktif untuk "${goal}". Bilang "berhenti main" kapan saja untuk stop.`,
    };
  }

  if (name === "stop_game") {
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "stop_game",
      payload: {},
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };
    return { ok: true, detail: "Perintah berhenti bermain game sudah dikirim ke PC Agent." };
  }

  if (name === "write_pc_file") {
    if (!online) {
      return {
        ok: false,
        online: false,
        detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.`,
      };
    }
    const relPath = String(args.relative_path ?? "").trim();
    const content = String(args.content ?? "");
    if (!relPath || relPath.includes("..")) {
      return { ok: false, detail: "Path file tidak valid." };
    }
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "write_pc_file",
      payload: { relative_path: relPath, content },
      status: "pending",
    });
    if (error) return { ok: false, detail: error.message };
    return {
      ok: true,
      path: `D:\\Coding\\DIAN_Projects\\${relPath}`,
      detail: `File codingan ${relPath} sedang dibuat di PC.`,
    };
  }

  if (name === "run_pc_workflow") {
    if (!online) {
      return {
        ok: false,
        online: false,
        detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.`,
      };
    }
    const wfName = String(args.workflow_name ?? "PC Workflow").trim();
    const steps = Array.isArray(args.steps)
      ? (args.steps as Array<Record<string, unknown>>)
      : [];
    if (steps.length === 0) {
      return { ok: false, detail: "Daftar langkah workflow kosong." };
    }
    const rows = [];
    for (const s of steps.slice(0, 8)) {
      const act = String(s.action ?? "").trim().toLowerCase();
      const target = String(s.target ?? "").trim();
      if (!["open_any_app", "open_url", "media_control"].includes(act) || !target) {
        continue;
      }
      if (act === "open_url" && !/^https?:\/\//i.test(target)) continue;
      rows.push({
        pc_name: pcName,
        action: act,
        payload: { target },
        status: "pending",
      });
    }
    if (rows.length === 0) {
      return { ok: false, detail: "Tidak ada langkah valid di workflow." };
    }
    const { error } = await supabase.from("pc_commands").insert(rows);
    if (error) return { ok: false, detail: error.message };
    await supabase.from("audit_logs").insert({
      action: "ai.pc.workflow",
      target: wfName,
      result: "QUEUED",
      detail: `${rows.length} langkah dikirim ke ${pcName}`,
    });
    return {
      ok: true,
      workflow_name: wfName,
      queued_steps: rows.length,
      detail: `Workflow "${wfName}" (${rows.length} aksi) sudah dikirim ke PC Agent dan langsung dijalankan.`,
    };
  }

  if (name === "control_pc_app") {
    const action = String(args.action ?? "").trim().toLowerCase();
    const target = String(args.target ?? "").trim();
    if (!online) {
      return {
        ok: false,
        online: false,
        detail: `PC ${pcName} sedang offline / PC Agent tidak aktif, jadi tidak bisa menjalankan ${action}.`,
      };
    }
    if (
      !["open_any_app", "open_app", "open_url", "media_control", "close_app"]
        .includes(action)
    ) {
      return { ok: false, detail: `Aksi '${action}' tidak diizinkan.` };
    }
    if (!target) {
      return { ok: false, detail: "Target aplikasi/URL/media wajib diisi." };
    }
    if (action === "open_url" && !/^https?:\/\//i.test(target)) {
      return { ok: false, detail: "URL harus diawali http:// atau https://." };
    }

    const requiresApproval = action === "close_app";
    const browser = String(args.browser ?? "default").trim().toLowerCase();
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action,
      payload: { target, browser },
      status: requiresApproval ? "awaiting_approval" : "pending",
      reason: requiresApproval
        ? `Permintaan DIAN AI untuk menutup aplikasi ${target} di ${pcName}`
        : "",
    });
    if (error) return { ok: false, detail: error.message };

    await supabase.from("audit_logs").insert({
      action: `ai.pc.${action}`,
      target,
      result: requiresApproval ? "AWAITING_APPROVAL" : "QUEUED",
      detail: pcName,
    });

    return requiresApproval
      ? {
          ok: false,
          needs_confirmation: true,
          detail: `Permintaan izin menutup ${target} sudah dikirim ke dialog dashboard HP.`,
        }
      : {
          ok: true,
          action,
          target,
          detail: `Perintah ${action} (${target}) sudah dikirim ke PC Agent dan akan berjalan dalam beberapa detik.`,
        };
  }

  if (name === "run_pc_command") {
    const command = String(args.command ?? "").trim();
    const reason = String(args.reason ?? "").trim();
    if (!online) {
      return {
        ok: false,
        online: false,
        detail: `PC ${pcName} sedang offline / PC Agent tidak aktif.`,
      };
    }
    const blocked = [
      "format ",
      "diskpart",
      "rm -rf",
      "del /s",
      "rd /s",
      "remove-item -recurse -force c:\\",
      "bcdedit",
      "reg delete hklm",
    ];
    if (blocked.some((b) => command.toLowerCase().includes(b))) {
      return {
        ok: false,
        detail: "Perintah destruktif sistem diblokir demi keamanan.",
      };
    }
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action: "run_pc_command",
      payload: { command },
      status: "awaiting_approval",
      reason: reason || `Jalankan perintah di PC: ${command}`,
    });
    if (error) return { ok: false, detail: error.message };
    await supabase.from("audit_logs").insert({
      action: "ai.pc.run_pc_command",
      target: command.slice(0, 120),
      result: "AWAITING_APPROVAL",
      detail: pcName,
    });
    return {
      ok: false,
      needs_confirmation: true,
      detail: `Permintaan izin untuk menjalankan "${command}" sudah dikirim ke layar dashboard HP. Tunggu pengguna menekan Izinkan atau menyetujui via suara.`,
    };
  }

  return { ok: false, detail: `Unknown tool: ${name}` };
}

const SENSITIVE_KEYWORDS = [
  "password",
  "api_key",
  "apikey",
  "secret",
  "token",
  "private_key",
];

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE, OPTIONS",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function getRoutePath(url: URL): string {
  // Normalize /functions/v1/dian-api/... or /dian-api/... -> /...
  const marker = "/dian-api";
  const idx = url.pathname.indexOf(marker);
  const sub = idx >= 0 ? url.pathname.slice(idx + marker.length) : url.pathname;
  return sub === "" ? "/" : sub;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const dianApiToken = (Deno.env.get("DIAN_API_TOKEN") ?? "").trim();
  const aiProvider = (Deno.env.get("AI_PROVIDER") ?? "gemini").toLowerCase();
  const aiApiKey = (Deno.env.get("AI_API_KEY") ?? "").trim();
  const aiModel = Deno.env.get("AI_MODEL") ?? "gemini-3.5-flash-lite";
  const aiBaseUrl = (Deno.env.get("AI_BASE_URL") ?? "").trim();

  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const url = new URL(req.url);
  const path = getRoutePath(url);

  // Public health endpoint (returns status + AI usage summary, no secrets)
  if (req.method === "GET" && (path === "/" || path === "/health")) {
    const now = Date.now();
    const oneMinAgo = new Date(now - 60_000).toISOString();
    const dayStart = new Date();
    dayStart.setUTCHours(0, 0, 0, 0);

    // Gemini Free Tier daily quota resets at 00:00 America/Los_Angeles (PT).
    const ptParts = new Intl.DateTimeFormat("en-US", {
      timeZone: "America/Los_Angeles",
      hour12: false,
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
    }).formatToParts(new Date(now));
    const ptHour = Number(ptParts.find((p) => p.type === "hour")?.value ?? 0) % 24;
    const ptMin = Number(ptParts.find((p) => p.type === "minute")?.value ?? 0);
    const ptSec = Number(ptParts.find((p) => p.type === "second")?.value ?? 0);
    const dailyResetInSeconds = Math.max(
      0,
      86_400 - (ptHour * 3600 + ptMin * 60 + ptSec),
    );

    const [
      { count: reqMin },
      { count: reqDay },
      { data: lastRow },
      { data: oldestMinRow },
    ] = await Promise.all([
      supabase
        .from("ai_usage_logs")
        .select("id", { count: "exact", head: true })
        .gte("created_at", oneMinAgo),
      supabase
        .from("ai_usage_logs")
        .select("id", { count: "exact", head: true })
        .gte("created_at", dayStart.toISOString()),
      supabase
        .from("ai_usage_logs")
        .select("status")
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle(),
      supabase
        .from("ai_usage_logs")
        .select("created_at")
        .gte("created_at", oneMinAgo)
        .order("created_at", { ascending: true })
        .limit(1)
        .maybeSingle(),
    ]);

    const minuteResetInSeconds = oldestMinRow?.created_at
      ? Math.max(
          0,
          Math.ceil(
            (new Date(oldestMinRow.created_at).getTime() + 60_000 - now) / 1000,
          ),
        )
      : 0;

    return jsonResponse({
      status: "online",
      app: "DIAN Supabase Backend",
      ai_provider: aiProvider,
      ai_model: aiModel,
      ai_configured: Boolean(aiApiKey),
      ai_usage: {
        provider: aiProvider,
        model: aiModel,
        requests_last_minute: reqMin ?? 0,
        requests_today: reqDay ?? 0,
        last_status: lastRow?.status ?? "IDLE",
        daily_reset_in_seconds: dailyResetInSeconds,
        minute_reset_in_seconds: minuteResetInSeconds,
      },
    });
  }

  // Authenticate all other endpoints with DIAN_API_TOKEN
  if (!dianApiToken) {
    return jsonResponse(
      { detail: "DIAN_API_TOKEN not configured in Supabase Secrets." },
      503,
    );
  }
  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.startsWith("Bearer ")
    ? authHeader.slice(7).trim()
    : "";
  if (!token || !constantTimeEqual(token, dianApiToken)) {
    return jsonResponse({ detail: "Invalid or missing Bearer token." }, 401);
  }

  // Chat send
  if (req.method === "POST" && path === "/chat/send") {
    const body = await req.json();
    const userText = String(body.message ?? "").trim();
    if (!userText) return jsonResponse({ detail: "Message is required." }, 400);

    let convId = body.conversation_id as string | undefined;
    if (!convId) {
      const { data: conv, error } = await supabase
        .from("conversations")
        .insert({ title: userText.slice(0, 40) })
        .select("id")
        .single();
      if (error) return jsonResponse({ detail: error.message }, 500);
      convId = conv.id;
    } else {
      await supabase
        .from("conversations")
        .upsert(
          { id: convId, title: userText.slice(0, 40) },
          { onConflict: "id", ignoreDuplicates: true },
        );
    }

    await supabase.from("messages").insert({
      conversation_id: convId,
      role: "user",
      content: userText,
    });

    const [{ data: history }, { data: memories }] = await Promise.all([
      supabase
        .from("messages")
        .select("role, content")
        .eq("conversation_id", convId)
        .order("created_at", { ascending: true })
        .limit(20),
      supabase
        .from("memories")
        .select("category, title, content")
        .order("updated_at", { ascending: false })
        .limit(12),
    ]);

    const memoryBlock =
      memories && memories.length > 0
        ? "\n\n[Memori Personal Pengguna]:\n" +
          memories
            .map((m) => `- (${m.category}) ${m.title}: ${m.content}`)
            .join("\n")
        : "";
    const systemPrompt = `${DIAN_SYSTEM_PROMPT}${memoryBlock}`;

    try {
      let reply = "";
      const clientActions: Array<Record<string, unknown>> = [];
      if (aiProvider === "gemini") {
        if (!aiApiKey) throw new Error("AI_API_KEY belum diset di Secrets.");
        const contents: Array<Record<string, unknown>> = [];
        for (const m of history ?? []) {
          const txt = String(m.content ?? "").trim();
          if (!txt) continue;
          const role = m.role === "assistant" ? "model" : "user";
          const prev = contents[contents.length - 1];
          if (prev && prev.role === role) {
            (prev.parts as Array<Record<string, unknown>>).push({ text: txt });
          } else {
            contents.push({ role, parts: [{ text: txt }] });
          }
        }
        const geminiUrl = `https://generativelanguage.googleapis.com/v1beta/models/${aiModel}:generateContent?key=${encodeURIComponent(aiApiKey)}`;

        // Up to 6 tool-calling turns so DIAN can inspect installed apps, save memory, and run workflows.
        for (let step = 0; step < 6; step++) {
          const resp = await fetch(geminiUrl, {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              system_instruction: { parts: [{ text: systemPrompt }] },
              contents,
              tools: GEMINI_DIAN_TOOLS,
            }),
          });
          if (!resp.ok) {
            const statusLabel =
              resp.status === 429 ? "RATE_LIMITED_429" : `HTTP_${resp.status}`;
            const errText = await resp.text();
            await Promise.all([
              supabase.from("ai_usage_logs").insert({
                provider: aiProvider,
                model: aiModel,
                status: statusLabel,
              }),
              supabase.from("audit_logs").insert({
                action: `ai.error.${resp.status}`,
                target: aiModel,
                result: "ERROR",
                detail: errText.slice(0, 400),
              }),
            ]);
            return jsonResponse({ detail: `AI Error: ${errText}` }, 502);
          }

          const data = await resp.json();
          const parts = (data.candidates?.[0]?.content?.parts ?? []) as Array<
            Record<string, unknown>
          >;
          const fnCallParts = parts.filter((p) => p.functionCall != null);

          if (fnCallParts.length > 0) {
            const fnResponses: Array<Record<string, unknown>> = [];
            for (const part of fnCallParts) {
              const fnCall = part.functionCall as {
                name: string;
                args?: Record<string, unknown>;
              };
              const toolResult = await executeDianTool(
                supabase,
                fnCall.name,
                fnCall.args ?? {},
                clientActions,
              );
              fnResponses.push({
                functionResponse: {
                  name: fnCall.name,
                  response: toolResult,
                },
              });
            }
            contents.push({ role: "model", parts });
            contents.push({ role: "user", parts: fnResponses });
            continue;
          }

          reply = parts
            .map((p) => String(p.text ?? ""))
            .join("")
            .trim();
          break;
        }
      } else {
        if (!aiApiKey) throw new Error("AI_API_KEY belum diset di Secrets.");
        const base = (aiBaseUrl || "https://api.openai.com/v1").replace(
          /\/+$/,
          "",
        );
        const messages = [
          { role: "system", content: systemPrompt },
          ...(history ?? []),
        ];
        const resp = await fetch(`${base}/chat/completions`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${aiApiKey}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({ model: aiModel, messages }),
        });
        if (!resp.ok) {
          const statusLabel =
            resp.status === 429 ? "RATE_LIMITED_429" : `HTTP_${resp.status}`;
          await supabase.from("ai_usage_logs").insert({
            provider: aiProvider,
            model: aiModel,
            status: statusLabel,
          });
          const errText = await resp.text();
          return jsonResponse({ detail: `AI Error: ${errText}` }, 502);
        }
        const data = await resp.json();
        reply = (data.choices?.[0]?.message?.content ?? "").trim();
      }

      await supabase.from("ai_usage_logs").insert({
        provider: aiProvider,
        model: aiModel,
        status: "OK",
      });

      const { data: assistantMsg } = await supabase
        .from("messages")
        .insert({
          conversation_id: convId,
          role: "assistant",
          content: reply || "Maaf, gw belum dapat respons dari model AI.",
        })
        .select("*")
        .single();

      await supabase
        .from("conversations")
        .update({ updated_at: new Date().toISOString() })
        .eq("id", convId);

      return jsonResponse({
        conversation_id: convId,
        message: assistantMsg,
        provider: aiProvider,
        model: aiModel,
        client_actions: clientActions,
      });
    } catch (err) {
      return jsonResponse({ detail: String(err) }, 502);
    }
  }

  // Conversations CRUD
  if (req.method === "GET" && path === "/chat/conversations") {
    const q = (url.searchParams.get("q") ?? "").trim();
    let query = supabase
      .from("conversations")
      .select("*")
      .order("updated_at", { ascending: false });
    if (q) query = query.ilike("title", `%${q}%`);
    const { data, error } = await query;
    if (error) return jsonResponse({ detail: error.message }, 500);
    return jsonResponse(data ?? []);
  }

  // Memories CRUD
  if (req.method === "GET" && path === "/memories") {
    const cat = (url.searchParams.get("category") ?? "").trim();
    const q = (url.searchParams.get("q") ?? "").trim();
    let query = supabase
      .from("memories")
      .select("*")
      .order("updated_at", { ascending: false });
    if (cat) query = query.eq("category", cat);
    if (q) query = query.or(`title.ilike.%${q}%,content.ilike.%${q}%`);
    const { data, error } = await query;
    if (error) return jsonResponse({ detail: error.message }, 500);
    return jsonResponse(data ?? []);
  }

  if (req.method === "POST" && path === "/memories") {
    const body = await req.json();
    const title = String(body.title ?? "").trim();
    const content = String(body.content ?? "").trim();
    const lowered = `${title} ${content}`.toLowerCase();
    if (SENSITIVE_KEYWORDS.some((k) => lowered.includes(k))) {
      return jsonResponse(
        {
          detail:
            "Jangan menyimpan password, API key, atau token autentikasi sebagai memori biasa.",
        },
        400,
      );
    }
    const { data, error } = await supabase
      .from("memories")
      .insert({
        category: String(body.category ?? "Notes"),
        title,
        content,
        tags: String(body.tags ?? ""),
      })
      .select("*")
      .single();
    if (error) return jsonResponse({ detail: error.message }, 500);
    return jsonResponse(data);
  }

  // PC Relay: Heartbeat from Windows PC Agent
  if (req.method === "POST" && path === "/pc/heartbeat") {
    const body = await req.json();
    const pcName = String(body.pc_name ?? "Dell OptiPlex 3080").trim();
    const metrics = body.metrics ?? {};
    const notifications = body.notifications ?? [];
    const installedApps = Array.isArray(body.installed_apps)
      ? body.installed_apps
      : undefined;
    const runningApps = Array.isArray(body.running_apps)
      ? body.running_apps
      : undefined;
    const screenBase64 = typeof body.screen_base64 === "string" &&
        body.screen_base64.length > 0
      ? body.screen_base64
      : undefined;

    const upsertData: Record<string, unknown> = {
      pc_name: pcName,
      metrics,
      notifications,
      updated_at: new Date().toISOString(),
    };
    if (installedApps !== undefined) {
      upsertData.installed_apps = installedApps;
    }
    if (runningApps !== undefined) {
      upsertData.running_apps = runningApps;
    }
    if (screenBase64 !== undefined) {
      upsertData.screen_base64 = screenBase64;
    }

    const { error: hbErr } = await supabase
      .from("pc_heartbeats")
      .upsert(upsertData);
    if (hbErr) return jsonResponse({ detail: hbErr.message }, 500);

    const [{ data: pending }, { data: watchRow }, { data: customRow }] =
      await Promise.all([
        supabase
          .from("pc_commands")
          .select("id, action, payload")
          .eq("pc_name", pcName)
          .eq("status", "pending")
          .order("created_at", { ascending: true })
          .limit(10),
        supabase
          .from("pc_heartbeats")
          .select("screen_watch_until")
          .eq("pc_name", pcName)
          .maybeSingle(),
        supabase
          .from("dian_config")
          .select("value")
          .eq("key", "custom_apps")
          .maybeSingle(),
      ]);

    const commands = pending ?? [];
    if (commands.length > 0) {
      await supabase
        .from("pc_commands")
        .update({ status: "dispatched" })
        .in(
          "id",
          commands.map((c) => c.id),
        );
    }
    const watchScreen = Boolean(
      watchRow?.screen_watch_until &&
        new Date(watchRow.screen_watch_until).getTime() > Date.now(),
    );
    return jsonResponse({
      status: "ok",
      commands,
      watch_screen: watchScreen,
      custom_apps: customRow?.value ?? {},
    });
  }

  // PC Relay: Request/read latest PC screen frame (activates 30s watch window)
  if (req.method === "GET" && path === "/pc/screen") {
    const pcName = (url.searchParams.get("pc_name") ?? "Dell OptiPlex 3080").trim();
    const watchUntil = new Date(Date.now() + 30_000).toISOString();
    await supabase
      .from("pc_heartbeats")
      .update({ screen_watch_until: watchUntil })
      .eq("pc_name", pcName);

    const { data: hb } = await supabase
      .from("pc_heartbeats")
      .select("screen_base64, updated_at")
      .eq("pc_name", pcName)
      .maybeSingle();

    const online = Boolean(
      hb && Date.now() - new Date(hb.updated_at).getTime() <= 30_000,
    );
    return jsonResponse({
      online,
      screen_base64: online ? (hb?.screen_base64 ?? "") : "",
      updated_at: hb?.updated_at ?? null,
    });
  }

  // PC Relay: Read latest PC status from Supabase
  if (req.method === "GET" && path === "/pc/status") {
    const pcName = (url.searchParams.get("pc_name") ?? "Dell OptiPlex 3080").trim();
    const [{ data: hb }, { data: widgetsRow }] = await Promise.all([
      supabase
        .from("pc_heartbeats")
        .select("*")
        .eq("pc_name", pcName)
        .maybeSingle(),
      supabase
        .from("dian_config")
        .select("value")
        .eq("key", "dashboard_widgets")
        .maybeSingle(),
    ]);

    const dashboardWidgets = (widgetsRow?.value as string[] | undefined) ?? [];

    if (!hb) {
      return jsonResponse({
        pc_name: pcName,
        online: false,
        configured: true,
        running_apps: [],
        dashboard_widgets: dashboardWidgets,
        detail: "Menunggu heartbeat pertama dari PC Agent.",
      });
    }

    const ageMs = Date.now() - new Date(hb.updated_at).getTime();
    const online = ageMs <= 45_000;
    const m = (hb.metrics ?? {}) as Record<string, unknown>;
    return jsonResponse({
      ...m,
      pc_name: pcName,
      online,
      configured: true,
      running_apps: online ? (hb.running_apps ?? []) : [],
      dashboard_widgets: dashboardWidgets,
      detail: online
        ? "Connected via Supabase Relay"
        : "PC Offline (last seen > 45s ago)",
    });
  }

  // PC Relay: Read latest PC notifications
  if (req.method === "GET" && path === "/pc/notifications") {
    const pcName = (url.searchParams.get("pc_name") ?? "Dell OptiPlex 3080").trim();
    const { data: hb } = await supabase
      .from("pc_heartbeats")
      .select("notifications, updated_at")
      .eq("pc_name", pcName)
      .maybeSingle();

    if (!hb || Date.now() - new Date(hb.updated_at).getTime() > 45_000) {
      return jsonResponse([
        {
          id: "pc-offline",
          level: "warning",
          title: `${pcName} Offline`,
          message: "PC Agent tidak aktif atau PC sedang mati.",
        },
      ]);
    }
    return jsonResponse(hb.notifications ?? []);
  }

  // PC Relay: List commands awaiting user approval (for centered dashboard dialog)
  if (req.method === "GET" && path === "/pc/permissions") {
    const pcName = (url.searchParams.get("pc_name") ?? "Dell OptiPlex 3080").trim();
    const { data, error } = await supabase
      .from("pc_commands")
      .select("id, pc_name, action, reason, created_at")
      .eq("pc_name", pcName)
      .eq("status", "awaiting_approval")
      .order("created_at", { ascending: false })
      .limit(5);
    if (error) return jsonResponse({ detail: error.message }, 500);
    return jsonResponse(data ?? []);
  }

  // PC Relay: Approve or reject a pending permission request
  if (req.method === "POST" && path === "/pc/permissions/respond") {
    const body = await req.json();
    const id = String(body.id ?? "").trim();
    const approved = Boolean(body.approved);
    if (!id) return jsonResponse({ detail: "Permission id required." }, 400);
    const nextStatus = approved ? "pending" : "rejected";
    const { error } = await supabase
      .from("pc_commands")
      .update({ status: nextStatus })
      .eq("id", id);
    if (error) return jsonResponse({ detail: error.message }, 500);
    return jsonResponse({ status: nextStatus, id });
  }

  // PC Relay: Queue mirroring mouse/keyboard input for PC Agent
  if (req.method === "POST" && path === "/pc/input") {
    const body = await req.json();
    const action = String(body.action ?? "").trim().toLowerCase();
    const pcName = String(body.pc_name ?? "Dell OptiPlex 3080").trim();
    const allowed = [
      "click",
      "right_click",
      "double_click",
      "move",
      "scroll",
      "drag",
      "type_text",
      "key_enter",
      "key_backspace",
      "key_escape",
      "key_tab",
      "key_space",
      "key_up",
      "key_down",
      "key_left",
      "key_right",
      "key_win",
      "key_alt_tab",
      "key_combo",
      "key_hold",
      "key_press",
      "mouse_move_rel",
      "mouse_hold",
    ];
    if (!allowed.includes(action)) {
      return jsonResponse({ detail: "Input action not allowed." }, 400);
    }
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action,
      payload: body.payload ?? {},
      status: "pending",
    });
    if (error) return jsonResponse({ detail: error.message }, 500);
    return jsonResponse({ status: "queued", action });
  }

  // PC Vision Automation: Plan next UI actions from a PC screenshot using Gemini Vision
  if (req.method === "POST" && path === "/pc/vision-plan") {
    if (!aiApiKey) {
      return jsonResponse({ detail: "AI_API_KEY not configured", done: true, actions: [] }, 500);
    }
    const body = await req.json();
    const goal = String(body.goal ?? "").trim();
    const screenB64 = String(body.screen_base64 ?? "").trim();
    const step = Number(body.step ?? 1);
    const history = Array.isArray(body.history) ? body.history : [];
    if (!goal || !screenB64) {
      return jsonResponse({ done: true, actions: [] }, 400);
    }

    const visionPrompt = `You are a Windows desktop GUI automation agent.
Goal: ${goal}
Current step: ${step}
Previous actions: ${JSON.stringify(history)}

Analyze the attached screenshot of the user's PC screen and decide the exact next action(s) to accomplish the goal.
All coordinates x and y MUST be normalized floats between 0.0 and 1.0 (where 0.0,0.0 is top-left and 1.0,1.0 is bottom-right).
Available actions:
- {"action": "click", "x": 0.5, "y": 0.5}
- {"action": "double_click", "x": 0.5, "y": 0.5}
- {"action": "right_click", "x": 0.5, "y": 0.5}
- {"action": "type_text", "text": "...", "scancode": true, "delay_ms": 22}
- {"action": "key_enter"}
- {"action": "key_escape"}
- {"action": "key_tab"}
- {"action": "key_combo", "keys": ["ctrl", "k"]}
- {"action": "key_press", "key": "w"}
- {"action": "key_hold", "key": "w", "duration_ms": 800}
- {"action": "mouse_move_rel", "dx": 120, "dy": 0}
- {"action": "mouse_hold", "button": "left", "duration_ms": 500}
- {"action": "scroll", "x": 0.5, "y": 0.5, "delta": -3}
- {"action": "wait", "seconds": 1.0}

Reply ONLY with valid JSON matching:
{"done": false, "reason": "short reason", "actions": [{"action": "click", "x": 0.42, "y": 0.31}]}
Set "done": true if the goal is already achieved or after this batch of actions completes it.`;

    const visionModel = aiModel.includes("gemini") ? aiModel : "gemini-2.5-flash";
    const geminiUrl = `https://generativelanguage.googleapis.com/v1beta/models/${visionModel}:generateContent?key=${encodeURIComponent(aiApiKey)}`;
    const gResp = await fetch(geminiUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        contents: [
          {
            role: "user",
            parts: [
              { text: visionPrompt },
              {
                inline_data: {
                  mime_type: "image/jpeg",
                  data: screenB64,
                },
              },
            ],
          },
        ],
        generationConfig: {
          temperature: 0.1,
          responseMimeType: "application/json",
        },
      }),
    });
    if (!gResp.ok) {
      const errText = await gResp.text();
      return jsonResponse({ done: true, actions: [], detail: errText }, 502);
    }
    const gData = await gResp.json();
    const rawText = gData?.candidates?.[0]?.content?.parts?.[0]?.text ?? "{}";
    try {
      const parsed = JSON.parse(rawText);
      return jsonResponse({
        done: Boolean(parsed.done),
        reason: String(parsed.reason ?? ""),
        actions: Array.isArray(parsed.actions) ? parsed.actions : [],
      });
    } catch {
      return jsonResponse({ done: true, actions: [], raw: rawText });
    }
  }

  // PC Relay: Queue confirmed power action for PC Agent
  if (req.method === "POST" && path === "/pc/power") {
    const body = await req.json();
    const action = String(body.action ?? "").trim().toLowerCase();
    const confirmed = Boolean(body.confirmed);
    const pcName = String(body.pc_name ?? "Dell OptiPlex 3080").trim();
    if (!confirmed) {
      return jsonResponse({ detail: "Explicit confirmation required." }, 400);
    }
    if (!["shutdown", "restart", "sleep"].includes(action)) {
      return jsonResponse({ detail: "Action not allowed." }, 400);
    }
    const { error } = await supabase.from("pc_commands").insert({
      pc_name: pcName,
      action,
      status: "pending",
    });
    if (error) return jsonResponse({ detail: error.message }, 500);
    return jsonResponse({ status: "queued", action });
  }

  return jsonResponse({ detail: "Not found" }, 404);
});
