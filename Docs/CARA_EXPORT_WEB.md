# Cara Export ke Web dan Deploy ke Vercel

Preset "Web" sudah disiapkan di `export_presets.cfg` (single-threaded, output ke `build/web/`).
Versi web lama (JavaScript) dipindah ke `legacy_web/` dan tidak dipakai lagi.

1. Buka project di Godot (versi sama dengan `config/features`, yaitu 4.7).
2. Editor > Manage Export Templates > Download and Install (sekali saja, gratis).
3. Tes: klik ikon Remote Debug (pojok kanan atas) > Run in Browser.
4. Export: Project > Export > pilih "Web" > Export Project > simpan sebagai `build/web/index.html`.
   Matikan centang "Export With Debug" untuk versi final.
5. Vercel (gratis, Hobby):
   - Cara A (paling gampang): vercel.com > Add New > Project > import repo GitHub > Root Directory = `build/web`, Framework Preset = Other > Deploy.
     Folder `build/web` harus ikut di-commit ke GitHub.
   - Cara B: `npm i -g vercel`, lalu `cd build/web` dan `vercel --prod`.
6. Bagikan link `xxxx.vercel.app` ke teman.

Catatan: jangan buka `build/web/index.html` dengan klik dua kali (file://), karena game tidak akan jalan. Selalu lewat server (langkah 3) atau Vercel.
