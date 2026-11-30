# Tahap 1: Fondasi (Bug, FSM, A*, Pause)

## Perbaikan bug
| Bug | File | Penyebab | Perbaikan |
|---|---|---|---|
| Pemain "mati berkali-kali", skor terkirim berulang | player.gd, main.gd, enemy.gd | Musuh tetap menyerang setelah pemain mati, jadi `player_died()` terpanggil terus | Flag `is_dead`, guard state di `player_died()`, dan musuh diam saat game tidak aktif |
| Error saat menembak sambil menunduk | bullet.gd, player.gd | Peluru muncul di dalam kapsul pemain. `take_damage()` pemain hanya menerima 1 argumen | Peluru mengabaikan group "player", dan signature `take_damage()` disamakan dengan Enemy |
| Stamina pertama terisi instan | player.gd | Timer regen terus menumpuk saat stamina penuh | Timer hanya berjalan saat stamina belum penuh |
| Push hampir tidak mendorong musuh | enemy.gd | Logika kejar menimpa velocity dorongan di frame berikutnya | State `STAGGER` 0,35 detik |

## Finite State Machine
- **Game (main.gd):** `enum GameState { MENU, PLAY, PAUSE, END }`, semua transisi lewat `change_state()`.
- **Musuh (enemy.gd):** `enum State { CHASE, ATTACK, STAGGER, DEAD }` dengan `_on_enter_state()` / `_on_exit_state()`.
- **Hysteresis:** masuk ATTACK di jarak 22 (ranged) / 2,6 (melee), keluar di 26 / 3,4.

## Pathfinding A*
- `AStarGrid2D` 160 x 160 sel (1 sel = 1 unit), dibangun otomatis dari posisi dan radius 25 pilar.
- Gerak 8 arah tanpa memotong sudut pilar (`DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES`), heuristik Octile.
- Raycast line-of-sight dulu: kalau jalan lurus tidak terhalang, A* tidak dihitung.
- Jalur dihitung ulang tiap 0,35 detik (bukan tiap frame), dengan offset acak per musuh.
- Waypoint dihapus saat jarak < 0,6. Langkah dibatasi `min(speed, jarak/dt)` supaya tidak overshoot.

## Pause & Restart
- Esc / P = pause dan resume. R = restart (dari pause atau layar akhir).
- Panel PAUSED: Resume, Restart, Quit to Menu.
- Versi web: kalau kursor lepas saat bermain (Esc di browser), game otomatis pause.
- `process_mode`: Main = ALWAYS, entitas gameplay = PAUSABLE.

## Lain-lain
- Spawn musuh tidak pernah jatuh di dalam pilar.
- `submit_score()` sekarang menangani kegagalan request.
- `reset_player()` mereset posisi, rotasi kamera, stamina, dan flash damage.
- Musuh mengincar pemain terdekat (persiapan co-op).

## Cara uji cepat di editor
1. Buka project, jalankan, lalu cek Output: harus muncul `[A*] Grid 160x160 siap, 235 sel ditandai sebagai rintangan.`
2. Bersembunyi di balik pilar. Musuh harus memutari pilar, bukan menabraknya.
3. Tekan Esc saat bermain, lalu cek Resume, Restart, dan Quit.
4. Biarkan diri mati. Panel YOU DIED muncul sekali dan musuh berhenti menyerang.
5. Tunduk penuh lalu tembak. Seharusnya tidak ada error di Debugger.
6. Tekan E di dekat musuh. Musuh terpental dan sejenak berwarna kebiruan.

---

# Tahap 1B: Konten (Boss, Musuh Khas, Elite, Game Feel)

## Struktur permainan baru
WAVE 1 (6 musuh) -> jeda 3 detik -> WAVE 2 (12, 2 elite) -> jeda -> WAVE 3 (18, 4 elite) -> jeda -> **BOSS: INFERNO WARDEN** -> MISSION COMPLETE.
Setiap wave dibuka banner cerita. Premis cerita tampil di menu awal.

## Boss: INFERNO WARDEN (scripts/boss.gd, scenes/boss.tscn)
- `class Boss extends Enemy` (inheritance). HP 3200, sprite dragon 7,5x, cahaya api.
- **FSM fase:** I (HP > 66%), II (> 33%), III (enrage). Ganti fase = mengaum 1,8 detik (kebal), memanggil minion, dan banner peringatan.
- **FSM serangan:** INTRO -> IDLE -> WINDUP (berkedip dan membesar = telegraph) -> RECOVER -> IDLE.

| Serangan | Fase | Cara menghindar |
|---|---|---|
| Fan: 5 / 7 / 9 bola api menyebar | I-III | Strafe ke samping |
| Volley: 4-6 tembakan cepat beruntun | I-III | Dash |
| Slam: cincin shockwave di lantai | II-III (ganda di III) | **Lompat** saat cincin lewat |
| Summon: minion (hound/elemental/lantern/ghost/crab) | II | Bunuh pakai pisau untuk heal |
| Ring: 16 bola api melingkar setinggi pinggang | III (ganda) | Lompat atau cari celah |

- **Parry ke boss = damage x3 (300).** Ini hadiah untuk pemain yang berani mengambil risiko.
- HP bar boss di atas layar diperbarui lewat **signal** `hp_changed` / `phase_changed` (Observer pattern, materi UI/UX).

## Musuh punya serangan khas
| Musuh | Khas |
|---|---|
| Hound | Menerkam (diam merah 0,35 detik lalu menerjang) |
| Golem | Hantaman tanah + shockwave kecil yang bisa dilompati (latihan sebelum boss) |
| Lantern | Kamikaze: mendekat, berkedip, lalu meledak radius 4,5 |
| Dragon | 3 bola api menyebar |
| Elemental | Bola api kecil super cepat |
| Magma | Bola api besar dan lambat, damage 32 |
| Crab | Tank: damage -20%, dorongan -65% |
| Devil / Flower / Ghost | Penembak standar |

Semua serangan didahului **telegraph** (sprite berkedip terang) supaya pemain bisa membaca dan bereaksi.

## Elite
Musuh emas, 1,3x lebih besar, HP x2,2, lebih cepat. Penembak elite menembak 3 sekaligus. Membunuh elite = +60 style dan **stamina penuh**.

## Style Meter sekarang berpengaruh
- CHAOS = damage x1,15. SSSLAYER = x1,3. ULTRAKILL = x1,5 (tampil di HUD senjata).
- Popup aksi muncul di atas style rank (contoh: "+25 DRAGON OBLITERATED").

## Game feel
- **Hitstop:** waktu membeku sepersekian detik saat kill, parry, kill elite, ganti fase, dan boss mati.
- **Screen shake:** saat terkena damage, slam, ledakan, dan boss.
- Shockwave visual untuk slam, ledakan, ganti fase, dan kematian boss.

## Cara uji tambahan
7. Wave 1-3 harus diakhiri tulisan WAVE CLEARED lalu jeda 3 detik.
8. Di wave 3 ada musuh emas (elite).
9. Boss muncul dengan HP bar. Turunkan HP sampai di bawah 66%, harus ada PHASE II.
10. Saat slam, lompat tepat waktu dan HP tidak berkurang.
11. Parry bola api boss, HP bar turun cukup besar.
