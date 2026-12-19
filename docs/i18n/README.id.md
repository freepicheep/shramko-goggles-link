> Diterjemahkan dari [README bahasa Inggris](../../README.md) pada commit `6a992f8`; kalau ada perbedaan, README bahasa Inggris yang benar.

# Shramko Goggles Link

> Shramko Goggles Link adalah proyek open-source yang independen dan tidak resmi. Proyek ini tidak dibuat, didukung, disponsori, atau ditopang oleh DJI (SZ DJI Technology Co., Ltd.) atau afiliasinya. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra, dan DJI Goggles N3 adalah merek dagang pemiliknya; nama-nama itu dipakai di sini hanya untuk menyebut goggles mana yang bisa dipakai dengan alat ini.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Ikon Shramko Goggles Link: goggles dengan layar PC di visor dan kabel USB" width="96" align="right">

**Tampilkan layar PC kamu di DJI Goggles 3 atau DJI Goggles Integra lewat kabel USB — terbangkan simulator FPV apa pun di goggles-mu, dengan head tracking di Goggles 3. Gratis dan open source.** Tanpa input HDMI, tanpa capture card: satu launcher mengubah monitormu menjadi layar USB untuk goggles dan men-streaming-nya di 1080p, sampai 100 fps.

Terjemahan bagian pengguna: [Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md) · [Italiano](README.it.md) · [Español](README.es.md) · [简体中文](README.zh-Hans.md) · [Magyar](README.hu.md) · [Polski](README.pl.md).

**Ngobrol dengan kami di [Discord](https://discord.gg/rRDyyAXRv5):** bertanya, tunjukkan penerbanganmu, temui pilot lain.

**Berjalan di DJI Goggles 3 dan DJI Goggles Integra.** Banyak pilot memakainya di Goggles 3 (firmware 01.00.1300, 1400, dan 1600); di Integra sudah dijalankan oleh kami dan oleh Canaill51 (firmware 01.09.00.00). Gratis dan open source.

Di Goggles 3 program ini memakai mode service milik goggles sendiri dan memasang receiver kecil di dalamnya; saat program ditutup, goggles kembali ke layar DJI dengan sendirinya. Di Integra program ini memakai layar DJI Virtual Flight bawaan goggles dan tidak memasang apa pun di dalamnya. [Cara kerjanya dan hal yang perlu diketahui →](../warnings.md)

<sub>Memakainya berarti menyetujui syarat penggunaan: perangkat lunak open-source gratis (AGPL-3.0), disediakan apa adanya, dipakai atas risiko sendiri. [Syarat →](../warnings.md#terms-of-use)</sub>

**▶ Unduh installer siap pakai dan lihat semua yang dilakukannya → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ Lihat cara kerjanya — demo 35 detik, DJI Goggles 3 terhubung ke PC: https://youtu.be/kaMC9F0RkKg**

[![Demo Shramko Goggles Link: desktop Windows di dalam DJI Goggles 3 lewat USB](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **Status (v1.6.9; catatannya ada di [docs/releases/1.6.9.md](../releases/1.6.9.md); 1.6.8: [docs/releases/1.6.8.md](../releases/1.6.8.md); 1.6.7: [docs/releases/1.6.7.md](../releases/1.6.7.md); 1.6.6: [docs/releases/1.6.6.md](../releases/1.6.6.md); 1.6.5: [docs/releases/1.6.5.md](../releases/1.6.5.md); 1.6.4: [docs/releases/1.6.4.md](../releases/1.6.4.md); 1.6.3: [docs/releases/1.6.3.md](../releases/1.6.3.md); 1.6.2: [docs/releases/1.6.2.md](../releases/1.6.2.md)):** berjalan langsung di **DJI Goggles 3** dan di **DJI Goggles Integra**. Pemeriksaan langsung terakhir yang lengkap atas installer jadi di Goggles 3 adalah pemeriksaan 1.6.0 (satu unit, firmware 01.00.1400, 2026-12-05: dari nol setelah goggles dimatikan dan dinyalakan lagi, jendela program siap dalam 3,8 detik, Start sampai gambar tampil 29 detik, Stop 4,3 detik; serangkaian jalan dalam satu siklus nyala dan dua sesi 5 menit berakhir dengan goggles kembali ke keadaan awalnya; detailnya di [docs/releases/1.6.0.md](../releases/1.6.0.md) dan [docs/STATUS.md](../STATUS.md)); kandidat 1.6.1 dijalankan di Goggles 3 yang sama dan lolos pemeriksaan jendela program. Integra: installer jadi menampilkan gambar di 54–77 fps di Integra kami sendiri, dan Canaill51 menjalankan 1.6.5 rilis di Integra-nya (firmware 01.09.00.00), jadi Integra didukung dan tidak lagi disebut eksperimental. **Goggles 2** tetap **eksperimental**: jendela program hanya memulainya dari layar Goggles setelah kotak risiko dicentang, dan kami belum memeriksanya sendiri (lihat [di bawah](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). Layar PC tampil di dalam goggles lewat USB, 1080p, 50 atau 100 fps (99 terkirim per detik dalam jalan 60 detik dengan 1.4.0; 40–50 diterima dengan simulator di depan); di Goggles 3 dengan head tracking, di Integra tanpa head tracking. Membutuhkan **Windows 10/11 64-bit**. Goggles 3 tidak butuh **perangkat lunak DJI apa pun**; Integra dan Goggles 2 membutuhkan driver USB DJI, yang disertakan bersama DJI Assistant 2. Kartu grafis AMD dan Intel belum kami periksa. Unduhannya satu berkas dengan versi di namanya, `ShramkoGogglesLink-Setup-<version>.exe`.

> **🍎 macOS (port tidak resmi):** tampilkan layar Mac kamu di DJI Goggles 3 memakai encoder perangkat keras Apple, sekitar 100 fps / 1080p dengan head tracking. Paket beta 1.6.5 ada di [halaman unduhan](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/): sudah diperiksa di goggles oleh jonkers71 di Mac dengan chip Apple, belum diperiksa di Mac Intel. Penyiapan dan pemakaiannya ada di **[mac/README.md](../../mac-app/README.md)**. Punya Mac dan mau membantu? [#263](https://github.com/AndriiShramko/shramko-goggles-link/issues/263) hanya butuh sepuluh menit dan tanpa kode; tugas lain ada di [CONTRIBUTING](../../CONTRIBUTING.md). Port-nya sendiri teruji di Apple Silicon (M1 Pro), macOS 15+, Goggles 3 firmware 01.00.1600.

> **🐧 Linux (eksperimental):** launcher yang kamu jalankan dari source, hanya untuk DJI Goggles 3: X11, dan Wayland dengan `--capture pipewire`. Kami belum menjalankannya sendiri di goggles. Mulai di sini: **[linux/README.md](../../core/README.md)**.

---

## Pertanyaan yang dijawab di sini

- **Bagaimana cara memakai DJI Goggles 3 sebagai monitor PC?** Colokkan goggles ke PC dengan kabel USB dan jalankan Shramko Goggles Link. Program ini menjadikan goggles layar USB dan men-streaming layar Windows kamu ke dalamnya — tanpa HDMI, tanpa capture card.
- **Bisakah saya menerbangkan simulator FPV di DJI Goggles 3?** Bisa. Jalankan simulatormu (Liftoff, VelociDrone, [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) gratis kami, atau apa pun di layar) dan simulator itu muncul di goggles, dengan head tracking goggles diteruskan ke simulator.
- **Tampilan PC di DJI Goggles 3 lewat USB dengan head tracking — apakah mungkin?** Mungkin, itulah persis yang dilakukan alat ini hari ini: 1080p, ~100 fps, head tracking 100 Hz diteruskan ke opentrack.
- **Apakah saya butuh capture card atau port HDMI di goggles?** Tidak. DJI Goggles 3 tidak punya input HDMI; alat ini men-streaming H.264 yang di-encode perangkat keras langsung lewat kabel USB.
- **Bisakah saya mengambil head tracking dari DJI Goggles 3 ke game atau simulator PC?** Bisa — orientasi goggles (yaw/pitch/roll, 100 Hz) dikirim ke opentrack (UDP 4242), jadi kamu bisa menoleh ke sekeliling.
- **Apa yang saya butuhkan untuk menjalankannya?** Windows 10/11 64-bit dan DJI Goggles 3 dengan kabel USB-C (untuk Integra lihat [di bawah](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). Tidak ada yang lain: tanpa DJI Assistant 2, tanpa kartu grafis khusus. Program ini memasang driver USB Windows sendiri pada jalannya yang pertama (satu konfirmasi Windows).
- **Apakah ini berjalan dengan DJI Goggles Integra atau Goggles 2?** Integra: ya, sejak 1.6.1 didukung; kami menjalankannya di Integra kami sendiri (buka *More > DJI Virtual Flight* di goggles terlebih dahulu; tidak ada head tracking di Integra). Kalau Start pertama tidak menampilkan apa-apa, tekan Stop lalu Start lagi; 1.6.1 seharusnya membuat itu lebih jarang, tetapi ini belum terbukti. Goggles 2: hanya sebagai eksperimen (jendela program memulainya dari layar Goggles setelah kotak risiko), kami belum memeriksanya sendiri; lihat [di bawah](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161). N3 tidak didukung. Pemilik N3 bisa membantu riset dengan alat eksperimental (mati secara bawaan).
- **Apakah ini berjalan di Mac atau Linux?** Hanya dengan DJI Goggles 3. Mac: paket beta, [mac/README.md](../../mac-app/README.md). Linux: launcher eksperimental dari source, [linux/README.md](../../core/README.md).
- **Kenapa PC saya tidak melihat DJI Goggles 3 di USB sama sekali?** Biasanya goggles sedang tidur, mati, atau dinyalakan sebelum kabel dicolokkan — lihat [Jendela menampilkan "Waiting for the goggles"](#jendela-menampilkan-waiting-for-the-goggles) di bawah.

## Yang dilakukannya

Goggles DJI tidak punya input HDMI, jadi biasanya kamu tidak bisa menampilkan monitor komputer di dalamnya. Shramko Goggles Link menjadikan goggles **layar USB untuk PC kamu**: program ini menangkap layar, meng-encode-nya ke H.264 di GPU NVIDIA kamu (NVENC), mengirimnya lewat kabel USB ke goggles, di mana decoder perangkat keras menampilkannya di lensa. Hasilnya cukup bagus untuk menerbangkan simulator: 1080p di 50 atau 100 frame per detik, dengan head tracking goggles dikirim kembali ke PC. Delay yang kami ukur, dan arti tiap angkanya, ada di [docs/STATUS.md](../STATUS.md).

- **Satu launcher, tanpa langkah manual.** Program ini mendeteksi model goggles lewat USB dan menjalankan jalur yang tepat untukmu.
- **DJI Goggles 3 (terverifikasi langsung):** receiver berjalan di goggles lewat root USB-debug (ADB); sender Windows (`eyepiece-pc`) men-streaming H.264 NVENC dan protokol Eyepiece. Root dan proses yang disuntikkan bertahan sampai goggles dimatikan; SELinux dikembalikan ke enforcing saat program berhenti (atau program mencetak langkah pemulihannya); berkas di `/vendor/natartos/` dan `/data/local/tmp/` tetap ada sampai `--uninstall`. Program ini tidak pernah menulis ke `/system`.
- **DJI Goggles Integra (didukung sejak 1.6.1) dan Goggles 2 (eksperimental):** lewat layar *DJI Virtual Flight* bawaan goggles; tanpa head tracking. Integra sudah dijalankan di goggles asli dengan installer jadi; Goggles 2 hanya oleh satu kontributor di kode yang lebih lama.
- **Head tracking:** orientasi goggles (100 Hz) diteruskan ke opentrack (UDP 4242) supaya kamu bisa menoleh di simulator.
- **Pendamping simulator FPV kami** — terbangkan [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) di goggles-mu.

## Persyaratan

| Persyaratan | Dibutuhkan | Catatan |
|---|---|---|
| Windows 10/11, 64-bit | Ya | untuk installer. Mac: paket beta, lihat [mac/README.md](../../mac-app/README.md). Linux: eksperimental, dari source, lihat [linux/README.md](../../core/README.md). Keduanya hanya untuk Goggles 3 |
| Kartu grafis | Apa saja | dicoba berurutan: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), lalu prosesor (`libx264`, 60 fps). Teruji langsung: NVIDIA dan hanya prosesor; AMD dan Intel belum dicoba di perangkat keras asli. Integra dan Goggles 2 berjalan hanya dengan NVIDIA atau AMD |
| DJI Assistant 2 | Tidak | Hanya Goggles 3 (Integra dan Goggles 2 membutuhkan driver USB yang disertakannya): berjalan dengan driver lamanya (`libusb0_dji`), driver barunya (`libusb0_device`, Assistant dari Agu 2023 ke atas), dan tanpa driver itu: maka driver WinUSB bawaan Windows diikat ke goggles pada jalannya yang pertama. DJI Assistant 2 yang terbuka ditutup otomatis, karena program itu menahan goggles untuk dirinya sendiri |
| **DJI Goggles 3** | **Terverifikasi** | gambar, head tracking, video 360 |
| DJI Goggles Integra | **Didukung** (1.6.1) | dijalankan di Integra kami sendiri dengan installer jadi; tanpa head tracking; buka *More > DJI Virtual Flight* di goggles terlebih dahulu |
| DJI Goggles 2 | Eksperimental | hanya mulai dari layar Goggles setelah kotak risiko (atau `--experimental-bridge`); belum kami periksa di kode rilis; firmware 01.13.00.00 pernah terlihat, tanpa klaim untuk firmware lain |
| DJI Goggles N3 | Eksperimental (1.7.2+) | di jendela setelah Anda menerima peringatannya; penguji komunitas mendapat gambar pada beberapa firmware, tidak kami periksa (kami tidak punya N3) |
| Android NDK r26+ | Hanya untuk build | hanya kalau kamu mem-build receiver di goggles dari source |

## Jendela menampilkan "Waiting for the goggles"

Artinya Windows tidak melihat goggles di USB sama sekali, dan tidak ada program yang bisa mengubah itu dari sisi PC. Setelah 12 detik jendela menampilkan apa yang dilihatnya (perangkat DJI yang bukan goggles, perangkat yang tidak bisa dikenali Windows, apakah goggles ini pernah berjalan di PC ini sebelumnya) dan apa yang harus dilakukan. Penyebab yang kami temukan di DJI Goggles 3 asli, yang paling sering dulu:

| Yang terjadi | Yang dilihat PC | Yang harus dilakukan |
|---|---|---|
| Goggles sedang tidur atau mati. Kalau dibiarkan, goggles tertidur, dan setelah 10 menit tertidur goggles mati | tidak ada apa-apa | pakai goggles-nya; kalau layar tetap gelap, nyalakan: tekan tombol power sekali, lalu tekan lagi dan tahan 2 detik |
| Goggles dinyalakan **sebelum** kabel dicolokkan. Port USB-C-nya lalu tetap di mode yang dimaksudkan untuk ponsel | tidak ada apa-apa, padahal goggles menyala dan kabelnya bagus | matikan lalu nyalakan lagi goggles dengan kabel terhubung |
| Goggles mati tetapi sedang mengisi daya dari PC | goggles terdaftar, tetapi tidak menjawab apa pun | nyalakan goggles; jendela melanjutkan dengan sendirinya |
| Kabel khusus isi daya, hub, colokan longgar | tidak ada apa-apa, atau "Unknown USB Device" | kabel USB-C dari kotak goggles, port di PC itu sendiri |

Kamu tidak harus memulai sesuatu dalam urutan tertentu: jendela menunggu, dan melanjutkan dengan sendirinya saat goggles muncul. Jendela juga mengembalikan gambar dengan sendirinya setelah kabel dicabut atau goggles dimulai ulang. Kamu bisa membaca pesan-pesan ini tanpa perangkat keras apa pun: `python scripts/simulate_waiting.py`.
