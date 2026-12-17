# Tahap 2: Combat Feel (terinspirasi ULTRAKILL)

## Asset yang dipakai
- **16 Fire Monsters (Sassion)** sekarang dipakai penuh. Sebelumnya tiap monster hanya 4 frame idle.
  `tools/build_monster_sheets.py` membangun ulang `assets/monsters/anim/*_anim.png` dan `assets/frames/*_frames.tres` dari frame asli pack:

  | Animasi | Frame pack | Dipakai saat |
  |---|---|---|
  | `spawn` | 2-8 | Musuh muncul (bara berkumpul jadi tubuh). Selama ini musuh belum bergerak atau menyerang |
  | `default` | 9-40 | Idle / mengejar |
  | `attack` | 41-50 | Ancang-ancang serangan, terkam Hound. Kecepatannya dipas ke waktu windup |
  | `special` | 61-77 | Lantern membesar sebelum meledak, boss mengaum saat ganti fase |
  | `death` | 78-87 | Mati: tubuh terbakar lalu hancur jadi bara |

  Varian yang dipilih identik piksel per piksel dengan sprite lama, jadi tampilan monster tidak berubah.
- **Muzzle flash** diambil dari api Lantern (frame 43-44), lalu badan lenteranya dibuang (`assets/fx/muzzle_flash.png`).
- Project tidak punya asset senjata, jadi senjata dibangun dari mesh primitif low-poly (gaya yang sama dengan pilar arena).
- Untuk membangun ulang sheet: `python3 tools/build_monster_sheets.py` (butuh Pillow).

## 1. Hit feedback & kill effect
- **Musuh terkena:** kilatan warna (sudah ada), sprite memipih sesaat (squash), percikan piksel dan "darah api" di titik kena.
- **Musuh mati:** animasi death dari pack, kilatan putih, ledakan bara (lebih besar untuk elite/boss), cahaya sesaat, hitstop, suara kill, dan hitmarker merah.
- **Pemain terkena:** vignette merah berpiksel, busur penunjuk arah serangan, view punch dan kamera miring menjauhi sumber, senjata tersentak, angka HP berkedip, suara hurt. Saat HP ≤ 30, vignette berdenyut dan angka HP berkedip merah.
- **Hitmarker:** X putih kecil saat mengenai, X merah besar saat membunuh.

## 2. Minimap (`scripts/minimap.gd`)
- Pojok kiri atas, 168×168 px, tidak menabrak HUD lain.
- Berputar mengikuti arah hadap pemain (depan = atas) dengan penanda N.
- Isinya lantai arena, 25 pilar, musuh (merah), elite (emas), boss (besar, berkedip), dan bola api. Musuh di luar jangkauan ditempel redup di tepi peta.
- Digambar 30x per detik dengan `_draw` (tanpa node per titik) supaya ringan.

## 3. Animasi menembak (`scripts/viewmodel.gd`, `scripts/bullet.gd`)
- Viewmodel 3 senjata dengan aksen warna: shotgun oranye, revolver kuning, cryo cyan.
- Recoil memakai **spring**: menendang cepat lalu kembali halus. Ditambah sway mengikuti mouse, bob mengikuti langkah, dan senjata miring saat dash.
- Shotgun dipompa setelah tembakan, silinder revolver berputar 60°, coil cryo berputar dan menyala.
- Muzzle flash sprite + cahaya sesaat yang menerangi arena di sekitar pemain.
- Ganti senjata: senjata lama turun lalu yang baru naik (0,24 detik). Selama setengah pertama animasi tidak bisa menembak.
- Peluru berupa **tracer** memanjang searah gerak. Tracer keluar dari moncong lalu menyatu ke jalur crosshair, jadi bidikan tetap akurat.
- **Swept raycast** per physics frame: peluru cepat tidak lagi menembus musuh (tunneling). Revolver sekarang 150 unit/detik.
- Firing rate dan damage tidak diubah.

## 4. Pisau & parry
- **Pisau:** tangan kiri menebas diagonal dengan jejak sabetan. Damage keluar tepat di momen sabetan (0,06 detik), ditambah hitstop, shake, dan percikan api.
  - **Perbaikan bug:** pisau dulu mengenai musuh di belakang pemain dan di balik pilar. Sekarang hanya kerucut ±70° di depan dan harus terlihat (raycast).
- **Parry (E):** tangan kiri memukul ke depan. **Jendela parry 0,2 detik** dicek setiap frame (dulu hanya di frame tombol ditekan, ke segala arah).
  - Menangkis **bola api** di depan (radius 5,5) dan **serangan jarak dekat** (cakar, terkaman Hound). Cakar yang ditangkis membuat musuh terpental dan terkena 60 damage.
  - Parry berhasil: kilatan putih, teks **PARRY**, percikan cyan, cahaya, hitstop 0,12 detik, shake, zoom kamera, +10 HP, dan stamina dikembalikan.
  - Push ke musuh sekitar tetap seperti sebelumnya.

## 5. Dash & stamina
- Dash (SHIFT) dan 3 bar stamina sudah ada, jadi yang dilakukan adalah penyempurnaan:
  - Stamina sekarang pecahan: bar terisi perlahan dan terlihat di HUD. Isi ulang dimulai 0,4 detik setelah terakhir dipakai, 1 bar per 0,65 detik.
  - Bar berkedip merah kalau stamina tidak cukup, dan "memantul" saat satu bar penuh.
  - Cooldown 0,2 detik antar dash.
  - **I-frame** selama dash: dash menembus serangan seperti di ULTRAKILL.
  - Efek: FOV kick, garis kecepatan, jejak bara di lantai, suara dash, senjata tertinggal ke arah berlawanan.
  - Sisa momentum setelah dash supaya tidak berhenti mendadak.

## Perbaikan lain
- **Audio:** `AudioStreamWAV` 8-bit di Godot memakai sampel *signed*, sedangkan kode lama menulis *unsigned*, sehingga semua suara pecah. Sudah diperbaiki, dan suara sekarang di-cache (sebelumnya dibuat ulang setiap tembakan). Suara baru: hit, kill, slash, hurt.
- Musuh yang sedang animasi mati langsung keluar dari group `enemies`, jadi tidak lagi dibidik, dikenai pisau, atau tampil di minimap.

## Performa
- Partikel `CPUParticles3D` sekali pakai dengan mesh dan material yang dipakai bersama. Maksimal 40 emitter dan 6 lampu efek aktif sekaligus.
- Viewmodel, HUD tempur, dan minimap masing-masing satu node `_draw`/mesh, tanpa node baru per tembakan (kecuali tracer peluru yang memang sudah ada).
- Suara pelet shotgun dibatasi satu kali per 0,05 detik.

## Cara uji
1. Buka project di Godot 4.7 sampai import asset baru selesai. Jalankan (F5).
2. Musuh muncul dari kumpulan bara (animasi spawn), lalu mulai mengejar.
3. Tembak tiap senjata: muzzle flash, recoil, tracer, pompa shotgun, dan silinder revolver berputar.
4. Ganti senjata 1/2/3: animasi turun-naik.
5. Bunuh musuh: animasi terbakar, ledakan bara, dan hitmarker merah.
6. Klik kanan di depan musuh: tangan menebas. Coba tebas musuh di belakangmu, seharusnya tidak kena.
7. Tekan E tepat sebelum bola api mengenai: muncul PARRY dan bola api berbalik. Coba juga saat Hound menerkam.
8. Dash 3x berturut-turut: bar stamina kosong, berkedip merah saat dicoba lagi, lalu terisi perlahan.
9. Biarkan diri terkena dari samping: busur merah muncul di sisi yang benar.
10. Minimap: putar badan, peta ikut berputar dan musuh tampil di posisi yang benar.

---

# Tahap 2B: Ultimate Skill NOVA CANNON (tombol Q)

Laser energi besar selama 3 detik, terinspirasi ultimate Gord dan Kamehameha. **Mulai Tahap 3 laser ini menjadi ultimate HYPER BEAM milik role MARKSMAN** (`scripts/ults/ult_hyper_beam.gd`).
File baru: `scripts/ultimate_laser.gd`, `scripts/skill_bar.gd`. Input baru: `ultimate` = **Q** (E tetap parry).

## Energi
| Sumber | Energi |
|---|---|
| Pasif | +0,6 / detik |
| Damage peluru ke musuh | 2% dari damage |
| Tebasan pisau | +3 per musuh |
| Parry berhasil | +10 |
| Kill / kill elite | +5 / +12 |

- Skill hanya bisa dipakai saat energi **100%**. Setelah dipakai energi kembali 0, lalu ada **OVERHEAT 2,5 detik** (energi tidak bertambah).
- Energi tidak bertambah selama laser aktif, jadi laser tidak bisa mengisi dirinya sendiri.
- Perkiraan waktu penuh: sekitar 25-50 detik pertarungan aktif, 167 detik kalau diam.

## Skill bar (tengah bawah)
- 20 segmen cyan dan persentase real-time: `[Q] NOVA CANNON 73%`.
- **READY:** bar berdenyut terang, bingkai bercahaya, teks berkedip, ditambah bunyi dan popup style saat baru penuh.
- **ACTIVE:** bar mengosong mengikuti sisa durasi.
- **OVERHEAT:** bar oranye terisi selama cooldown.
- **Q sebelum penuh:** bar bergetar merah, teks "NOT ENOUGH ENERGY", bunyi tolak.

## Alur (FSM skill)
| Fase | Durasi | Yang terjadi |
|---|---|---|
| CHARGING | 1,0 dtk | Tangan kiri maju, senjata turun. Partikel energi tersedot ke bola cahaya yang membesar, 2 cincin menyusut, cahaya dan getaran makin kuat, nada naik |
| FIRING | 3,0 dtk | Jeda sepersekian detik lalu kilatan layar cyan, shake, FOV kick, sentakan kamera. Beam keluar dari bola energi di depan tangan dan mengikuti bidikan dengan sedikit "berat" |
| ENDING | 0,4 dtk | Beam menipis (mulai menipis di 0,4 detik terakhir FIRING), bola runtuh, uap energi keluar, tangan ditarik kembali |

- Selama CHARGING dan FIRING: menembak, pisau, parry, dan ganti senjata dikunci. Pemain **tetap bisa bergerak** (60% / 45% kecepatan), melihat sekeliling, melompat, dan dash.
- Skill dibatalkan otomatis kalau pemain mati, game di-pause ke menu, atau game berakhir.

## Visual beam
- 3 lapisan (inti putih, tengah cyan, luar cyan transparan additive) berupa mesh 8 sisi, dengan **tekstur piksel 4 tingkat warna** yang mengalir sepanjang beam.
- Corong 2,5 m melebar dari tangan, lalu badan beam radius 1 m. Di layar, lebar beam sekitar 2x lebar musuh di semua jarak.
- 5 cincin energi meluncur sepanjang beam, partikel kotak di sekitarnya, dan cahaya di pangkal serta ujung.
- Ujung beam di pilar atau lantai: bola tumbukan, cahaya, dan percikan setiap tick.
- Tidak ada asset laser di project, jadi semua efek dibuat dari mesh low-poly + tekstur piksel yang dibangkitkan kode, senada dengan pixel art.

## Damage & hit detection
- Beam menembus semua musuh, tetapi berhenti di pilar dan lantai (raycast layer dunia).
- Hit detection: jarak terdekat segmen beam ke **sumbu kapsul collider** tiap musuh (`Geometry3D.get_closest_points_between_segments`), kena kalau ≤ radius beam + radius kapsul. Akurat untuk musuh kecil maupun boss.
- Damage **per tick 0,1 detik**: 22 x style multiplier. Maksimal 1 tick per frame, 31 tick per aktivasi di frame rate berapa pun (sudah disimulasikan di 30/60/144 fps).
  - Total per musuh 682 (x1,0) sampai 1023 (x1,5).
  - Musuh biasa wave 3 mati sekitar 1,25 detik, elite sekitar 2,75 detik, boss kehilangan sekitar 21% HP.
- Beam juga menghancurkan bola api musuh yang dilewatinya.
- **Kill oleh laser:** musuh "menguap" (ledakan energi putih-cyan + cahaya), style "VAPORIZED" +30. Kill ≥ 3 dalam satu aktivasi memberi bonus "NOVA MASSACRE xN". Hitstop per kill dimatikan selama laser supaya tidak tersendat.

## Cara uji
11. Bertarung sampai bar bawah penuh: muncul bunyi, popup, dan bar berdenyut.
12. Tekan Q sebelum penuh: bar bergetar merah.
13. Tekan Q saat penuh: 1 detik charging, kilatan layar, lalu beam 3 detik. Gerakkan mouse, beam mengikuti.
14. Arahkan ke pilar: beam berhenti di pilar dengan percikan di ujungnya. Arahkan ke kerumunan: semua yang terkena menguap.
15. Setelah selesai: bar oranye OVERHEAT sekitar 2,5 detik, lalu mulai terisi dari 0.
