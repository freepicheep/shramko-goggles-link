Tradotto dal README inglese al commit 2fb0b15; se differiscono, il README inglese è quello corretto. [README inglese](../../README.md). Questa traduzione descrive la versione 1.5.0; per lo stato attuale vedi il [README inglese](../../README.md).

# Shramko Goggles Link

> Shramko Goggles Link è un progetto indipendente, non ufficiale e open source. Non è realizzato, approvato, sponsorizzato o supportato da DJI (SZ DJI Technology Co., Ltd.) o da alcuna delle sue affiliate. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra e DJI Goggles N3 sono marchi dei rispettivi proprietari; vengono usati qui solo per indicare con quali visori funziona questo strumento.

**Trasmetti lo schermo del tuo PC sui DJI Goggles 3 tramite il cavo USB — vola qualsiasi simulatore FPV nei tuoi visori, con tracciamento della testa. Gratis e open source.** Nessun ingresso HDMI, nessuna scheda di acquisizione: un launcher trasforma il tuo monitor in un display USB per i visori e lo trasmette a 1080p a circa 100 fps.

Traduzioni della parte utente: [Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md).

**Funziona con i DJI Goggles 3 oggi.** I piloti lo usano con firmware 01.00.1300, 1400 e 1600, e molti piloti lo usano. Gratis e open source.

Il programma usa la modalità servizio dei visori e vi installa un piccolo ricevitore. Quando lo chiudi, i visori tornano da soli alla schermata DJI. [Come funziona e cosa sapere →](../../docs/warnings.md)

Usarlo significa accettare i termini d'uso: software libero open source (AGPL-3.0), fornito così com'è, usato a proprio rischio. [Termini →](../../docs/warnings.md#terms-of-use)

**▶ Scarica il programma di installazione pronto all'uso e scopri tutto quello che fa → [https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/)**

**▶ Guardalo in azione — Demo di 35 s, DJI Goggles 3 collegato a un PC: [https://youtu.be/kaMC9F0RkKg](https://youtu.be/kaMC9F0RkKg)**

> **Stato (v1.5.0):** funziona in diretta sui **DJI Goggles 3** (verificato con l'installer 1.4.0 su un'unità, firmware 01.00.1400; l'installer 1.5.0 non è ancora confermato sui visori, vedi [docs/STATUS.md](../../docs/STATUS.md)) — il monitor del PC appare nei visori via USB, a 1080p e 50 o 100 fps (99 fotogrammi al secondo in un test di 60 s; 40-50 ricevuti con un simulatore davanti), con tracciamento della testa. I **DJI Goggles Integra** sono supportati dalla 1.6.1 (solo immagine, senza tracciamento della testa); i **Goggles 2** restano **sperimentali** (vedi il [README inglese](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). Richiede solo **Windows 10/11 a 64 bit**: qualsiasi scheda grafica (NVIDIA, AMD o Intel codifica in hardware, altrimenti lo fa il processore) e **senza software DJI**. Il download è un file nominato con la sua versione, `ShramkoGogglesLink-Setup-1.5.0.exe`. Dettagli in [docs/STATUS.md](../../docs/STATUS.md).

> **🍎 macOS (port non ufficiale):** ora c'è una versione per macOS — rifletti il tuo schermo Mac nei DJI Goggles 3 usando il codificatore hardware di Apple, a circa 100 fps e 1080p con tracciamento della testa. Configurazione e uso in **[mac/README.md](../../mac-app/README.md)**. Testato su Apple Silicon (M1 Pro), macOS 15+ e Goggles 3 con firmware 01.00.1600.

---

> **Team della community:** Le versioni per macOS, Linux, Goggles 2 e N3 sono in fase di sviluppo da parte dei collaboratori (Integra è supportato dalla 1.6.1) — [incontra il team](../../README.md#build-it-with-us-the-team) e unisciti a noi.

> **🤝 Aiutaci a costruirlo con il tuo agente IA — non serve saper programmare.** Ogni issue aperto ha un livello: [piano chat da $20](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+20%24-chat%22) (ricerca, test sui tuoi visori, traduzioni), [agente di codice da ~$100](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-100%22), [agente di livello superiore](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-200%22), [pro](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+pro%22). Ogni collaboratore viene accreditato. Inizia qui: **[la guida](https://github.com/AndriiShramko/shramko-goggles-link/discussions/55)** e [CONTRIBUTING.md](../../CONTRIBUTING.md#start-here-contribute-with-your-ai-agent).

## Domande a cui risponde

- **Come uso i miei DJI Goggles 3 come monitor PC?** Collega i visori al tuo PC con il cavo USB ed esegui Shramko Goggles Link. Trasforma i visori in uno schermo USB e trasmette la tua schermata Windows su di essi, senza HDMI né scheda di acquisizione.

- **Posso volare un simulatore FPV sui DJI Goggles 3?** Sì. Esegui il tuo simulatore (Liftoff, VelociDrone, il nostro [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) gratuito, o qualsiasi cosa appaia sullo schermo) e verrà mostrato nei visori, con il tracciamento della testa dei visori inviato al simulatore.

- **Display PC DJI Goggles 3 via USB con tracciamento della testa — è possibile?** Sì, è esattamente ciò che fa questo strumento oggi: 1080p, circa 100 fps, tracciamento della testa a 100 Hz inoltrato a opentrack.

- **Ho bisogno di una scheda di acquisizione o di una porta HDMI sui visori?** No. I DJI Goggles 3 non hanno ingresso HDMI; questo trasmette H.264 codificato in hardware direttamente tramite il cavo USB.

- **Posso ottenere il tracciamento della testa dai DJI Goggles 3 in un gioco o simulatore PC?** Sì, l'orientamento dei visori (yaw/pitch/roll, 100 Hz) viene inviato a opentrack (UDP 4242), così puoi guardarti intorno.

- **Cosa mi serve per eseguirlo?** Windows 10/11 a 64 bit e dei DJI Goggles 3 con un cavo USB-C. Nient'altro: senza DJI Assistant 2, senza scheda grafica specifica. Il programma configura il driver USB di Windows da solo al primo avvio (una conferma di Windows).

- **Funziona con i DJI Goggles Integra o Goggles 2?** Integra: sì, dalla 1.6.1 (solo immagine, senza tracciamento della testa). Apri prima *More > DJI Virtual Flight* sui visori; serve anche il driver USB di DJI, incluso in DJI Assistant 2. Goggles 2: solo come esperimento. Dettagli nel [README inglese](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161).

- **Perché il mio PC non rileva i DJI Goggles 3 via USB?** Generalmente i visori sono spenti o in standby, o sono stati accesi prima di collegare il cavo. Vedi [La finestra dice "Aspettando i visori"](#la-finestra-dice-aspettando-i-visori) qui sotto.

## Ciò che fa

I visori DJI non hanno ingresso HDMI, quindi normalmente non puoi mostrare un monitor del computer su di essi. Shramko Goggles Link trasforma i visori in uno **schermo USB per il tuo PC**: cattura lo schermo, lo codifica in H.264 sulla tua GPU NVIDIA (NVENC), lo invia tramite il cavo USB ai visori, dove un decoder hardware lo mette sulle lenti. Il risultato è abbastanza buono per volare un simulatore: 1080p a 50 o 100 fotogrammi al secondo, con il tracciamento della testa dei visori rinviato al PC. Il ritardo che abbiamo misurato, e cosa significa ogni numero, è in [docs/STATUS.md](../../docs/STATUS.md).

- **Un launcher, senza passaggi manuali.** Rileva il modello di visori via USB ed esegue il percorso giusto per te.

- **DJI Goggles 3 (verificato in diretta):** un ricevitore viene eseguito sui visori tramite USB-debug (ADB) root; un mittente Windows (`eyepiece-pc`) trasmette H.264 con NVENC e il protocollo Eyepiece. Il root e il processo iniettato durano fino a quando i visori non vengono spenti; SELinux viene reimpostato in enforcing quando il programma si ferma (o stampa i passaggi di ripristino); i file in `/vendor/natartos/` e `/data/local/tmp/` rimangono fino a `--uninstall`. Non scrive mai in `/system`.

- **DJI Goggles Integra (supportati dalla 1.6.1) e Goggles 2 (sperimentali):** tramite la schermata integrata *DJI Virtual Flight* dei visori; senza tracciamento della testa.

- **Tracciamento della testa:** l'orientamento dei visori (100 Hz) viene inoltrato a opentrack (UDP 4242) così puoi guardarti intorno in un simulatore.

- **Compagno del nostro simulatore FPV** — vola [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) nei tuoi visori.

## Requisiti

| Requisito | Necessario | Note |
| --- | --- | --- |
| Windows 10/11, 64 bit | Sì | |
| Scheda grafica | Qualsiasi | testato in ordine: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), poi il processore (`libx264`, 60 fps). Testato in diretta: NVIDIA e solo processore; AMD e Intel ancora non testati su hardware reale |
| DJI Assistant 2 | No | funziona con il suo vecchio driver (`libusb0_dji`), il nuovo (`libusb0_device`, Assistant di agosto 2023 in poi) e senza di esso: allora il driver WinUSB di Windows si lega ai visori al primo avvio. Chiudilo prima di avviare: tiene i visori per sé. Nella versione successiva alla 1.7.0 il programma non tocca i visori mentre è aperto: chiede prima di chiuderlo e non chiude mai a forza una finestra di Assistant rimasta aperta. **Le versioni fino alla 1.7.0 compresa lo chiudono a forza: non avviarle mentre Assistant sta aggiornando il firmware dei visori** |
| **DJI Goggles 3** | **Verificato** | gli unici visori testati che funzionano in diretta oggi |
| DJI Goggles Integra | Supportati (1.6.1) | solo immagine, senza tracciamento della testa; apri prima *More > DJI Virtual Flight* sui visori; visto il firmware 01.09.00.00 |
| DJI Goggles 2 | Sperimentale | stesso percorso, non verificato da noi; visto il firmware 01.13.00.00, nessuna affermazione per gli altri |
| Android NDK r26+ | Solo compilazione | solo se compili il ricevitore sui visori dal codice sorgente (vedi Avvio rapido) |

## Avvio rapido

Il modo più semplice è l'**installer con un clic** dalla [pagina di download](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/), non servono strumenti di compilazione. Non è pubblicato come release GitHub; si trova sul sito.

Per compilare ed eseguire dal codice sorgente:

```
# 1. Clona
git clone https://github.com/AndriiShramko/shramko-goggles-link
cd shramko-goggles-link

# 2. Compila il ricevitore sui visori dal codice sorgente (serve Android NDK r26+)
#    (prima recupera le upstream fissate: scripts/fetch_upstreams.ps1)
bash goggles-mods/build.sh

# 3. Collega i tuoi DJI Goggles 3 via USB ed esegui il launcher
python shramko_goggles_link.py
```

Il launcher rileva i visori, abilita il percorso USB-debug, installa il ricevitore e inizia a trasmettere. Percorso completo per agenti/sviluppatori: [AGENT_SETUP.md](../../AGENT_SETUP.md). Puoi testare il mittente Windows da solo, senza visori, con `python eyepiece-pc/selftest.py`.

**Pulsanti dei visori** (1.3.1, sperimentale, disattivato per impostazione predefinita): per impostazione predefinita il ricevitore lascia in pace i pulsanti dei visori, come nella versione 1.3.0, quindi non toccarli durante la visione (il menu nascosto di DJI riceve comunque le pressioni) e ferma con la finestra sul PC. Se avviato con `--goggles-buttons`, il ricevitore prende i pulsanti dei visori durante la visione (il 5D non fa nulla) e Indietro sui visori termina la visione; la schermata dei visori torna in circa 15 secondi; esegui di nuovo il programma per mostrare lo schermo. Questo è stato testato dal PC con pressioni simulate; un dito sui pulsanti e il pulsante di accensione durante la visione non sono ancora stati provati. Se lo provi, per favore facci sapere come è andato nei [issues](https://github.com/AndriiShramko/shramko-goggles-link/issues). Esegui una finestra per PC. Se hai usato la versione 1.2.0 o 1.3.0, le pressioni durante la visione potrebbero aver cambiato le impostazioni DJI; vedi [docs/FAQ.md](../../docs/FAQ.md).

**Ripristino:** riavvia i visori per terminare la sessione root; chiudi il programma, poi esegui `python shramko_goggles_link.py --uninstall` per rimuovere i file che il programma ha messo sui visori. Dettagli e ordine di ripristino: [docs/warnings.md](../../docs/warnings.md#what-stays-and-how-to-remove-it) e [SECURITY.md](../../SECURITY.md).

## La finestra dice "Aspettando i visori"

Allora Windows non rileva i visori via USB e nessun programma può cambiare questo dal lato PC. Dopo 12 secondi, la finestra dice cosa vede (un dispositivo DJI che non sono visori, un dispositivo che Windows non ha potuto identificare, se questi visori hanno funzionato su questo PC prima) e cosa fare. Le cause che abbiamo trovato su veri DJI Goggles 3, dalla più frequente alla meno:

| Cosa è successo | Cosa vede il PC | Cosa fare |
| --- | --- | --- |
| I visori sono spenti o in standby. Se lasciati soli si mettono in standby, e dopo 10 minuti in standby si spengono | niente | indossali; se lo schermo rimane scuro, accendili: premi il pulsante di accensione una volta, poi premilo di nuovo e tienilo premuto 2 secondi |
| I visori sono stati accesi **prima** di collegare il cavo. La loro porta USB-C rimane nella modalità pensata per un telefono | niente, anche se i visori sono accesi e il cavo è buono | spegni e riaccendi i visori con il cavo collegato |
| I visori sono spenti ma si caricano dal PC | i visori sono elencati, ma non rispondono niente | accendili; la finestra continua da sola |
| Solo cavo di ricarica, un hub, un connettore allentato | niente, o "Unknown USB Device" | usa il cavo USB-C dalla confezione dei visori, una porta sul PC stesso |

Non devi avviare le cose in un ordine preciso: la finestra aspetta e continua da sola quando i visori appaiono. Riporta anche l'immagine da sola dopo che il cavo è stato scollegato o i visori sono stati riavviati. Puoi leggere questi messaggi senza hardware: `python scripts/simulate_waiting.py`.
