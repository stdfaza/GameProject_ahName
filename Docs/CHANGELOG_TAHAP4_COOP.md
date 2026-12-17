# Tahap 4: Co-op LAN 2-4 Pemain

Panduan pemain: `Docs/CARA_MAIN_LAN.md`.

## File baru
```
scripts/net/net.gd            autoload "Net": koneksi ENet, lobby, pencarian ruangan UDP
scripts/net/net_game.gd       sinkronisasi gameplay (anak Main: /root/Main/NetGame)
scripts/net/remote_player.gd  tampilan pemain lain (puppet)
scripts/ui/lan_browser.gd     layar JOIN: daftar ruangan + IP manual
scripts/ui/lobby.gd           lobby: pemain, role, ready, START
scripts/ui/mp_panels.gd       gaya UI bersama
```
`project.godot`: autoload `Net`. `export_presets.cfg`: preset baru **Windows Desktop** (embed PCK, `build/windows/SCORCHED.exe`).

## Jaringan
- **Transport:** ENet (UDP) port 7777, maks 4 pemain. Host = server yang juga bermain.
- **Pencarian ruangan:** host menyiarkan JSON `{tag, name, host, players, max, in_game}` tiap 1 dtk lewat UDP broadcast ke port 7778. Dikirim ke 255.255.255.255 dan ke alamat broadcast subnet tiap kartu jaringan (lebih andal di Windows). Ruangan hilang dari daftar kalau 3,5 dtk tidak terdengar.
- **Tag versi:** klien dengan versi berbeda, ruangan penuh, atau ruangan yang sedang bermain ditolak dengan pesan jelas.
- **Web:** ENet tidak ada di browser. Kelas ENet dibuat lewat `ClassDB` (bukan referensi langsung) supaya build web tetap jalan. Tombol HOST/JOIN dinonaktifkan dengan keterangan.

## Pembagian otoritas
| Hal | Yang memutuskan | Alasan |
|---|---|---|
| AI musuh, wave, boss, spawn, kematian musuh | Host | Satu sumber kebenaran untuk dunia |
| Gerak, HP, parry, dash, perisai Aegis pemain | Pemilik pemain | Respons instan tanpa jeda jaringan |
| Damage pemain ke musuh | Dikirim pemilik sebagai *request*, diterapkan host | Host tetap otoritatif atas HP musuh |
| Damage bola api & shockwave ke pemain | Komputer pemain yang terkena | Sesuai yang dilihat pemain, tidak dobel |
| Damage bola api pantulan ke musuh | Host | Satu kali hitung |
| Kredit kill (style, energi ultimate) | Host, ke pemain yang terakhir memberi damage | `Enemy.last_hit_peer` |

## Sinkronisasi
| Data | Laju | Channel |
|---|---|---|
| State pemain (posisi, arah, pitch, HP, senjata, role, mati, kode visual ultimate) | 20 Hz | unreliable 1 |
| State musuh (posisi, animasi, warna/telegraph, HP, kecepatan animasi) | 15 Hz | unreliable 2 |
| Event: spawn/mati musuh, bola api, parry, shockwave, banner, wave, fase boss, kill, tumbang, bangkit, menang/kalah | saat terjadi | reliable 0 |
| Tembakan pemain (visual tracer saja) | dikumpulkan per frame | unreliable 1 |

- **Musuh di klien = puppet:** AI mati, posisi diinterpolasi. Saat ditembak klien, efek kena langsung tampil, tapi HP lokal tidak pernah jatuh di bawah 1 (yang membunuh tetap host).
- **Bola api:** dibuat host lalu disalin ke semua komputer dengan ID yang sama, geraknya lurus jadi identik. Parry (termasuk pantulan Aegis) mengirim posisi, arah, speed, damage, dan pemantul ke semua. Saat mengenai pemain, bola api dihancurkan di semua komputer.
- **Shockwave** dari host dikirim ke semua. Damage-nya hanya ke pemain lokal masing-masing.
- **Pemain lain (RemotePlayer):** badan low-poly berwarna role, senjata mengikuti pitch, tag nama + HP menembus dinding, tergeletak abu-abu saat tumbang. Visual ultimate: perisai (Aegis), lingkaran 9 m (Blood Reaper), bola energi & beam (Hyper Beam), peringatan nuklir + ledakan (Apocalypse).
- Musuh mengincar pemain hidup terdekat, termasuk teman. Damage & cakar ke teman diteruskan ke komputernya, jadi parry dan perisai teman tetap bekerja.

## Aturan co-op
- Tumbang = menonton, lalu bangkit di awal wave berikutnya. Game over kalau semua tumbang.
- Pause tidak membekukan dunia. Hitstop dimatikan (memperlambat waktu host akan memperlambat semua).
- R (restart) hanya untuk solo. F9 hanya untuk host. Skor ke server tidak dikirim saat co-op.
- Panel akhir: host **PLAY AGAIN (SEMUA)** / **BACK TO LOBBY**, klien menunggu atau **LEAVE**.
- Host keluar: semua klien kembali ke menu dengan pesan "Koneksi ke host terputus". Klien keluar: puppet-nya hilang dan banner "PLAYER LEFT".

## Yang tidak berubah
Mode solo berjalan persis seperti sebelumnya: semua hook jaringan hanya aktif saat `Net.active`.

## Batasan yang diketahui
- Efek kill khusus ultimate (VAPORIZED, REAPED) tampil di komputer host. Klien tetap mendapat animasi kematian, kredit, dan hitmarker kill.
- Posisi musuh di klien tertinggal sekitar 70-100 ms dari host (interpolasi). Di LAN tidak terasa, tapi lewat internet akan terasa.
- Tidak ada fitur reconnect. Pemain yang keluar harus bergabung lagi dari lobby setelah ronde selesai.

## Perbaikan v5.1: tata letak UI
- Bug: Control yang dibuat lewat kode memakai `set_anchors_preset(PRESET_FULL_RECT)`. Di Godot 4 fungsi itu mempertahankan ukuran lama, yaitu 0x0, sehingga layar ikut berukuran 0x0 di pojok kiri atas. Panel lobby dan JOIN jadi terpotong di pojok, dan latar gelapnya tidak muncul.
- Dampak yang sama terjadi di **CombatHUD**: hitmarker, vignette merah, indikator arah damage, garis dash, kilatan & teks PARRY, serta pewarnaan layar ultimate semuanya tergambar di pojok kiri atas. Role Select juga terdampak.
- Perbaikan: diganti `set_anchors_and_offsets_preset(PRESET_FULL_RECT)` di 11 tempat (combat_hud, lobby, lan_browser, mp_panels, role_select).

## Perbaikan v5.2: musuh tidak muncul di layar klien
- Error klien: `Failed to instantiate scene state of "", node count is 0` lalu `Invalid assignment of property 'net_puppet' ... null instance` di `net_game.gd` saat host memunculkan musuh.
- Penyebab: preload melingkar. `net_game.gd` mem-preload `enemy.tscn` / `fireball.tscn`, sedangkan `enemy.gd` & `fireball.gd` memakai kelas `NetGame`. Godot 4 memberi PackedScene kosong pada siklus seperti ini.
- Perbaikan: NetGame memuat scene saat dibutuhkan (`load`) lewat `_spawn()`, dengan pengecekan null. `enemy.gd` juga memuat `fireball.tscn` di `_ready` (siklus Enemy, Fireball, NetGame, Enemy yang serupa).
- Tambahan: `icon.svg` yang dirujuk `project.godot` tetapi tidak ada sekarang dibuat. Parameter `wrap` di role_select diganti nama `wrap_text` (bentrok nama fungsi bawaan).
