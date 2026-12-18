# PROJECT: SCORCHED

Game retro FPS / *boomer shooter* bertempo cepat yang terinspirasi dari **ULTRAKILL** dan **DOOM**. Dibangun dengan **Godot Engine 4** menggunakan gaya visual 2.5D *pixel-art billboard sprites* di arena 3D *low-poly* bertema *Ember Forest* / *Scorched Inferno*.

> *"You are the last firewatcher of the Ember Forest. The Inferno Warden burned it to the roots. Carve through its spawn. Drink their fire. End it."*

Mendukung mode **Solo** (Desktop & Web export) serta **Co-op LAN 2–4 pemain** (versi Desktop).

---

## Fitur Utama

- **4 Role / Class dengan Ultimate Unik**: Pilih antara *Berserker*, *Marksman*, *Tank*, atau *Mage* sebelum bertarung, masing-masing dengan stat, pasif, dan skill Ultimate (`Q`) tersendiri.
- **Kombat Cepat ala ULTRAKILL**: 3 senjata dengan *viewmodel* 3D & tracer (*Shotgun*, *Revolver*, *Cryo-Rifle*), *Blood Absorption* via pisau, *Dash* dengan *i-frame*, serta *Parry* proyektil maupun serangan melee.
- **Style Meter Berpengaruh ke Damage**: Naikkan rank dari `DESTRUCTIVE` hingga `ULTRAKILL` untuk bonus damage sampai **×1.5**.
- **3 Wave + Elite + Boss Fight**: Bertahan dari 10 tipe monster api dengan animasi penuh dan serangan khas, hadapi varian **Elite** emas, lalu kalahkan **INFERNO WARDEN** (boss 3 fase).
- **Co-op LAN 2–4 Pemain**: Bermain bersama teman di jaringan WiFi/hotspot yang sama dengan pencarian ruangan otomatis, sistem lobby & *ready*, serta sinkronisasi visual ultimate dan musuh.
- **Combat Feel & UI Lengkap**: *Hitstop*, *screen shake*, *view punch*, *hitmarker*, indikator arah serangan, *minimap* rotasi real-time, *skill bar* ultimate animasi pixel-art, *pause menu*, pathfinding musuh berbasis **A\***, dan efek suara prosedural sintetis.

---

## Cara Menjalankan

### 1. Godot Engine 4 (Versi Utama)
Pastikan menggunakan **Godot Engine 4** (lihat versi pada `project.godot`). Jalankan dari root proyek:

```bash
godot
```

Atau buka di Godot Editor:

```bash
godot -e
```

### 2. Export Desktop Windows (`.exe`) & Co-op LAN
Preset export **Windows Desktop** sudah tersedia di `export_presets.cfg` (output ke `build/windows/SCORCHED.exe` dengan PCK tertanam). Panduan lengkap export, firewall, dan cara bermain bareng LAN tersedia di [`Docs/CARA_MAIN_LAN.md`](Docs/CARA_MAIN_LAN.md).

### 3. Export Web (HTML5 / Vercel)
Preset export **Web** tersedia di `export_presets.cfg` (output ke `build/web/index.html`). Panduan deploy ke Vercel tersedia di [`Docs/CARA_EXPORT_WEB.md`](Docs/CARA_EXPORT_WEB.md).

> **Catatan:** Mode Co-op LAN hanya tersedia di versi desktop (`.exe`/editor) karena browser tidak mendukung ENet/UDP.

### 4. Prototipe Web Legacy (HTML5 / Three.js)
Versi prototipe web lama masih tersimpan sebagai arsip di `legacy_web/` (dan `index.html` di root). Jika ingin menjalankannya:

```bash
python3 -m http.server 8080
```

Lalu buka `http://localhost:8080` di browser.

---

## Kontrol

| Input | Aksi |
|---|---|
| **WASD** | Bergerak |
| **Mouse** | Arah bidik (klik layar untuk mengunci kursor) |
| **Space** | Lompat (juga untuk melompati gelombang shockwave Golem & Boss) |
| **Shift** | Dash (pakai 1 bar stamina, memiliki **i-frame** / kebal sesaat) |
| **Klik Kiri** | Tembak / konfirmasi titik jatuh *Apocalypse* |
| **Klik Kanan / F** | Pisau melee (*Blood Absorption*: serap HP & stamina) / batalkan target *Apocalypse* |
| **E / Klik Tengah** | Push & Parry (tepis bola api atau tangkis serangan melee/terkaman musuh) |
| **1 / 2 / 3** | Ganti senjata (`1`: Shotgun, `2`: Revolver, `3`: Cryo-Rifle) |
| **Q** | Aktifkan **Ultimate** role saat energi mencapai 100% |
| **Esc / P** | Pause / Resume |
| **R** | Restart cepat saat Pause atau layar akhir (mode Solo) |
| **F9** | *(Debug build editor / Host)* Pintas langsung menuju Boss |

**Di Menu Pemilihan Role:** Klik kartu atau tekan `1–4` / Panah Kiri-Kanan / `A–D` untuk memilih, `Enter` untuk konfirmasi, `Esc` untuk kembali.

---

## Role & Ultimate (`Q`)

Energi Ultimate (0–100%) terisi secara pasif (`+0.6/dtk`) dan lewat aksi kombat: damage peluru (`2%`), tebasan pisau (`+3`/musuh), parry berhasil (`+10`), kill (`+5`), dan kill elite (`+12`). Setelah digunakan, masuk fase *overheat* 2.5 detik sebelum dapat terisi kembali.

| Role | Gaya Main | HP | Senjata | Pisau | Def (Dmg Masuk) | Speed | Pasif | Ultimate (`Q`) |
|---|---|---|---|---|---|---|---|---|
| **BERSERKER** | Close Combat / Sustain | 115 | ×1.0 | **×1.5** | ×0.9 | ×1.05 | Pisau +50% damage, +50% heal, jangkauan 5 m | **Blood Reaper**: Aura darah radius 9 m selama 4 dtk (14 dmg / 0.25 dtk), *lifesteal* 40% (maks 70 HP) hingga *overheal* 130% HP (bar emas), bebas menyerang saat aktif, diakhiri gelombang kejut. |
| **MARKSMAN** | Ranged / Burst | 100 | **×1.3** | ×1.0 | ×1.15 | ×1.05 | Senjata api +30% damage | **Hyper Beam**: *Charging* 1 dtk lalu laser energi raksasa 3 dtk (22 dmg × style / 0.1 dtk) yang menembus semua musuh & menghancurkan bola api, berhenti di pilar/lantai. |
| **TANK** | Defense / Counter | **180** | ×0.85 | ×1.0 | **×0.7** | ×0.88 | Jendela parry 0.32 dtk, dorongan push +60% | **Aegis Reflection**: Perisai 4.5 dtk — kebal total sambil tetap bisa menembak, memantulkan bola api ke penembaknya (+10% dmg/pantulan, maks +100%), counter melee (35 dmg), lalu meledak di akhir (radius 7 m, 60–240 dmg). |
| **MAGE** | AoE / Crowd Control | 80 | ×1.05 | ×1.0 | ×1.15 | ×1.0 | Peluru Cryo memperlambat musuh 45% selama 1.5 dtk | **Apocalypse**: Bidik area lantai radius 10 m (klik kanan batal + refund energi 100%). Setelah peringatan 2.4 dtk, nuklir jatuh (150–500 dmg *falloff*) + zona terbakar selama 4 dtk. |

---

## Arsenal & Mekanik Kombat

### Senjata
Semua peluru menggunakan **swept raycast** (anti-*tunneling*) dan dilengkapi animasi *viewmodel* 3D (recoil pegas, *sway*, *bobbing*, pompa shotgun, silinder revolver berputar, coil cryo menyala, dan *muzzle flash*).

- **`[1]` Shotgun**: 7 pellet menyebar (24 damage/pellet, cooldown 0.45 dtk).
- **`[2]` Revolver**: Tembakan presisi berkecepatan tinggi 150 unit/dtk (90 damage, cooldown 0.4 dtk).
- **`[3]` Cryo-Rifle**: Tembakan cepat elemen es (25 damage, cooldown 0.18 dtk; memberi efek *slow* 45% saat memakai role *Mage*).

### Mekanik Inti
- **Blood Absorption (Pisau)**: HP tidak beregenerasi otomatis. Tebas musuh dari jarak dekat (kerucut ±70° di depan dengan garis pandang bersih) untuk menyerap darah (**+20 HP** dasar, ×1.5 untuk *Berserker*), **+1 stamina**, dan **+3 energi ultimate**.
- **Parry & Push (`E`)**: Membuka jendela parry 0.2 detik (0.32 detik untuk *Tank*) sekaligus mendorong mundur musuh sekitar (radius 6.5 unit):
  - **Parry Proyektil**: Memantulkan bola api musuh di depan (radius 5.5) menjadi bola energi cyan ke arah crosshair dengan kecepatan 50 unit/dtk dan damage **100** (**300 / ×3 ke Boss**).
  - **Counter Parry Melee**: Menangkis serangan jarak dekat dan terkaman *Hound*, mendorong musuh dengan **60 damage**.
  - **Hadiah Parry**: +10 HP, stamina dikembalikan (+1), +10 energi ultimate, +45/+50 style, dan *hitstop*.
- **Dash & Stamina**: 3 bar stamina pecahan yang terisi halus (jeda 0.4 dtk, lalu 1 bar per 0.65 dtk). Dash memberikan **i-frame** untuk menembus serangan musuh.
- **Style Meter**: Ranking `DESTRUCTIVE` → `ANARCHY` → `BRUTAL` → `CHAOS` (**×1.15 dmg**) → `SSSLAYER` (**×1.3 dmg**) → `ULTRAKILL` (**×1.5 dmg**). Poin bertambah dari kill, kill elite, ganti senjata, dash, pisau, dan parry.
- **AI & Pathfinding A\***: Musuh menggunakan *Finite State Machine* (`SPAWN`, `CHASE`, `ATTACK`, `STAGGER`, `LUNGE`, `FUSE`, `DEAD`) dan navigasi grid **A\*** 160×160 untuk mengitari 25 pilar arena secara dinamis.

---

## Progresi Wave, Roster Musuh & Boss

### Alur Wave
**Wave 1** (6 musuh) → jeda 3 dtk → **Wave 2** (12 musuh, 2 Elite) → jeda 3 dtk → **Wave 3** (18 musuh, 4 Elite) → jeda 3 dtk → **Boss: INFERNO WARDEN** → **Mission Complete**.

### 10 Tipe Monster Api
Seluruh monster memiliki animasi sprite penuh (`spawn`, `default`, `attack`, `special`, `death`) dan *telegraph* berkedip sebelum menyerang:

- **Ranged**:
  - **Devil**, **Flower**, **Ghost**: Penembak bola api dengan variasi kecepatan dan ketahanan.
  - **Dragon**: Menembakkan 3 bola api menyebar sekaligus.
  - **Elemental**: Bola api kecil berkecepatan sangat tinggi.
  - **Magma**: Bola api besar dan lambat dengan damage berat (32).
- **Melee**:
  - **Hound**: Berhenti sesaat lalu menerkam cepat ke arah pemain (bisa di-parry).
  - **Golem**: Hantaman tanah yang memicu cincin *shockwave* (bisa dilompati).
  - **Lantern**: Kamikaze — mendekat, berkedip, lalu meledak (radius 4.5).
  - **Crab**: Tank lapis baja (damage masuk -20%, dorongan -65%).
- **Varian Elite (Emas)**: Muncul di Wave 2 & 3. Ukuran 1.3×, HP ×2.2, lebih cepat, dan penembak meluncurkan 3 bola api. Membunuh Elite memberi +60 style, +12 energi ultimate, dan **stamina penuh**.

### Boss: INFERNO WARDEN
Boss akhir dengan **3.200 HP**, *Boss HP Bar* di atas layar, dan **3 Fase** (`Phase I` > 66% HP, `Phase II` > 33% HP, `Phase III` Enrage):

| Serangan | Fase | Pola & Cara Menghindar |
|---|---|---|
| **Fan** | I–III | 5 / 7 / 9 bola api menyebar — *strafe* ke samping atau parry |
| **Volley** | I–III | 4–6 tembakan beruntun cepat — *dash* atau parry |
| **Slam** | II–III | Cincin *shockwave* meluas di lantai (ganda di Fase III) — **lompat** saat cincin melintas |
| **Summon** | II | Memanggil minion (*Hound*, *Elemental*, *Lantern*, *Ghost*, *Crab*) — tebas pakai pisau untuk isi HP |
| **Ring** | III | 16 bola api melingkar (ganda) — lompat, dash, atau cari celah |

> **Tip:** Mem-parry bola api Boss memberikan **damage ×3 (300)**!

---

## Mode Co-op LAN (2–4 Pemain)

Tersedia di versi **Desktop** tanpa memerlukan internet atau server terpisah (cukup satu WiFi atau hotspot HP yang sama):

- **Jaringan**: ENet (UDP port `7777`) + pencarian ruangan otomatis lewat UDP broadcast (port `7778`), atau gabung manual via IP host.
- **Lobby**: Pemain bisa melihat daftar teman, mengganti role bebas (boleh kembar atau berbeda), dan menekan *Ready* sebelum Host memulai misi.
- **Aturan Co-op**:
  - Tidak ada *friendly fire* antar pemain.
  - Pemain yang tumbang masuk mode menonton dan otomatis **bangkit di awal wave berikutnya** dengan HP penuh (style & energi ultimate tetap tersimpan).
  - *Game Over* hanya terjadi jika seluruh pemain tumbang bersamaan.
  - Tag nama, HP teman (tembus dinding), tracer tembakan, dan efek visual ultimate teman tersinkronisasi secara real-time.

Lihat panduan lengkap setup & troubleshooting di [`Docs/CARA_MAIN_LAN.md`](Docs/CARA_MAIN_LAN.md).

---

## Codename & Online Scoreboard

- **Codename & Role Persisten**: Nama dan role terakhir tersimpan otomatis di `user://player_data.cfg` sehingga tidak perlu diatur ulang tiap sesi.
- **Online Scoreboard (Solo Desktop)**: Skor akhir (`player`, `style`, `wave`) dikirim otomatis via HTTP POST ke server scoreboard (`/api/scores`) saat *Game Over* atau *Victory*. Pengiriman dilewati pada mode Co-op dan build Web HTTPS.

---

## Struktur Direktori

```text
.
├── scenes/                     # Scene Godot 4 (main, player, enemy, boss, bullet, fireball)
├── scripts/
│   ├── main.gd                 # FSM game, wave manager, A* nav grid, boss bar, scoreboard
│   ├── player.gd               # FPS controller, senjata, pisau, parry, dash, style, HUD
│   ├── enemy.gd / boss.gd      # FSM musuh, 10 archetype, Elite & Boss 3 fase
│   ├── bullet.gd / fireball.gd # Proyektil swept raycast & bola api parryable
│   ├── viewmodel.gd            # Viewmodel 3D senjata, recoil pegas, animasi aksi
│   ├── combat_hud.gd           # Hitmarker, vignette, indikator arah damage, flash parry
│   ├── minimap.gd              # Minimap rotasi real-time di pojok kiri atas
│   ├── skill_bar.gd            # Bar energi ultimate & status di tengah bawah
│   ├── fx.gd / shockwave.gd    # Partikel, cahaya sesaat, dan cincin shockwave
│   ├── synth_audio.gd          # Synthesizer SFX prosedural (8-bit signed, cached)
│   ├── roles/                  # RoleDB (statistik & konfigurasi 4 role)
│   ├── ults/                   # UltimateBase + 4 script ultimate modular
│   ├── net/                    # Autoload Net (ENet/UDP), NetGame sync, RemotePlayer
│   └── ui/                     # RoleSelect, RoleIcon, Lobby, LanBrowser, MPPanels
├── assets/
│   ├── frames/                 # Resource SpriteFrames (.tres) 10 monster
│   ├── monsters/anim/          # Spritesheet animasi penuh (spawn/idle/attack/special/death)
│   ├── fx/                     # Sprite muzzle flash
│   └── fire_monsters/          # Arsip asset mentah pack monster itch.io
├── tools/
│   └── build_monster_sheets.py # Generator spritesheet animasi & .tres (butuh Pillow)
├── Docs/
│   ├── DOKUMENTASI.txt         # Dokumentasi teknis awal & arsitektur dasar
│   ├── CARA_MAIN_LAN.md        # Panduan export .exe & main bareng Co-op LAN
│   ├── CARA_EXPORT_WEB.md      # Panduan export HTML5 & deploy ke Vercel
│   └── CHANGELOG_TAHAP*.md     # Catatan perkembangan lengkap Tahap 1 hingga Tahap 4
├── legacy_web/                 # Arsip prototipe web lama (HTML5 / Three.js)
├── project.godot               # Konfigurasi proyek Godot 4, Autoload Net & Input Map
└── export_presets.cfg          # Preset export Web & Windows Desktop
```

---

## Kredit Asset & Referensi

- **Monster Sprites & Muzzle Flash**: [16 Fire Monsters Animated Pixel Art Creature Pack](https://sassion.itch.io/16-fire-monsters-animated-pixel-art-creature-pack) oleh sassion (itch.io).
- **Game Engine**: [Godot Engine 4](https://godotengine.org/).
- **Prototipe Web Legacy**: Three.js r128 via CDN.
