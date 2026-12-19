> Bu belge [İngilizce README](../../README.md) dosyasının `38d8ede` commit'inden çevrilmiştir; aralarında fark olması durumunda İngilizce README esas alınır. Bu çeviri 1.4.0 sürümünü anlatır; güncel durum için [İngilizce README](../../README.md) dosyasına bakın.

# Shramko Goggles Link

> Shramko Goggles Link bağımsız, resmi olmayan açık kaynaklı bir projedir. DJI (SZ DJI Technology Co., Ltd.) veya bağlı kuruluşları tarafından üretilmemiş, onaylanmamış, desteklenmemiş ya da sponsorluğu üstlenilmemiştir. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra ve DJI Goggles N3 sahiplerinin ticari markalarıdır; burada yalnızca bu aracın hangi gözlüklerle çalıştığını belirtmek için kullanılmıştır.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Shramko Goggles Link simgesi: vizöründe PC ekranı ve USB kablosu bulunan gözlük" width="96" align="right">

**PC ekranınızı USB kablosu üzerinden DJI Goggles 3'e yansıtın — kafa takibi ile herhangi bir FPV simülatörünü gözlüğünüzde uçurun. Ücretsiz ve açık kaynak.** HDMI girişi yok, yakalama kartı yok: tek bir başlatıcı monitörünüzü gözlük için bir USB ekranına dönüştürür ve 1080p, ~100 fps hızında aktarır.

**Bugün DJI Goggles 3 üzerinde çalışmaktadır.** Pilotlar 01.00.1300, 1400 ve 1600 donanım yazılımlarında kullanmaktadır ve pek çok pilot tarafından aktif olarak kullanılmaktadır. Ücretsiz ve açık kaynaktır.

Program gözlüğün kendi servis modunu kullanır ve içine küçük bir alıcı yerleştirir. Programı kapattığınızda gözlük kendiliğinden DJI ekranına geri döner. [Nasıl çalışır ve bilmeniz gerekenler →](../warnings.md)

<sub>Kullanmanız, kullanım koşullarını kabul ettiğiniz anlamına gelir: ücretsiz açık kaynaklı yazılım (AGPL-3.0), olduğu gibi sunulur ve riski kullanıcıya aittir. [Koşullar →](../warnings.md#terms-of-use)</sub>

**▶ Hazır kurulum dosyasını indirin ve neler yaptığını görün → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ Çalışırken izleyin — 35 sn demo, PC'ye bağlı DJI Goggles 3: https://youtu.be/kaMC9F0RkKg**

[![Shramko Goggles Link demosu: USB üzerinden DJI Goggles 3 içindeki Windows masaüstü](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **Durum (v1.4.0):** **DJI Goggles 3** üzerinde canlı olarak çalışmaktadır (1.4.0 kurulum dosyası ile bir cihazda, 01.00.1400 donanım yazılımında doğrulandı) — PC monitörü USB üzerinden gözlüğün içinde 1080p, 50 veya 100 fps olarak (60 sn'lik testte saniyede 99 kare gönderildi; ön planda simülatör açıkken 40-50 kare alındı) ve kafa takibi ile görünür. **DJI Goggles Integra** 1.6.1 sürümünden beri desteklenmektedir (yalnızca görüntü, kafa takibi yok); **Goggles 2** ise **deneyseldir**. Yalnızca **Windows 10/11 64-bit** gerektirir: herhangi bir ekran kartı (NVIDIA, AMD veya Intel donanımsal kodlama yapar, aksi halde işlemci yapar) ve **DJI yazılımı gerektirmez**. İndirme dosyası sürüm adıyla adlandırılmış tek bir dosyadır: `ShramkoGogglesLink-Setup-1.4.0.exe`. Ayrıntılar [docs/STATUS.md](../STATUS.md) dosyasında.

> **🍎 macOS (resmi olmayan port):** Artık bir macOS sürümü de mevcut — Apple'ın donanımsal kodlayıcısını kullanarak Mac ekranınızı ~100 fps / 1080p ve kafa takibi ile DJI Goggles 3'e yansıtın. Kurulum ve kullanım **[mac/README.md](../../mac-app/README.md)** dosyasında yer almaktadır. Apple Silicon (M1 Pro), macOS 15+, Goggles 3 donanım yazılımı 01.00.1600 üzerinde test edildi.

---

## Yanıtladığı sorular

- **DJI Goggles 3'ü PC monitörü olarak nasıl kullanırım?** Gözlüğü USB kablosuyla PC'nize bağlayın ve Shramko Goggles Link'i çalıştırın. Gözlüğü bir USB ekranına dönüştürür ve Windows ekranınızı içine aktarır — HDMI yok, yakalama kartı yok.
- **DJI Goggles 3 içinde FPV simülatörü uçurabilir miyim?** Evet. Simülatörünüzü (Liftoff, VelociDrone, ücretsiz [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) simülatörümüz veya ekrandaki herhangi bir şey) çalıştırın; gözlüğün kafa takibi simülatöre aktarılırken görüntü gözlükte görünür.
- **USB üzerinden kafa takipli DJI Goggles 3 PC ekranı — bu mümkün mü?** Evet, bu aracın bugün yaptığı şey tam olarak budur: 1080p, ~100 fps, opentrack'e iletilen 100 Hz kafa takibi.
- **Gözlükte bir yakalama kartına veya HDMI girişine ihtiyacım var mı?** Hayır. DJI Goggles 3'te HDMI girişi yoktur; bu araç donanımsal olarak kodlanmış H.264 görüntüyü doğrudan USB kablosu üzerinden aktarır.
- **DJI Goggles 3'ten bir PC oyununa veya simülatöre kafa takibi alabilir miyim?** Evet — gözlüğün yönelimi (yaw/pitch/roll, 100 Hz) opentrack'e (UDP 4242) gönderilir, böylece etrafınıza bakabilirsiniz.
- **Çalıştırmak için neye ihtiyacım var?** Windows 10/11 64-bit ve USB-C kablosuyla bağlı DJI Goggles 3. Başka hiçbir şeye gerek yok: DJI Assistant 2 gerekmez, belirli bir ekran kartı gerekmez. Program ilk çalıştırmada Windows USB sürücüsünü kendi kendine kurar (tek bir Windows onayı).
- **DJI Goggles Integra veya Goggles 2 ile çalışır mı?** Integra: evet, 1.6.1 sürümünden beri desteklenmektedir (yalnızca görüntü, kafa takibi yok). Önce gözlükte *More > DJI Virtual Flight* ekranını açın; ayrıca DJI Assistant 2 ile gelen DJI USB sürücüsü gerekir. Goggles 2: yalnızca deneysel. Aşağıdaki Gereksinimler tablosuna bakın.
- **PC'm DJI Goggles 3'ü USB'de neden hiç görmüyor?** Genellikle gözlük uyku modundadır, kapalıdır veya kablo takılmadan **önce** açılmıştır — aşağıdaki [Pencere "Waiting for the goggles" diyor](#pencere-waiting-for-the-goggles-diyor) bölümüne bakın.

## Ne yapar

DJI gözlüklerinde HDMI girişi yoktur, bu yüzden normalde içlerinde bir bilgisayar monitörünü gösteremezsiniz. Shramko Goggles Link gözlüğü **PC'niz için bir USB ekranına** dönüştürür: ekranı yakalar, NVIDIA GPU'nuzda (NVENC) H.264 olarak kodlar, USB kablosu üzerinden gözlüğe gönderir ve oradaki donanım çözücüsü görüntüyü lenslere yansıtır. Sonuç içinde simülatör uçurabilecek kadar iyidir: 1080p, ~100 fps, düşük gecikme ve PC'ye geri gönderilen kafa takibi.

- **Tek başlatıcı, manuel adım yok.** USB üzerinden gözlük modelini algılar ve sizin için doğru yolu çalıştırır.
- **DJI Goggles 3 (canlı doğrulandı):** USB-hata ayıklama (ADB) root üzerinden gözlük içinde bir alıcı çalışır; bir Windows göndericisi (`eyepiece-pc`) NVENC H.264 ve Eyepiece protokolünü aktarır. Root ve enjekte edilen işlem gözlük kapatılana kadar sürer; program durduğunda SELinux yeniden enforcing moduna alınır (veya kurtarma adımlarını yazdırır); `/vendor/natartos/` ve `/data/local/tmp/` içindeki dosyalar `--uninstall` çalıştırılana kadar kalır. `/system` dizinine asla yazmaz.
- **DJI Goggles Integra (1.6.1'den beri destekleniyor) ve Goggles 2 (deneysel):** Gözlüğün yerleşik *DJI Virtual Flight* ekranı üzerinden çalışır (gözlükte değişiklik yapılmaz); kafa takibi yoktur.
- **Kafa takibi:** Gözlüğün yönelimi (100 Hz) opentrack'e (UDP 4242) iletilir, böylece simülatörde etrafınıza bakabilirsiniz.
- **FPV simülatörümüzün tamamlayıcısı** — [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) simülatörünü gözlüğünüzde uçurun.

## Gereksinimler

| Gereksinim | Zorunlu | Notlar |
|---|---|---|
| Windows 10/11, 64-bit | Evet | |
| Ekran kartı | Herhangi biri | sırayla denenir: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), ardından işlemci (`libx264`, 60 fps). Canlı test edilenler: NVIDIA ve yalnızca işlemci; AMD ve Intel henüz gerçek donanımda denenmedi |
| DJI Assistant 2 | Hayır | eski sürücüsüyle (`libusb0_dji`), yeni sürücüsüyle (`libusb0_device`, Ağustos 2023 sonrası Assistant) ve onsuz da çalışır: onsuz olduğunda ilk çalıştırmada Windows'un kendi WinUSB sürücüsü gözlüğe bağlanır. Başlatmadan önce kapatın: gözlüğü kendine ayırır. 1.7.0'dan sonraki sürümde program, o açıkken gözlüğe dokunmaz: kapatmadan önce sorar ve açık kalan bir Assistant penceresini asla zorla kapatmaz. **1.7.0 ve önceki sürümler onu zorla kapatır: Assistant gözlüğün yazılımını güncellerken bu sürümleri asla başlatmayın** |
| **DJI Goggles 3** | **Doğrulandı** | bugün canlı olarak çalıştığı test edilen tek gözlük |
| DJI Goggles Integra | Destekleniyor (1.6.1) | yalnızca görüntü, kafa takibi yok; önce gözlükte *More > DJI Virtual Flight* ekranını açın |
| DJI Goggles 2 | Deneysel | aynı yol, tarafımızca doğrulanmadı |
| Android NDK r26+ | Yalnızca derleme | yalnızca gözlük içi alıcıyı kaynak koddan derlerseniz gerekir (bkz. Hızlı başlangıç) |

## Pencere "Waiting for the goggles" diyor

Bu durumda Windows gözlüğü USB üzerinde hiç görmüyordur ve PC tarafından hiçbir program bunu değiştiremez. 12 saniye sonra pencere ne gördüğünü (gözlük olmayan bir DJI cihazı, Windows'un tanımlayamadığı bir cihaz, bu gözlüğün daha önce bu PC'de çalışıp çalışmadığı) ve ne yapılması gerektiğini söyler. Gerçek DJI Goggles 3'te bulduğumuz nedenler, en sık olandan başlayarak:

| Ne oldu | PC ne görüyor | Ne yapmalı |
|---|---|---|
| Gözlük uyku modunda veya kapalı. Kendi haline bırakıldığında uyku moduna geçer ve 10 dakika uyuduktan sonra kapanır | hiçbir şey | gözlüğü takın; ekran karanlık kalırsa açın: güç düğmesine bir kez basın, ardından tekrar basıp 2 saniye basılı tutun |
| Gözlük, kablo takılmadan **önce** açılmış. USB-C portu bu durumda bir telefon için tasarlanan modda kalır | gözlük açık ve kablo sağlam olmasına rağmen hiçbir şey | kablo bağlıyken gözlüğü kapatıp tekrar açın |
| Gözlük kapalı ancak PC'den şarj oluyor | gözlük listelenir ancak hiçbir yanıt vermez | gözlüğü açın; pencere kendiliğinden devam edecektir |
| Yalnızca şarj kablosu, USB hub veya gevşek fiş | hiçbir şey veya "Bilinmeyen USB Aygıtı" | gözlüğün kutusundan çıkan USB-C kablosu, doğrudan PC üzerindeki bir port |

İşlemleri belirli bir sırayla başlatmanız gerekmez: pencere bekler ve gözlük göründüğünde kendiliğinden devam eder. Kablo çekildikten veya gözlük yeniden başlatıldıktan sonra da görüntüyü kendiliğinden geri getirir. Bu mesajları herhangi bir donanım olmadan okuyabilirsiniz: `python scripts/simulate_waiting.py`.
