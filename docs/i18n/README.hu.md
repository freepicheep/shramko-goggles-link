> Ez a dokumentum az [angol README](../../README.md) `770a9b7` commitjából készült fordítás; eltérés esetén az angol README az irányadó.

# Shramko Goggles Link

> A Shramko Goggles Link független, nem hivatalos, nyílt forráskódú projekt. Nem a DJI (SZ DJI Technology Co., Ltd.) vagy annak bármely leányvállalata készítette, nem hagyta jóvá, nem szponzorálja és nem támogatja. A DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra és DJI Goggles N3 a tulajdonosuk védjegyei; itt kizárólag annak megjelölésére szerepelnek, hogy ez az eszköz mely szemüvegekkel működik.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Shramko Goggles Link ikon: szemüveg, amelynek lencséjében PC-képernyő látható USB-kábellel" width="96" align="right">

**Tükrözd a PC-d képernyőjét a DJI Goggles 3 szemüvegbe USB-kábelen keresztül — repülj bármilyen FPV szimulátorral a szemüvegedben, fejmozgás-követéssel. Ingyenes és nyílt forráskódú.** Nincs szükség HDMI-bemenetre vagy videó-befogókártyára: egyetlen indítóprogram USB-kijelzővé alakítja a szemüveget, és 1080p felbontásban, ~100 fps-sel továbbítja a képet.

A felhasználói rész egyéb fordításai: [Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md) · [Italiano](README.it.md) · [Español](README.es.md) · [简体中文](README.zh-Hans.md).

**A DJI Goggles 3 szemüvegen már ma működik.** Pilóták használják 01.00.1300, 1400 és 1600 firmware-rel. Ingyenes és nyílt forráskódú.

A program a szemüveg saját szervizmódját használja, és egy kis vevőprogramot helyez el rajta. Amikor bezárod, a szemüveg magától visszatér a DJI képernyőre. [Hogyan működik és mit érdemes tudni →](../../docs/warnings.md)

<sub>A használat a felhasználási feltételek elfogadását jelenti: ingyenes, nyílt forráskódú szoftver (AGPL-3.0), „ahogy van” alapon, saját felelősségre. [Feltételek →](../../docs/warnings.md#terms-of-use)</sub>

**▶ Töltsd le a kész telepítőt és nézd meg, mire képes → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ Nézd meg működés közben — 35 másodperces demó, PC-re kötött DJI Goggles 3: https://youtu.be/kaMC9F0RkKg**

[![Shramko Goggles Link demó: Windows asztal DJI Goggles 3 szemüvegben USB-n keresztül](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **Állapot (v1.7.1; részletes kiadási megjegyzések: [1.7.1](../../docs/releases/1.7.1.md), [1.7.0](../../docs/releases/1.7.0.md), [1.6.9](../../docs/releases/1.6.9.md), [1.6.8](../../docs/releases/1.6.8.md), [1.6.7](../../docs/releases/1.6.7.md), [1.6.6](../../docs/releases/1.6.6.md), [1.6.5](../../docs/releases/1.6.5.md), [1.6.4](../../docs/releases/1.6.4.md), [1.6.3](../../docs/releases/1.6.3.md), [1.6.2](../../docs/releases/1.6.2.md)):** élesben működik **DJI Goggles 3** és **DJI Goggles Integra** szemüvegeken. A lefordított telepítő legutóbbi teljes éles ellenőrzése Goggles 3-on az 1.6.0-s volt (egy eszközön, 01.00.1400 firmware-rel, 2026-12-05: áramtalanítás utáni indulástól az ablak 3,8 mp alatt állt készen, az Indítás gombtól a képig 29 mp, a Leállítás 4,3 mp volt; egy áramciklus alatti sorozat és két 5 perces munkamenet után a szemüveg visszatért saját gyári állapotába; részletek: [docs/releases/1.6.0.md](../../docs/releases/1.6.0.md) és [docs/STATUS.md](../../docs/STATUS.md)); egy 1.6.1 jelölt is lefutott ugyanazon a Goggles 3-on és átment a programablak ellenőrzésein. **Integra:** a kész telepítő 54–77 fps-sel jelenített meg képet a saját Integránkon, ezért támogatottnak számít és már nem kísérleti. A **Goggles 2** továbbra is **kísérleti**: az ablak csak a Szemüveg képernyőről, a kockázati jelölőnégyzet bepipálása után indítja el, és saját eszközön még nem ellenőriztük (lásd [alább](#goggles-integra-és-goggles-2-új-az-150-ben-az-integra-támogatott-az-161-óta)). A PC monitora USB-n jelenik meg a szemüvegben, 1080p, 50 vagy 100 fps-sel (60 mp-es futáson 1.4.0-val 99 kép/mp elküldve; előtérben futó szimulátorral 40–50 fogadva); Goggles 3-on fejmozgás-követéssel, Integrán anélkül. Csak **64 bites Windows 10/11** kell hozzá, a Goggles 3-hoz **nem kell DJI szoftver**, az Integrához és a Goggles 2-höz viszont kell a DJI USB-illesztőprogramja, amely a DJI Assistant 2-vel települ; AMD és Intel videókártyát a szerzők még nem ellenőriztek élesben. A letöltés egyetlen, verziószámmal ellátott fájl: `ShramkoGogglesLink-Setup-<verzió>.exe`.

> **🍎 macOS (nem hivatalos port):** már macOS-változat is elérhető — tükrözd a Mac képernyőjét DJI Goggles 3-ba az Apple hardveres enkóderével, ~100 fps / 1080p felbontásban, fejmozgás-követéssel. Telepítés és használat: **[mac/README.md](../../mac-app/README.md)**. Apple Silicon (M1 Pro), macOS 15+, Goggles 3 01.00.1600 firmware-rel tesztelve.

---

> **Közösségi csapat:** a macOS, Linux, Goggles 2 és N3 változatokat a közösség tagjai építik (az Integra 1.6.1 óta támogatott; a Mac, Linux, N3 és Goggles 2 ellenőrzés után válik hivatalossá) — részletek a [CONTRIBUTING.md](../../CONTRIBUTING.md) fájlban.
>
> **🤝 Segíts a saját AI ügynököddel — programozói tudás nélkül is.** Minden nyitott feladatnál látható a szintje: [$20-os chat csomag](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+20%24-chat%22) (kutatás, teszt a saját szemüvegeden, fordítások), [kódoló ügynök ~$100](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-100%22), [csúcs csomag](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-200%22), [profi](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+pro%22). Minden közreműködő neve szerepel a listán. Kezdd itt: **[útmutató](https://github.com/AndriiShramko/shramko-goggles-link/discussions/55)** és [CONTRIBUTING.md](../../CONTRIBUTING.md#start-here-contribute-with-your-ai-agent).

> **🆕 Új testvérprojekt — analóg FPV a DJI Goggles 3-ban.** Sok pilóta kérdezte, meg tudja-e jeleníteni a szemüveg a sima **analóg 5,8 GHz FPV** képet is. Pont erre indult egy párhuzamos, **szoftver-központú** kutatási projekt: **[Shramko Analog FPV Link](https://github.com/AndriiShramko/shramko-analog-fpv-link)**. Korai kutatási fázisban jár és őszintén leírja, mi lehetséges és mi nem — [olvasd el előbb a megvalósíthatósági elemzést](https://github.com/AndriiShramko/shramko-analog-fpv-link/blob/main/docs/FEASIBILITY.md), majd segíts továbbvinni.

## Kérdések, amelyekre választ ad

- **Hogyan használhatom a DJI Goggles 3 szemüvegemet PC-monitorként?** Csatlakoztasd a szemüveget USB-kábellel a PC-hez, és indítsd el a Shramko Goggles Link programot. USB-kijelzőt csinál a szemüvegből, és ráküldi a Windows képernyőjét — HDMI és befogókártya nélkül.
- **Repülhetek FPV szimulátorral DJI Goggles 3-ban?** Igen. Indítsd el a szimulátorodat (Liftoff, VelociDrone, a saját ingyenes [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) szimulátorunk, vagy bármi a képernyőn), és megjelenik a szemüvegben, a szemüveg fejmozgás-követésével együtt.
- **DJI Goggles 3 PC-kijelző USB-n, fejmozgás-követéssel — tényleg lehetséges?** Igen, pontosan ezt csinálja ma ez az eszköz: 1080p, ~100 fps, 100 Hz-es fejmozgás-követés az opentrack felé.
- **Kell videó-befogókártya vagy HDMI-port a szemüvegre?** Nem. A DJI Goggles 3-on nincs HDMI-bemenet; a program hardveresen tömörített H.264 videót küld közvetlenül az USB-kábelen.
- **Átvihető a DJI Goggles 3 fejmozgás-követése PC-s játékba vagy szimulátorba?** Igen — a szemüveg tájolása (yaw/pitch/roll, 100 Hz) az opentrack programba megy (UDP 4242), így körülnézhetsz.
- **Mi kell a futtatásához?** 64 bites Windows 10/11 és USB-C kábellel csatlakoztatott DJI Goggles 3. Semmi más: nem kell DJI Assistant 2 és nem kell meghatározott videókártya. A program első indításkor magától beállítja a Windows USB-drivert (egyetlen Windows jóváhagyással).
- **Működik DJI Goggles Integrával vagy Goggles 2-vel?** **Integra:** igen, 1.6.1 óta támogatott; saját Integrán futtattuk (nyisd meg előbb a szemüvegen a *More > DJI Virtual Flight* menüt; Integrán nincs fejmozgás-követés). Ha az első Indítás nem ad képet, nyomj Leállítást és indítsd el újra; az 1.6.1-nek ritkábbá kellene tennie ezt, de ez még nincs bizonyítva. **Goggles 2:** csak kísérletként (az ablak a Szemüveg képernyőről, a kockázati jelölőnégyzet bepipálása után indítja), saját eszközön még nem ellenőriztük; lásd [alább](#goggles-integra-és-goggles-2-új-az-150-ben-az-integra-támogatott-az-161-óta). Az **N3** nem támogatott.
- **Miért nem látja egyáltalán a PC a DJI Goggles 3-at USB-n?** Általában a szemüveg alszik, ki van kapcsolva, vagy a kábel bedugása **előtt** lett bekapcsolva — lásd alább: [Az ablak azt írja: „Waiting for the goggles”](#az-ablak-azt-írja-waiting-for-the-goggles).

## Mit csinál a program

A DJI szemüvegeken nincs HDMI-bemenet, ezért alapból nem jeleníthető meg bennük számítógép-monitor. A Shramko Goggles Link **USB-kijelzővé** alakítja a szemüveget: rögzíti a képernyőt, H.264-be kódolja a videókártyán, átküldi az USB-kábelen a szemüvegbe, ahol a hardveres dekóder megjeleníti a lencséken. Az eredmény alkalmas szimulátoros repülésre: 1080p, 50 vagy 100 kép/mp, visszaküldött fejmozgás-követéssel. A mért késleltetési adatok a [docs/STATUS.md](../../docs/STATUS.md) fájlban találhatók.

- **Egyetlen indító, kézi lépések nélkül.** USB-n felismeri a szemüveg típusát, és a megfelelő utat indítja el.
- **DJI Goggles 3 (élesben ellenőrizve):** a szemüvegben USB-hibakereséses (ADB) rooton keresztül fut egy kis vevő; a Windows-os küldő (`eyepiece-pc`) H.264 videót és Eyepiece protokollt küld. A root és a betöltött folyamat a szemüveg kikapcsolásáig tart; leállításkor a SELinux visszaáll enforcing módba (vagy a program kiírja a helyreállítási lépéseket); a `/vendor/natartos/` és `/data/local/tmp/` mappák fájljai az `--uninstall` futtatásáig maradnak ott. A `/system` partícióra soha nem ír.
- **DJI Goggles Integra (támogatott 1.6.1 óta) és Goggles 2 (kísérleti):** a szemüveg beépített *DJI Virtual Flight* képernyőjén keresztül működik; nincs fejmozgás-követés. Az Integrát kész telepítővel, valódi szemüvegen futtattuk; Goggles 2-t eddig csak egy közreműködő futtatott korábbi kódon.
- **Fejmozgás-követés:** a szemüveg tájolása (100 Hz) az opentrack felé továbbítódik (UDP 4242), így a szimulátorban körülnézhetsz.
- **A saját FPV szimulátorunk társa** — repülj a [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) szimulátorral a szemüvegedben.

## A programablak (új az 1.6.0-ban)

Dupla kattintásra megnyílik a program ablaka. A Kezdőlap csak azt mutatja, amit épp használni tudsz. Képernyők: Kezdőlap, Szemüveg (eszközök USB-név szerint), 360° videó (*DeoVR 360* gomb), Hiba jelentése (elküldés előtt pontos előnézet), Szimulátor, Közösség, Névjegy.

- **Integra (támogatott) és Goggles 2 (kísérleti):** az ablak megnevezi őket, és jelzi, hogy nyisd meg a szemüvegen a *More > DJI Virtual Flight* menüt. 1.6.1 óta az Integra bármelyik Indítás gombbal indul, és csak a Goggles 2 kéri előbb a kockázati jelölőnégyzetet a Szemüveg képernyőn. Ezeknél nincs szervizmód és nincs ADB.
- **Új verzió értesítés:** egy sor a Kezdőlapon, kizárólag ha van újabb verzió. Napi egyszeri GitHub-lekérdezés; semmi nem megy ki rólad vagy a szemüvegedről.
- **Saját oldalainkra mutató linkek:** kampányjelölést (`utm_source=shramko_goggles_link`, képernyő, gomb, verzió) tartalmaznak a statisztikához. Semmi más nem kerül elküldésre, és kattintás nélkül semmi.

## 360° videó weboldalról (új az 1.5.0-ban)

A `--web360` (vagy az ablak 360° videó lapja) megnyit egy 360°-os videóoldalt a program saját böngészőjében a szemüvegbe közvetített monitoron. A fejed elfordításával az oldal lejátszója is fordul.

- **Indítás:** `--web360` (DeoVR), `--web360=youtube` vagy `--web360=<cím>`. Chrome vagy Edge szükséges a PC-n; a program külön böngészőprofilt használ (nem a tiédet). Böngésző nélkül az indítás elutasításra kerül és semmi nem indul el.
- **Te indítod el a lejátszást.** A reklámok és süti-kérdések az oldalhoz tartoznak: a program megvárja a reklám végét, majd jelzi, mikor aktív újra a fejmozgás-követés. A DeoVR csak teljes képernyőn forog a fejjel (nyomj `B`-t a böngészőben).
- **Billentyűk a böngészőablakban:** `Z` szűkebb látószög, `X` szélesebb, `G` 1:1, `R` középre igazítás, `B` teljes képernyő, `P` nyers fejmozgás vagy előrejelzés. Az ablak bezárása befejezi a módot.
- **Késleltetés:** a fejfordítástól a képig tartó késleltetés becslés — kamerával még nem mérték, és érezhető. A PC-n mért és a nem mérhető részek a [docs/STATUS.md](../../docs/STATUS.md) fájlban és a [kiadási megjegyzésekben](../../docs/releases/1.5.0.md) találhatók. A fejmozgás-előrejelzés alapból be van kapcsolva; a böngészőben a `P` billentyűvel kapcsolható. Ha könnyen leszel rosszul mozgástól, jobb, ha még nem próbálod ki ezt a módot.
- **Mi van megerősítve:** a saját Goggles 3 szemüvegen a **DeoVR** megerősítve működik (három futáson beállította az 1920×1080 60 Hz módot, majd visszaállította, a fejmozgás-követés elindult és másodpercenként 100 adat érkezett; egy további futáson az ablak bezárása tisztán lezárta a munkamenetet). **A YouTube kísérleti.** Ezeknél a futásoknál senki nem viselte a szemüveget: a lencsén látható kép és a fejmozgással forduló nézet még nincs megerősítve, és a kiadás éles sorozatában kamerával sem ellenőrizték. Ami nem szerepel a [docs/STATUS.md](../../docs/STATUS.md) fájlban, az még nincs megerősítve a szemüvegen.

## Hiba jelentése a programból (új az 1.5.0-ban)

Hiba után, problémás futás után, az `R` gomb megnyomásakor vagy a *Hiba jelentése* gombbal a program megmutatja, mi kerülne a riportba. Semmi nem megy el, amíg nem láttad az előnézetet és nem küldöd el. A felhasználónév, számítógépnév, saját mappa neve, webcímek, e-mail címek, Wi-Fi nevek és sorozatszámok maszkolásra kerülnek az előnézet elkészítése előtt; képernyőkép nem készül.

<a id="goggles-integra-és-goggles-2-új-az-150-ben-az-integra-támogatott-az-161-óta"></a>

## Goggles Integra és Goggles 2 (új az 1.5.0-ban, az Integra támogatott az 1.6.1 óta)

Az `--experimental-bridge` (vagy az ablakban az Indítás Integránál, illetve a Szemüveg képernyő kockázati jelölőnégyzettel Goggles 2-nél) a szemüveg saját *More > DJI Virtual Flight* képernyőjére küldi a PC képét (a GPL-3.0 `goggles-bridge` motor segítségével).

- **Szükséges hozzá:** Windows, a DJI saját USB-drivere (a DJI Assistant 2 – Consumer Drones Series csomaggal jön; a program nem módosít drivert), futás közben bezárt DJI Assistant 2, és egyetlen DJI eszköz USB-n.
- **Nem tudja:** fejmozgás-követés; a 360° módok (`--play360`, `--web360`) nem használhatók ezzel a kapcsolóval.
- **Ki futtatta:** itamarbeer Goggles 2-n (01.13.00.00 firmware) és Canaill51 Integrán (01.09.00.00 firmware), korábbi kódon. A lefordított 1.6.0 telepítőt saját Integrán futtattuk (54–77 fps kép), ezért az Integra támogatott. A Goggles 2 kísérleti marad: a kiadott kód és telepítő még nem futott rajta. Más firmware-re nincs állítás.
- **DJI Goggles N3 (`--experimental-n3-report`):** az N3 **nem támogatott** — a program alapértelmezés szerint semmit nem nyit meg és semmit nem ír az N3-ra. Ha a tulajdonos saját maga már megnyitott ADB-t az N3-on, ez a mód engedélyt kér, majd kizárólag olvas, és kiírja, a Goggles 3 telepítésének mely lépései lennének lehetségesek.

## Követelmények

| Követelmény | Kötelező | Megjegyzés |
|---|---|---|
| Windows 10/11, 64-bit | Igen | |
| Videókártya | Bármelyik | próbálkozási sorrend: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), majd processzor (`libx264`, 60 fps). A szerzők által élesben tesztelve: NVIDIA és csak-CPU; AMD és Intel még nem volt élesben próbálva náluk |
| DJI Assistant 2 | Nem | működik a régi driverével (`libusb0_dji`), az újabbal (`libusb0_device`, 2023. aug. utáni Assistant) és nélküle is: ekkor az első futáskor a Windows saját WinUSB drivere kapcsolódik a szemüveghez. Indítás előtt zárd be: lefoglalja a szemüveget. Az 1.7.0 utáni verzióban a program nem nyúl a szemüveghez, amíg nyitva van: a bezárás előtt rákérdez, és a nyitva maradt Assistant-ablakot soha nem zárja be erőszakkal. **Az 1.7.0-s és korábbi verziók erőszakkal zárják be: soha ne indítsd el őket, miközben az Assistant a szemüveg firmware-ét frissíti** |
| **DJI Goggles 3** | **Ellenőrizve** | ma a legteljesebben tesztelt, fejmozgás-követéssel működő szemüveg |
| DJI Goggles Integra | **Támogatott** (1.6.1) | saját Integrán futtatva a kész telepítővel; nincs fejmozgás-követés; nyisd meg előbb a szemüvegen a *More > DJI Virtual Flight* menüt |
| DJI Goggles 2 | Kísérleti | csak a Szemüveg képernyőről, a kockázati jelölőnégyzet bepipálása után (vagy `--experimental-bridge`-dzsel) indul; a kiadott kódon a szerzők még nem ellenőrizték; a 01.13.00.00 firmware-t látták, más firmware-re nincs állítás |
| Android NDK r26+ | Csak fordításhoz | csak akkor kell, ha forráskódból fordítod a szemüveg-oldali vevőt (lásd Gyors kezdés) |

## Gyors kezdés

A legegyszerűbb út az **egykattintásos telepítő** a [letöltési oldalról](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/) — nem kellenek fejlesztői eszközök. Nem GitHub release-ként van feltöltve, hanem a weboldalon található.

**Indítás:** töltsd le a telepítőt, telepítsd, kattints duplán a programra. Megnyílik egy ablak (konzol nélkül), amely végigvezet: dugd be a szemüveget, nyomd meg az Indítás gombot. Csatlakozás közben mutatja a lépést és a másodperceket; a Leállítás ezzel ér véget: „Leállítva. A szemüveg visszatért a saját állapotába.” Ha konzolt szeretnél, indítsd `--cli`-vel vagy bármilyen kapcsolóval.

Ha inkább forráskódból fordítanád és futtatnád:

```bash
# 1. Klónozás
git clone https://github.com/AndriiShramko/shramko-goggles-link
cd shramko-goggles-link

# 2. A szemüveg-oldali vevő fordítása forrásból (Android NDK r26+ szükséges)
#    (előtte töltsd le a rögzített forrásokat: scripts/fetch_upstreams.ps1)
bash goggles-mods/build.sh

# 3. Csatlakoztasd a DJI Goggles 3-at USB-n, és indítsd el a launchert
python shramko_goggles_link.py
```

Az indító felismeri a szemüveget, engedélyezi az USB-hibakeresési utat, telepíti a vevőt és elindítja a közvetítést. Részletes fejlesztői/ügynök útmutató: [AGENT_SETUP.md](../../AGENT_SETUP.md). A Windows-os küldőt szemüveg nélkül is kipróbálhatod: `python eyepiece-pc/selftest.py`.

**Szemüveg gombjai** (1.3.1, kísérleti, alapból kikapcsolva): alapértelmezésben a vevő nem nyúl a szemüveg gombjaihoz, ezért kép közben ne nyomogasd őket (a DJI rejtett menüje továbbra is megkapja a gombnyomásokat), és a PC-s ablakkal állítsd le. `--goggles-buttons` kapcsolóval elindítva a vevő átveszi a gombokat, és a Vissza gomb leállítja a képet (kb. 15 mp múlva visszatér a szemüveg saját képernyője). Részletek: [docs/FAQ.md](../../docs/FAQ.md).

**Visszaállítás:** kapcsold ki és be a szemüveget a root munkamenet lezárásához; zárd be a programot, majd futtasd a `python shramko_goggles_link.py --uninstall` parancsot a szemüvegre másolt fájlok eltávolításához. Részletek és helyreállítási sorrend: [docs/warnings.md](../../docs/warnings.md#what-stays-and-how-to-remove-it) és [SECURITY.md](../../SECURITY.md).

<a id="az-ablak-azt-írja-waiting-for-the-goggles"></a>

## Az ablak azt írja: „Waiting for the goggles”

Ilyenkor a Windows egyáltalán nem látja a szemüveget USB-n, és ezen a PC oldaláról egyetlen program sem tud változtatni. 12 másodperc múlva az ablak kiírja, mit lát (nem szemüveg DJI eszközt, ismeretlen USB eszközt, vagy hogy működött-e már ezen a PC-n), és mi a teendő. A valódi DJI Goggles 3-on talált leggyakoribb okok:

| Mi történt | Mit lát a PC | Mi a teendő |
|---|---|---|
| A szemüveg alszik vagy ki van kapcsolva (magára hagyva elalszik, 10 perc alvás után kikapcsol) | semmit | vedd fel; ha sötét marad, kapcsold be: nyomd meg egyszer a bekapcsológombot, majd nyomd meg újra és tartsd 2 másodpercig |
| A szemüveg a kábel bedugása **előtt** lett bekapcsolva (ilyenkor az USB-C port telefonos módban marad) | semmit, hiába van bekapcsolva a szemüveg és jó a kábel | bedugott kábellel kapcsold ki, majd újra be a szemüveget |
| A szemüveg ki van kapcsolva, de tölt a PC-ről | megjelenik a listában, de nem válaszol | kapcsold be a szemüveget; az ablak magától továbbmegy |
| Csak töltésre való kábel, USB-hub vagy laza csatlakozó | semmit vagy „Ismeretlen USB-eszköz” | használd a szemüveg dobozában lévő USB-C kábelt, közvetlenül a PC egyik portjába dugva |

Nem kell meghatározott sorrendben indítani semmit: az ablak várakozik, és magától folytatja, amint megjelenik a szemüveg. Kábelkihúzás vagy szemüveg-újraindítás után is magától visszaállítja a képet. Ezeket az üzeneteket hardver nélkül is megnézheted: `python scripts/simulate_waiting.py`.

## Repülj az ingyenes FPV szimulátorunkkal a szemüvegedben

A Shramko Goggles Link a **ShramkoGSFPV** társa — ingyenes, nyílt forráskódú FPV drónszimulátor, amely valódi helyszínek 3D Gaussian-splat szkennjeiben repül. Tedd ki a DJI Goggles 3-ra fejmozgás-követéssel, és repülj úgy, mint valódi FPV szemüvegben.

- Szimulátor a GitHubon: <https://github.com/AndriiShramko/ShramkoGSFPV>
- Próbáld ki a szimulátort: <https://gsfpv.flyreelstudio.eu>

**Kapcsolódó nyílt projektek (Shramko FPV család):**

- **[Shramko Analog FPV Link](https://github.com/AndriiShramko/shramko-analog-fpv-link)** — testvérprojekt, amely azt kutatja, hogyan jeleníthető meg **analóg 5,8 GHz FPV** videó DJI Goggles 3-on, szoftver-központúan, őszintén feltérképezve, mi lehetséges és mi nem. Programozói tudás nélkül is lehet segíteni.
- **[ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV)** — ingyenes, nyílt forráskódú böngészős FPV szimulátor a szemüvegedbe.

## Fejlesztőknek és AI ügynököknek

- [docs/ARCHITECTURE.md](../../docs/ARCHITECTURE.md) — a két útvonal, a szemüveg protokollja, az ábra.
- [docs/STATUS.md](../../docs/STATUS.md) — mi működik, mi nem, mi a következő lépés.
- [docs/warnings.md](../../docs/warnings.md) — működés és biztonság: mit csinál a program a szemüvegen, mi marad ott és hogyan távolítható el, ellenőrzött firmware-ek, garancia, felhasználási feltételek.
- [THIRD_PARTY.md](../../THIRD_PARTY.md) — a felhasznált nyílt forráskódú projektek és licenceik.
- [AGENTS.md](../../AGENTS.md), [AGENT_SETUP.md](../../AGENT_SETUP.md), [llms.txt](../../llms.txt) — térkép és beállítás AI kódoló ügynököknek.
- [SECURITY.md](../../SECURITY.md) — biztonsági bejelentések, a program módosításai és a helyreállítási sorrend.
- [`scripts/fetch_upstreams.ps1`](../../scripts/fetch_upstreams.ps1) — függőségek forrásainak letöltése rögzített commitokon.

## Licenc és jogi nyilatkozat

**AGPL-3.0-or-later.** Ez az eszköz GPL-3.0 és AGPL-3.0 alatti nyílt forráskódú projekteket használ és módosít (lásd [THIRD_PARTY.md](../../THIRD_PARTY.md) és [NOTICE](../../NOTICE)), ezért kompatibilis copyleft licenc alatt marad nyílt. Az `ffmpeg` (amely a képernyőt rögzíti és kódolja) **különálló programként** fut — GPL szerinti puszta aggregáció, nincs ebbe a kódba linkelve. Ez egy önálló repó; nincs a szimulátor kódjához linkelve és nem változtatja meg annak licencét. Ha használod, kérjük hivatkozz rá — lásd [CITATION.cff](../../CITATION.cff).

A Shramko Goggles Link független, nem hivatalos, nyílt forráskódú projekt. Nem a DJI (SZ DJI Technology Co., Ltd.) vagy annak bármely leányvállalata készítette, nem hagyta jóvá, nem szponzorálja és nem támogatja.

Ez a program szabad szoftver a GNU AGPL-3.0-or-later licenc alatt, és a vonatkozó jogszabályok által megengedett mértékben **SEMMILYEN GARANCIA NÉLKÜL** kerül kiadásra (lásd a [LICENSE](../../LICENSE) 15. és 16. szakaszát). „Ahogy van” alapon, saját felelősségre használható; a teljes feltételek és a program működésének leírása a [docs/warnings.md](../../docs/warnings.md) fájlban található. Semmi nem zárja ki azt a felelősséget, amelyet a törvény nem enged kizárni.
