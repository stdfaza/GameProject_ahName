# Tahap 3: Role Selection & Ultimate Unik

Alur game: **START (nama) -> CHOOSE YOUR ROLE -> CONFIRM -> gameplay**.
Ultimate tetap di tombol **Q** (sesuai permintaan sebelumnya). **E tetap parry.**
Untuk memindah ultimate ke E: ubah aksi `ultimate` di Project Settings > Input Map, dan pindahkan `push` (parry) ke tombol lain.

## Struktur (modular)
```
scripts/roles/role_db.gd          semua angka role (satu tempat untuk balancing)
scripts/ults/ultimate_base.gd     kelas dasar: API bersama + helper
scripts/ults/ult_blood_reaper.gd  BERSERKER
scripts/ults/ult_hyper_beam.gd    MARKSMAN (laser tahap 2B)
scripts/ults/ult_aegis.gd         TANK
scripts/ults/ult_apocalypse.gd    MAGE
scripts/ui/role_select.gd         halaman pemilihan role
scripts/ui/role_icon.gd           ikon animasi pixel art tiap ultimate (menu & HUD)
```
- Player hanya memanggil API `UltimateBase`: `start`, `cancel`, `is_active`, `blocks_actions`, `move_mult`, `get_progress`, `modify_incoming_damage`, `on_melee_attack`, `handle_input`, dan sinyal `finished(refund)`.
- Empat ultimate tidak saling bergantung. Player memuat satu script ultimate sesuai role (`ult_script` di RoleDB).
- Role tersimpan di `user://player_data.cfg` bersama nama. Role tetap sama saat retry atau restart, dan hanya berubah lewat menu pemilihan role (Quit to Menu > START).

## Statistik role
| Role | HP | Senjata | Pisau | Damage diterima | Speed | Pasif |
|---|---|---|---|---|---|---|
| Berserker | 115 | x1,0 | **x1,5** | x0,9 | 13,7 | Pisau heal x1,5, jangkauan 5 m |
| Marksman | 100 | **x1,3** | x1,0 | x1,15 | 13,7 | Senjata api +30% |
| Tank | **180** | x0,85 | x1,0 | **x0,7** | 11,4 | Jendela parry 0,32 dtk, push x1,6 |
| Mage | 80 | x1,05 | x1,0 | x1,15 | 13,0 | Peluru cryo memperlambat musuh 45% selama 1,5 dtk (musuh tampak kebiruan) |

HP efektif (HP / damage diterima): Tank 257, Berserker 128, Marksman 87, Mage 70.

## Ultimate
Ketentuan bersama: energi 0-100 (sumber sama seperti tahap 2B), hanya bisa dipakai saat 100%, lalu kosong + recharge 2,5 dtk. Tidak bisa diaktifkan saat mati, pause, atau saat ultimate lain berjalan. Semua dibatalkan otomatis kalau pemain mati atau game berhenti.

### BERSERKER: Blood Reaper
- **ACTIVATE 0,5 dtk** (senjata terkunci, gerak 70%): kilatan merah, layar berwarna merah, lingkaran darah radius 9 m mengembang dari kaki, tangan kiri menyala merah.
- **DRAIN 4 dtk** (bebas menyerang): tiap 0,25 dtk semua musuh dalam radius kena 14 damage (224 total per musuh). Darah berupa kotak piksel terbang melengkung dari musuh ke dada pemain (pool 40 objek, tanpa alokasi baru).
- **Lifesteal:** 40% dari damage nyata menjadi HP, maks 8 HP per tick dan 70 HP per ultimate. HP boleh sampai 130% (overheal: bar & angka HP keemasan, meluruh 3 HP/dtk).
- Kill: ledakan darah besar + "REAPED". 2 kill atau lebih: "BLOOD HARVEST xN".
- **ENDING:** lingkaran runtuh + gelombang kejut merah.

### MARKSMAN: Hyper Beam
Sama dengan NOVA CANNON tahap 2B: charging 1 dtk, beam 3 dtk, 31 tick x 22 damage, hit detection kapsul, berhenti di pilar.

### TANK: Aegis Reflection
- **ACTIVATE 0,35 dtk:** perisai bola radius 2,4 m mengembang (shader fresnel: tengah pandangan tetap bening, tepi layar menyala heksagon berpiksel).
- **ACTIVE 4,5 dtk:** pemain **kebal** terhadap semua damage (proyektil, cakar, shockwave, ledakan). Pemain tetap bisa menembak.
  - Bola api yang masuk perisai dipantulkan ke **penembaknya** (fireball sekarang menyimpan `source`), atau ke musuh terdekat kalau penembaknya sudah mati.
  - Damage pantulan 45, **+10% per pantulan** (maks +100%).
  - **Anti infinite loop:** proyektil pantulan ditandai `is_parried` dan tidak pernah diproses lagi. Pantulan juga tidak memakai bonus x3 parry ke boss.
  - Cakar atau terkaman musuh ditangkis: penyerang terpental + 35 damage ("SHIELD BASH").
  - Penghitung "REFLECT xN" di bawah crosshair. Bonus "PERFECT AEGIS" di 5, 10, dan 15 pantulan.
  - Perisai berkedip di 1 detik terakhir sebagai peringatan.
- **ENDING:** perisai meledak. Damage area 7 m = 60 + 12 per pantulan (maks 240), musuh terpental, gelombang kejut cyan.

### MAGE: Apocalypse
- **TARGETING:** lingkaran merah radius 10 m dengan tanda silang mengikuti crosshair di lantai (jangkauan 65 m, dibatasi di dalam arena).
  - **Klik kiri / Q** = jatuhkan. **Klik kanan** = batal (energi dikembalikan penuh). Otomatis jatuh setelah 6 dtk.
  - Senjata dikunci selama membidik, gerak 85%.
- **WARNING 2,4 dtk:** lingkaran terkunci dan berkedip makin cepat, layar menggelap merah, sirene, teks "INCOMING". Nuklir (badan, sirip, hulu ledak menyala, jejak api) jatuh miring dari ketinggian 70 m dengan percepatan. Musuh sempat bergerak keluar lingkaran.
- **IMPACT:** damage **falloff**: pusat 500, tepi 150 (linier). Musuh yang selamat terpental keluar.
  - Visual: bola api mengembang, 2 gelombang kejut, api, asap, puing, kilatan cahaya besar.
  - Shake dan kilatan makin lemah kalau pemain jauh dari ledakan, supaya tetap nyaman.
  - Pemain tidak terkena ledakannya sendiri.
- **BURN 4 dtk:** tanah hangus + api di 70% radius, 10 damage per 0,5 dtk.

### Perkiraan output (style x1,0)
| Ultimate | Per musuh | Ke boss (3200 HP) | Ciri |
|---|---|---|---|
| Blood Reaper | 224 | 7% | Semua arah, heal s/d 70, tetap bisa menyerang |
| Hyper Beam | 682 | 21% | Hanya musuh di jalur beam |
| Aegis | 132+ (pantulan & ledakan) | sekitar 15% | Kebal 4,85 dtk |
| Apocalypse | 150-500 + 80 burn | 18% | Area 10 m, ada jeda 2,4 dtk |

## Menu Role Selection
- 4 kartu: nama, nomor tombol, tag, **preview animasi ultimate** (pixel art 32x32 bergerak), deskripsi, bar stat HP/DMG/DEF/SPD, pasif, nama & deskripsi ultimate, kelebihan (+) & kelemahan (-).
- Hover: kartu membesar 5% dan bingkai menyala. Terpilih: bingkai tebal warna role + glow berdenyut.
- Saat dibuka, kartu muncul satu per satu. Saat CONFIRM: kartu terpilih melonjak, kartu lain memudar, layar memudar gelap, lalu game dimulai.
- Kontrol: klik / klik ganda / tombol 1-4 / panah kiri-kanan / A-D, ENTER = mulai, ESC atau BACK = kembali.

## HUD
- Kiri bawah: **nama role** (warna role), angka HP, **HP bar** (emas saat overheal), stamina, senjata.
- Tengah bawah: **ikon ultimate** animasi sesuai role, nama ultimate, bar energi warna role dengan persentase. Saat siap: ikon & bar bercahaya berdenyut. Saat aktif: bar mengosong sesuai sisa durasi. Setelahnya: RECHARGE.
- Di bawah crosshair: teks status ultimate (REFLECT xN, INCOMING, petunjuk target, dll).

## Cara uji
1. START, lalu pilih tiap role dengan tombol 1-4 dan amati preview & stat. Konfirmasi dengan ENTER.
2. **Berserker:** dekati 3+ musuh lalu Q. Darah terbang ke pemain, HP naik melewati maks (emas).
3. **Marksman:** Q, laser 3 detik.
4. **Tank:** dekati Devil/Dragon (penembak) lalu Q. Bola api berbalik ke penembaknya, counter naik, ledakan di akhir.
5. **Mage:** Q, arahkan lingkaran ke kerumunan, klik kiri. Coba juga klik kanan (batal, energi kembali 100%).
6. Tembak musuh dengan cryo (tombol 3) sebagai Mage: musuh kebiruan dan melambat.
7. Mati / restart: role tetap sama. Quit to Menu > START: menu role muncul dengan pilihan terakhir.
8. Pastikan fitur lama tetap jalan: tembak, pisau, parry (E), dash, minimap, boss (F9).
