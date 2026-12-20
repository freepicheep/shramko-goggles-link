Vertaald van de [Engelse README](../../README.md) op commit `ae539e7`; als de versies verschillen, is de Engelse README leidend. Deze vertaling beschrijft versie 1.3.2; de huidige stand staat in de [Engelse README](../../README.md).

# Shramko Goggles Link

> Shramko Goggles Link is een onafhankelijk, onofficieel opensourceproject. Het is niet gemaakt, goedgekeurd, gesponsord of ondersteund door DJI (SZ DJI Technology Co., Ltd.) of een van zijn gelieerde ondernemingen. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra en DJI Goggles N3 zijn handelsmerken van hun eigenaar; ze worden hier alleen gebruikt om aan te geven met welke goggles deze tool werkt.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Pictogram van Shramko Goggles Link: goggles met een pc-scherm in de bril en een USB-kabel" width="96" align="right">

**Toon je pc-scherm via de USB-kabel in DJI Goggles 3 — vlieg met elke FPV-simulator in je goggles, met headtracking. Gratis en open source.** Geen HDMI-ingang of capturekaart nodig: één programma maakt van je monitor een USB-scherm voor de goggles en streamt het beeld in 1080p met ~100 fps.

**Werkt momenteel op DJI Goggles 3.** Piloten gebruiken het op firmware 01.00.1300, 1400 en 1600, en veel piloten maken er gebruik van. Gratis en open source.

Het programma gebruikt de eigen servicemodus van de goggles en plaatst er een kleine ontvanger op. Wanneer je het programma sluit, keren de goggles vanzelf terug naar het DJI-scherm. [Hoe het werkt en wat je moet weten →](../../docs/warnings.md)

<sub>Door het te gebruiken, accepteer je de gebruiksvoorwaarden: gratis opensourcesoftware (AGPL-3.0), geleverd zoals het is en te gebruiken op eigen risico. [Voorwaarden →](../../docs/warnings.md#terms-of-use)</sub>

**▶ Download het kant-en-klare installatieprogramma en bekijk alles wat het doet → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ Bekijk de werking — demo van 35 s met DJI Goggles 3 aangesloten op een pc: https://youtu.be/kaMC9F0RkKg**

[![Demo van Shramko Goggles Link: het Windows-bureaublad via USB in DJI Goggles 3](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **Status (v1.3.2):** de werking is **op echte DJI Goggles 3 bevestigd** — de pc-monitor verschijnt via USB in de goggles met ~100 fps, 1080p en headtracking op 100 Hz. De **DJI Goggles Integra** wordt sinds versie 1.6.1 ondersteund (alleen beeld, geen headtracking); de **Goggles 2** is **experimenteel**. Vereist alleen **Windows 10/11 64-bit**: elke grafische kaart (NVIDIA, AMD of Intel codeert met hardwareversnelling; anders doet de processor het) en **geen DJI-software**. De download is één bestand met de versie in de naam: `ShramkoGogglesLink-Setup-1.3.1.exe`. Meer informatie staat in [docs/STATUS.md](../../docs/STATUS.md).

> **🍎 macOS (onofficiële port):** er is nu ook een macOS-versie. Die toont je Mac-scherm in DJI Goggles 3 met Apple's hardware-encoder, op ~100 fps / 1080p met headtracking. Installatie en gebruik staan in **[mac/README.md](../../mac-app/README.md)**. Getest op Apple Silicon (M1 Pro), macOS 15+ en Goggles 3 met firmware 01.00.1600.

---

## Vragen die dit beantwoordt

- **Hoe gebruik ik mijn DJI Goggles 3 als pc-monitor?** Sluit de goggles met de USB-kabel aan op je pc en start Shramko Goggles Link. Het programma maakt van de goggles een USB-scherm en streamt je Windows-scherm ernaartoe — zonder HDMI of capturekaart.
- **Kan ik een FPV-simulator spelen in DJI Goggles 3?** Ja. Start je simulator (Liftoff, VelociDrone, onze gratis [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) of iets anders op het scherm). Het beeld verschijnt in de goggles en de headtracking van de goggles wordt doorgegeven aan de simulator.
- **Kan ik DJI Goggles 3 via USB als pc-scherm gebruiken, met headtracking?** Ja, dat is precies wat deze tool nu doet: 1080p, ~100 fps en headtracking op 100 Hz, doorgestuurd naar opentrack.
- **Heb ik een capturekaart of een HDMI-poort op de goggles nodig?** Nee. DJI Goggles 3 hebben geen HDMI-ingang; de tool streamt hardwarematig gecodeerde H.264 rechtstreeks via de USB-kabel.
- **Kan ik de headtracking van DJI Goggles 3 gebruiken in een pc-game of simulator?** Ja. De positie van de goggles (yaw/pitch/roll, 100 Hz) wordt naar opentrack (UDP 4242) gestuurd, zodat je kunt rondkijken.
- **Wat heb ik nodig om het programma te gebruiken?** Windows 10/11 64-bit en DJI Goggles 3 met een USB-C-kabel. Verder niets: geen DJI Assistant 2 en geen specifieke grafische kaart. Bij de eerste start stelt het programma zelf het Windows-USB-stuurprogramma in (met één bevestiging in Windows).
- **Werkt het met DJI Goggles Integra of Goggles 2?** Integra: ja, sinds versie 1.6.1 (alleen beeld, geen headtracking). Open eerst *More > DJI Virtual Flight* in de goggles; je hebt ook de USB-driver van DJI nodig, die bij DJI Assistant 2 zit. Goggles 2: alleen experimenteel. Zie de tabel met vereisten hieronder.
- **Waarom ziet mijn pc DJI Goggles 3 helemaal niet via USB?** Meestal staan de goggles in de slaapstand, zijn ze uitgeschakeld of werden ze ingeschakeld voordat de kabel werd aangesloten. Zie [In het venster staat "Waiting for the goggles"](#in-het-venster-staat-waiting-for-the-goggles) hieronder.

## Wat het doet

DJI-goggles hebben geen HDMI-ingang, dus normaal gesproken kun je er geen computerscherm in weergeven. Shramko Goggles Link maakt van de goggles een **USB-scherm voor je pc**: het legt het schermbeeld vast, codeert het als H.264 op je NVIDIA-GPU (NVENC) en stuurt het via de USB-kabel naar de goggles. Daar toont een hardwaredecoder het beeld op de lenzen. Het resultaat is goed genoeg om een simulator te vliegen: 1080p, ~100 fps, lage vertraging en headtracking die naar de pc wordt teruggestuurd.

- **Eén programma, geen handmatige stappen.** Het herkent het model van de goggles via USB en kiest automatisch de juiste route.
- **DJI Goggles 3 (werking op echte hardware bevestigd):** een ontvanger draait in de goggles met roottoegang via USB-debug (ADB); een Windows-zender (`eyepiece-pc`) streamt NVENC H.264 en het Eyepiece-protocol. De roottoegang en het geïnjecteerde proces blijven actief totdat de goggles worden uitgeschakeld; bij het stoppen van het programma wordt SELinux weer op enforcing gezet (of worden de herstelstappen getoond). Bestanden in `/vendor/natartos/` en `/data/local/tmp/` blijven staan tot `--uninstall` wordt uitgevoerd. Er wordt nooit naar `/system` geschreven.
- **DJI Goggles Integra (ondersteund sinds 1.6.1) en Goggles 2 (experimenteel):** via het ingebouwde scherm *DJI Virtual Flight* van de goggles (zonder aanpassingen aan de goggles), geen headtracking.
- **Headtracking:** de oriëntatie van de goggles (100 Hz) wordt doorgestuurd naar opentrack (UDP 4242), zodat je in een simulator kunt rondkijken.
- **Aanvulling op onze FPV-simulator:** vlieg met [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) in je goggles.

## Vereisten

| Vereiste | Nodig | Opmerkingen |
|---|---|---|
| Windows 10/11, 64-bit | Ja | |
| Grafische kaart | Elke | Geprobeerd in deze volgorde: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`) en daarna de processor (`libx264`, 60 fps). Op echte hardware getest: NVIDIA en alleen de processor; AMD en Intel nog niet op echte hardware geprobeerd |
| DJI Assistant 2 | Nee | Werkt met het oude stuurprogramma (`libusb0_dji`), het nieuwe (`libusb0_device`, Assistant vanaf aug 2023) en zonder Assistant: dan wordt bij de eerste start het eigen WinUSB-stuurprogramma van Windows aan de goggles gekoppeld. Sluit het voordat je start: het houdt de verbinding met de goggles bezet. In de versie na 1.7.0 raakt het programma de goggles niet aan zolang het open is: het vraagt eerst voordat het Assistant sluit en sluit een open Assistant-venster nooit geforceerd. **Versies tot en met 1.7.0 sluiten het geforceerd: start ze nooit terwijl Assistant de firmware van de goggles bijwerkt** |
| **DJI Goggles 3** | **Bevestigd** | De enige goggles waarvan de werking momenteel op echte hardware is getest |
| DJI Goggles Integra | Ondersteund (1.6.1) | alleen beeld, geen headtracking; open eerst *More > DJI Virtual Flight* in de goggles |
| DJI Goggles 2 | Experimenteel | dezelfde route, niet door ons gecontroleerd |
| Android NDK r26+ | Alleen voor bouwen | Alleen als je de ontvanger voor de goggles zelf vanuit de broncode bouwt (zie Quick start) |

## In het venster staat "Waiting for the goggles"

Dan ziet Windows de goggles helemaal niet via USB en kan geen enkel programma dat vanaf de pc veranderen. Na 12 seconden laat het venster zien wat het wel ziet (een DJI-apparaat dat geen goggles is, een apparaat dat Windows niet kon identificeren, of deze goggles eerder op deze pc werkten) en wat je moet doen. Dit zijn de oorzaken die we bij echte DJI Goggles 3 hebben gevonden, van meest naar minst voorkomend:

| Wat is er gebeurd? | Wat ziet de pc? | Wat kun je doen? |
|---|---|---|
| De goggles staan in de slaapstand of zijn uitgeschakeld. Als je ze laat liggen, vallen ze in slaap; na 10 minuten slaapstand schakelen ze uit | Niets | Zet ze op. Blijft het scherm donker, schakel ze dan in: druk één keer op de aan-uitknop, druk nogmaals en houd de knop 2 seconden ingedrukt |
| De goggles zijn ingeschakeld **voordat** de kabel werd aangesloten. De USB-C-poort blijft dan in de modus voor een telefoon | Niets, hoewel de goggles aanstaan en de kabel goed is | Schakel de goggles uit en weer in terwijl de kabel aangesloten blijft |
| De goggles zijn uitgeschakeld maar laden op via de pc | De goggles staan in de lijst, maar reageren niet | Schakel ze in; het venster gaat vanzelf verder |
| Een kabel die alleen kan laden, een hub of een losse stekker | Niets of "Unknown USB Device" | Gebruik de USB-C-kabel uit de doos van de goggles en een poort op de pc zelf |

Je hoeft niets in een bepaalde volgorde te starten: het venster wacht en gaat vanzelf verder zodra de goggles verschijnen. Het beeld komt ook vanzelf terug nadat de kabel is losgetrokken of de goggles opnieuw zijn gestart. Je kunt deze meldingen zonder hardware bekijken met `python scripts/simulate_waiting.py`.
