# Cara Main Bareng (Co-op LAN)

Co-op 2-4 pemain melawan wave dan boss bersama. **Semua pemain harus di jaringan yang sama**: satu WiFi atau satu hotspot HP. Tidak perlu internet dan tidak perlu server.

> Main LAN hanya bisa di **versi desktop (.exe)**. Browser tidak mengizinkan koneksi LAN (UDP), jadi versi web/Vercel tetap untuk main solo.

## 1. Buat file .exe (sekali saja, di satu laptop)
1. Buka project di Godot 4.7.
2. Editor > Manage Export Templates > Download and Install (kalau belum).
3. Project > Export > pilih preset **"Windows Desktop"** (sudah disiapkan) > **Export Project**.
4. Hasilnya `build/windows/SCORCHED.exe` (satu file, data game sudah tertanam di dalamnya).
5. Bagikan file .exe itu ke teman (flashdisk, Google Drive, dsb). Semua pemain harus memakai .exe dari **versi yang sama**.

## 2. Main
| Host (yang membuat ruangan) | Teman (yang bergabung) |
|---|---|
| Isi nama > **HOST LAN GAME** | Isi nama > **JOIN LAN GAME** |
| Pilih role > CONFIRM ROLE | Ruangan host **muncul otomatis** di daftar > klik |
| Masuk LOBBY. IP kamu tertera di atas | Pilih role > CONFIRM ROLE > masuk LOBBY |
| Tunggu semua READY > **START GAME** | Tekan **READY** |

- Di lobby, setiap pemain bisa **CHANGE ROLE**. Boleh 4 role berbeda atau sama.
- Kalau ruangan tidak muncul di daftar: ketik IP host (contoh `192.168.1.7`) di kolom IP lalu **JOIN IP**.
- Host juga bisa START sendirian (untuk mencoba).

## 3. Saat pertama kali menjalankan sebagai host: Windows Firewall
Muncul jendela "Windows Defender Firewall has blocked some features". Centang **Private networks** lalu klik **Allow access**.
Kalau terlewat: Control Panel > Windows Defender Firewall > Allow an app > centang SCORCHED (Private). Port yang dipakai: **UDP 7777** (game) dan **UDP 7778** (pencarian ruangan).

## 4. Aturan co-op
- **Host** menjalankan musuh, wave, dan boss. Kalau host keluar, permainan berakhir untuk semua.
- **Tumbang:** HP 0 berarti kamu menonton sampai **wave berikutnya dimulai**, lalu bangkit dengan HP penuh (style & energi ultimate tetap).
- **Game over** hanya kalau **semua** pemain tumbang bersamaan. Menang kalau boss mati.
- Tag nama & HP teman terlihat menembus pilar. Ultimate teman juga terlihat: perisai, lingkaran darah, beam, dan peringatan nuklir.
- Peluru tidak melukai teman (tidak ada friendly fire), tapi tertahan oleh badan teman.
- **Pause (ESC)** tidak menghentikan game, karena pemain lain masih bermain. Tombol R dan F9 tidak aktif di co-op (F9 tetap bisa dipakai host).
- Selesai main: host menekan **PLAY AGAIN (SEMUA)** atau **BACK TO LOBBY**.

## 5. Kalau tidak bisa terhubung
| Gejala | Penyebab & solusi |
|---|---|
| Ruangan tidak muncul & JOIN IP gagal | WiFi kampus/kantor sering memblokir koneksi antar-perangkat (*client isolation*). **Pakai hotspot HP**: semua laptop sambung ke hotspot yang sama. |
| Ruangan tidak muncul, tapi JOIN IP berhasil | Broadcast diblokir router. Pakai JOIN IP saja. |
| "Tidak bisa terhubung ke host" | Firewall host belum mengizinkan (lihat langkah 3), atau IP salah. |
| "Versi game berbeda dengan host" | Semua pemain harus memakai .exe hasil export yang sama. |
| "Port 7777 sedang dipakai" saat HOST | Ada game SCORCHED lain yang masih terbuka di laptop itu. Tutup dulu. |

## 6. Mencoba di satu laptop (tanpa teman)
1. Di Godot: Debug > Customize Run Instances > Enable Multiple Instances > isi **2** > OK.
2. Tekan F5, maka dua jendela game terbuka.
3. Jendela 1: HOST LAN GAME. Jendela 2: JOIN LAN GAME > ketik IP `127.0.0.1` > JOIN IP.
   (Pencarian otomatis kadang tidak menangkap broadcast dari laptop yang sama. Itu normal.)
