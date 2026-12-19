Aus dem englischen README im Commit `818a319` übersetzt; bei Abweichungen gilt das englische README. [Englisches README](../../README.md).

# Shramko Goggles Link

> Shramko Goggles Link ist ein unabhängiges, inoffizielles Projekt mit Open-Source. Es wird nicht von DJI (SZ DJI Technology Co., Ltd.) oder einer ihrer verbundenen Unternehmen erstellt, gebilligt, gesponsert oder unterstützt. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra und DJI Goggles N3 sind Warenzeichen ihres Eigentümers; sie werden hier nur genannt, um anzugeben, mit welchen Brillen dieses Werkzeug funktioniert.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Symbol von Shramko Goggles Link: eine Brille mit einem PC-Bildschirm im Visier und einem USB-Kabel" width="96" align="right">

**Spiegeln Sie Ihren PC-Bildschirm in DJI Goggles 3 oder DJI Goggles Integra über das USB-Kabel — fliegen Sie jeden FPV-Simulator in Ihrer Brille, mit Head-Tracking auf den Goggles 3. Kostenlos und Open Source.** Kein HDMI-Eingang, keine Capture-Card: ein Launcher verwandelt Ihren Monitor in ein USB-Display für die Brille und überträgt es in 1080p mit bis zu 100 Bildern pro Sekunde.

Übersetzungen des Benutzerteils: [Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md) · [Italiano](README.it.md) · [Español](README.es.md) · [简体中文](README.zh-Hans.md) · [Magyar](README.hu.md) · [Polski](README.pl.md).

**Sprechen Sie mit uns auf [Discord](https://discord.gg/rRDyyAXRv5):** stellen Sie Fragen, zeigen Sie Ihre Flüge, lernen Sie die anderen Piloten kennen.

**Läuft auf DJI Goggles 3 und DJI Goggles Integra.** Viele Piloten nutzen es auf den Goggles 3 (Firmware 01.00.1300, 1400 und 1600); auf der Integra wurde es von uns und von Canaill51 betrieben (Firmware 01.09.00.00). Kostenlos und Open Source.

Auf den Goggles 3 nutzt das Programm den eigenen Service-Modus der Brille und legt einen kleinen Empfänger auf ihnen ab; wenn Sie es schließen, kehren die Brille und der Bildschirm von selbst zum DJI-Bildschirm zurück. Auf der Integra nutzt es den eigenen DJI-Virtual-Flight-Bildschirm der Brille und installiert nichts auf ihnen. [Wie es funktioniert und was Sie wissen sollten →](../warnings.md)

<sub>Nutzung bedeutet Zustimmung zu den Nutzungsbedingungen: kostenlose Open-Source-Software (AGPL-3.0), bereitgestellt „wie besehen“, Nutzung auf eigenes Risiko. [Bedingungen →](../warnings.md#terms-of-use)</sub>

**▶ Laden Sie den fertigen Installer herunter und sehen Sie, alles, was er tut → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ Sehen Sie, wie es funktioniert — 35-s-Demo, DJI Goggles 3 an einem PC angeschlossen: https://youtu.be/kaMC9F0RkKg**

[![Demo von Shramko Goggles Link: der Windows-Desktop in DJI Goggles 3 über USB](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **Stand (v1.7.1; die Hinweise sind in [docs/releases/1.7.1.md](../releases/1.7.1.md); 1.7.0: [docs/releases/1.7.0.md](../releases/1.7.0.md); 1.6.9: [docs/releases/1.6.9.md](../releases/1.6.9.md); 1.6.8: [docs/releases/1.6.8.md](../releases/1.6.8.md); 1.6.7: [docs/releases/1.6.7.md](../releases/1.6.7.md); 1.6.6: [docs/releases/1.6.6.md](../releases/1.6.6.md); 1.6.5: [docs/releases/1.6.5.md](../releases/1.6.5.md); 1.6.4: [docs/releases/1.6.4.md](../releases/1.6.4.md); 1.6.3: [docs/releases/1.6.3.md](../releases/1.6.3.md); 1.6.2: [docs/releases/1.6.2.md](../releases/1.6.2.md)):** läuft live auf **DJI Goggles 3** und auf **DJI Goggles Integra**. Die letzte vollständige Live-Prüfung eines gebauten Installers auf den Goggles 3 ist die von 1.6.0 (ein Gerät, Firmware 01.00.1400, 2026-12-05: von Null nach einem Power-Cycle war das Fenster in 3,8 s bereit, von Start bis Bild vergingen 29 s, Stop 4,3 s; eine Serie in einem Power-Cycle und zwei fünfminütige Sitzungen endeten damit, dass die Brille in ihren eigenen Zustand zurückkehrte; Details in [docs/releases/1.6.0.md](../releases/1.6.0.md) und [docs/STATUS.md](../STATUS.md)); ein 1.6.1-Kandidat wurde auf denselben Goggles 3 betrieben und bestand die Prüfungen des Programmfensters. Integra: der gebaute Installer zeigte auf unserer eigenen Integra ein Bild mit 54-77 fps, und Canaill51 betrieb die veröffentlichte 1.6.5 auf seiner (Firmware 01.09.00.00), daher wird sie unterstützt und nicht mehr als experimentell bezeichnet. **Goggles 2** bleiben **experimentell**: das Fenster startet sie nur vom Goggles-Bildschirm aus, nachdem ein Risiko-Kästchen angekreuzt wurde, und wir haben sie selbst nicht geprüft (siehe [unten](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). Der PC-Bildschirm wird über USB in der Brille angezeigt, 1080p, 50 oder 100 fps (99 gesendet pro Sekunde in einem 60-s-Lauf mit 1.4.0; 40-50 empfangen mit einem Simulator davor); auf den Goggles 3 mit Head-Tracking, auf der Integra ohne. Erfordert **Windows 10/11 64-Bit**. Für die Goggles 3 ist **keine DJI-Software** erforderlich; Integra und Goggles 2 benötigen den USB-Treiber von DJI, der mit DJI Assistant 2 geliefert wird. AMD- und Intel-Grafik wurde von uns nicht geprüft. Der Download ist eine Datei mit ihrer Version im Namen, `ShramkoGogglesLink-Setup-<version>.exe`.

> **🍎 macOS (inoffizieller Port):** spiegeln Sie Ihren Mac-Bildschirm in DJI Goggles 3 mit dem Hardware-Encoder von Apple, mit etwa 100 fps / 1080p und Head-Tracking. Ein Beta-Paket, 1.6.5, ist auf der [Download-Seite](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/): geprüft auf Brillen von jonkers71 auf einem Mac mit Apple-Chip, nicht geprüft auf einem Intel-Mac. Einrichtung und Nutzung sind in **[mac/README.md](../../mac-app/README.md)**. Sie haben einen Mac und möchten helfen? [#263](https://github.com/AndriiShramko/shramko-goggles-link/issues/263) dauert zehn Minuten und braucht keinen Code; weitere Aufgaben sind in [CONTRIBUTING](../../CONTRIBUTING.md). Der Port selbst wurde auf Apple Silicon (M1 Pro), macOS 15+, Goggles 3 Firmware 01.00.1600 geprüft.

> **🐧 Linux (experimentell):** ein Launcher, den Sie aus dem Quellcode starten, nur für DJI Goggles 3: X11 und Wayland mit `--capture pipewire`. Wir haben ihn selbst nicht auf Brillen betrieben. Starten Sie hier: **[linux/README.md](../../core/README.md)**.

---

## Fragen, die das beantwortet

- **Wie nutze ich meine DJI Goggles 3 als PC-Monitor?** Schließen Sie die Brille mit dem USB-Kabel an Ihren PC an und starten Sie Shramko Goggles Link. Es macht die Brille zu einem USB-Display und überträgt Ihren Windows-Bildschirm in sie — kein HDMI, keine Capture-Card.
- **Kann ich einen FPV-Simulator in DJI Goggles 3 fliegen?** Ja. Starten Sie Ihren Simulator (Liftoff, VelociDrone, unseren kostenlosen [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) oder alles, was auf dem Bildschirm ist), und er erscheint in der Brille, wobei das Head-Tracking der Brille in den Simulator eingespeist wird.
- **PC-Bildschirm in DJI Goggles 3 über USB mit Head-Tracking — ist das möglich?** Ja, genau das macht dieses Werkzeug heute: 1080p, ~100 fps, 100-Hz-Head-Tracking, an opentrack weitergeleitet.
- **Benötige ich eine Capture-Card oder einen HDMI-Anschluss an der Brille?** Nein. DJI Goggles 3 haben keinen HDMI-Eingang; dies überträgt hardwarecodiertes H.264 direkt über das USB-Kabel.
- **Kann ich das Head-Tracking aus DJI Goggles 3 in ein PC-Spiel oder einen Simulator holen?** Ja — die Position der Brille (yaw/pitch/roll, 100 Hz) wird an opentrack (UDP 4242) gesendet, damit Sie sich umsehen können.
- **Was brauche ich, um es zu betreiben?** Windows 10/11 64-Bit und DJI Goggles 3 an einem USB-C-Kabel (für eine Integra siehe [unten](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). Sonst nichts: kein DJI Assistant 2, keine bestimmte Grafikkarte. Das Programm richtet den Windows-USB-Treiber beim ersten Start selbst ein (eine Windows-Bestätigung).
- **Läuft es mit DJI Goggles Integra oder Goggles 2?** Integra: ja, seit 1.6.1 wird sie unterstützt; wir haben sie auf unserer eigenen Integra betrieben (öffnen Sie zuerst auf der Brille *More > DJI Virtual Flight*; auf der Integra gibt es kein Head-Tracking). Wenn der erste Start nichts anzeigt, drücken Sie Stop und dann erneut Start; 1.6.1 sollte das seltener machen, aber das ist noch nicht bewiesen. Goggles 2: nur als Experiment (das Fenster startet sie vom Goggles-Bildschirm aus nach einem Risiko-Kästchen), wir haben sie selbst nicht geprüft; siehe [unten](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161). Der N3 wird nicht unterstützt. Besitzer können der Forschung mit den experimentellen Werkzeugen helfen (standardmäßig aus).
- **Läuft es auf einem Mac oder unter Linux?** Nur mit DJI Goggles 3. Mac: ein Beta-Paket, [mac/README.md](../../mac-app/README.md). Linux: ein experimenteller Launcher aus dem Quellcode, [linux/README.md](../../core/README.md).
- **Warum sieht mein PC die DJI Goggles 3 über USB überhaupt nicht?** Meistens schläft die Brille, ist ausgeschaltet oder wurde vor dem Einstecken des Kabels eingeschaltet — siehe [Das Fenster sagt „Waiting for the goggles“](../../README.md#the-window-says-waiting-for-the-goggles) unten.

## Was es tut

DJI-Brillen haben keinen HDMI-Eingang, daher können Sie normalerweise keinen Computer-Monitor in ihnen anzeigen. Shramko Goggles Link macht die Brille zu einem **USB-Display für Ihren PC**: Es erfasst den Bildschirm, codiert ihn auf Ihrer NVIDIA-GPU (NVENC) zu H.264, sendet ihn über das USB-Kabel in die Brille, wo ein Hardware-Decoder ihn auf die Linsen legt. Das Ergebnis ist gut genug, um einen Simulator zu fliegen: 1080p mit 50 oder 100 Bildern pro Sekunde, wobei das Head-Tracking der Brille an den PC zurückgesendet wird. Die von uns gemessene Verzögerung und was jede Zahl bedeutet, steht in [docs/STATUS.md](../STATUS.md).

- **Ein Launcher, keine manuellen Schritte.** Es erkennt das Brillenmodell über USB und führt den richtigen Pfad für Sie aus.
- **DJI Goggles 3 (live geprüft):** in der Brille läuft über USB-debug (ADB) root ein Empfänger; ein Windows-Sender (`eyepiece-pc`) überträgt NVENC H.264 und das Eyepiece-Protokoll. Der root und der injizierte Prozess halten an, bis die Brille ausgeschaltet wird; SELinux wird beim Stoppen des Programms wieder auf enforcing gesetzt (oder es gibt die Wiederherstellungsschritte aus); Dateien in `/vendor/natartos/` und `/data/local/tmp/` bleiben bis `--uninstall`. Es schreibt nie in `/system`.
- **DJI Goggles Integra (seit 1.6.1 unterstützt) und Goggles 2 (experimentell):** über den eingebauten *DJI-Virtual-Flight*-Bildschirm der Brille; kein Head-Tracking. Integra wurde auf echten Brillen mit dem gebauten Installer betrieben; Goggles 2 nur von einem Contributors auf früherem Code.
- **Head-Tracking:** die Ausrichtung der Brille (100 Hz) wird an opentrack (UDP 4242) weitergeleitet, damit Sie sich in einem Simulator umsehen können.
- **Begleiter zu unserem FPV-Simulator** — fliegen Sie [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) in Ihrer Brille.

## Anforderungen

| Anforderung | Erforderlich | Hinweise |
|---|---|---|
| Windows 10/11, 64-Bit | Ja | für den Installer. Mac: Beta-Paket, siehe [mac/README.md](../../mac-app/README.md). Linux: experimentell, aus dem Quellcode, siehe [linux/README.md](../../core/README.md). Beides nur für Goggles 3 |
| Grafikkarte | Jede | in dieser Reihenfolge probiert: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), dann der Prozessor (`libx264`, 60 fps). Live geprüft: NVIDIA und nur Prozessor; AMD und Intel noch nicht auf echter Hardware probiert. Integra und Goggles 2 funktionieren nur mit NVIDIA oder AMD |
| DJI Assistant 2 | Nein | nur für Goggles 3 (Integra und Goggles 2 benötigen den USB-Treiber, der mit ihm kommt): funktioniert mit seinem alten Treiber (`libusb0_dji`), seinem neuen (`libusb0_device`, Assistant ab August 2023) und ohne ihn: dann wird der eigene WinUSB-Treiber von Windows beim ersten Start an die Brille gebunden. Ein offenes DJI Assistant 2 wird automatisch geschlossen, weil es die Brille für sich behält |
| **DJI Goggles 3** | **Geprüft** | Bild, Head-Tracking, 360-Video |
| DJI Goggles Integra | **Unterstützt** (1.6.1) | auf unserer eigenen Integra mit dem gebauten Installer betrieben; kein Head-Tracking; öffnen Sie zuerst auf der Brille *More > DJI Virtual Flight* |
| DJI Goggles 2 | Experimentell | startet nur vom Goggles-Bildschirm aus nach einem Risiko-Kästchen (oder `--experimental-bridge`); von uns am veröffentlichten Code nicht geprüft; Firmware 01.13.00.00 wurde gesehen, keine Aussage für andere |
| DJI Goggles N3 | Experimentell (ab 1.7.2) | im Fenster nach Zustimmung zur Warnung; Tester der Community hatten auf manchen Firmwares ein Bild, von uns nicht geprüft (wir haben keine N3) |
| Android NDK r26+ | Nur für den Build | nur wenn Sie den Empfänger für die Brille aus dem Quellcode bauen (siehe Quick start) |

## Das Fenster sagt „Waiting for the goggles“

Dann sieht Windows die Brille über USB überhaupt nicht, und kein Programm kann das von der PC-Seite aus ändern. Nach 12 Sekunden sagt das Fenster, was es sieht (ein DJI-Gerät, das keine Brille ist, ein Gerät, das Windows nicht identifizieren konnte, ob diese Brillen auf diesem PC vorher funktioniert haben) und was zu tun ist. Die Ursachen, die wir auf echten DJI Goggles 3 gefunden haben, häufigste zuerst:

| Was passiert ist | Was der PC sieht | Was zu tun ist |
|---|---|---|
| Die Brille schläft oder ist aus. Ohne Bedienung schläft sie ein, und nach 10 Minuten Schlaf schaltet sie sich aus | nichts | setzen Sie sie auf; wenn der Bildschirm dunkel bleibt, schalten Sie sie ein: drücken Sie die Power-Taste einmal, dann erneut und halten Sie sie 2 Sekunden |
| Die Brille wurde **vor** dem Einstecken des Kabels eingeschaltet. Ihr USB-C-Anschluss bleibt dann in dem Modus, der für ein Telefon gedacht ist | nichts, obwohl die Brille an ist und das Kabel in Ordnung ist | schalten Sie die Brille mit angeschlossenem Kabel aus und wieder ein |
| Die Brille ist ausgeschaltet, wird aber vom PC geladen | die Brille wird gelistet, antwortet aber nicht | schalten Sie sie ein; das Fenster macht von selbst weiter |
| Ein Ladekabel, ein Hub, ein loser Stecker | nichts oder „Unknown USB Device“ | das USB-C-Kabel aus der Box der Brille, ein Anschluss am PC selbst |

Sie müssen nichts in einer bestimmten Reihenfolge starten: das Fenster wartet und macht von selbst weiter, wenn die Brille erscheint. Es stellt das Bild auch von selbst wieder her, nachdem das Kabel gezogen wurde oder die Brille neu gestartet wurde. Sie können diese Meldungen ohne Hardware lesen: `python scripts/simulate_waiting.py`.