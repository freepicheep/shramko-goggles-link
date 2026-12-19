> Traduit du [README anglais](../../README.md) au commit `ae539e7` ; en cas de différence, c'est le README anglais qui fait foi. Cette traduction décrit la version 1.3.2 ; pour l'état actuel, voir le [README anglais](../../README.md).

# Shramko Goggles Link

> Shramko Goggles Link est un projet open source indépendant et non officiel. Il n'est ni conçu, ni approuvé, ni commandité, ni pris en charge par DJI (SZ DJI Technology Co., Ltd.) ou l'une de ses sociétés affiliées. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra et DJI Goggles N3 sont des marques de commerce de leur propriétaire ; elles sont utilisées ici uniquement pour indiquer avec quelles lunettes cet outil fonctionne.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Icône de Shramko Goggles Link : des lunettes avec un écran de PC dans la visière et un câble USB" width="96" align="right">

**Affichez l'écran de votre PC dans les DJI Goggles 3 par le câble USB — pilotez n'importe quel simulateur FPV dans vos lunettes, avec le suivi de tête. Gratuit et open source.** Pas d'entrée HDMI, pas de carte de capture : un seul lanceur fait de votre moniteur un écran USB pour les lunettes et le diffuse en 1080p, à ~100 fps.

**Fonctionne aujourd'hui sur les DJI Goggles 3.** Des pilotes l'utilisent avec les firmwares 01.00.1300, 1400 et 1600, et beaucoup de pilotes s'en servent. Gratuit et open source.

Le programme utilise le mode service des lunettes elles-mêmes et y installe un petit récepteur. Quand vous le fermez, les lunettes reviennent d'elles-mêmes à l'écran DJI. [Comment ça fonctionne et ce qu'il faut savoir →](../warnings.md)

<sub>L'utiliser signifie accepter les conditions d'utilisation : logiciel libre open source (AGPL-3.0), fourni tel quel, utilisé à vos propres risques. [Conditions →](../warnings.md#terms-of-use)</sub>

**▶ Téléchargez l'installateur prêt à l'emploi et découvrez tout ce qu'il fait → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ Voyez-le fonctionner — démo de 35 s, DJI Goggles 3 branchées à un PC : https://youtu.be/kaMC9F0RkKg**

[![Démo de Shramko Goggles Link : le bureau Windows dans les DJI Goggles 3 par USB](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **État (v1.3.2) :** fonctionnement vérifié **en conditions réelles sur les DJI Goggles 3** — l'écran du PC s'affiche dans les lunettes par USB à ~100 fps, en 1080p, avec un suivi de tête à 100 Hz. Les **DJI Goggles Integra** sont prises en charge depuis la version 1.6.1 (image seulement, sans suivi de tête) ; les **Goggles 2** restent **expérimentales**. Nécessite seulement **Windows 10/11 64 bits** : n'importe quelle carte graphique (NVIDIA, AMD ou Intel encodent en matériel, sinon c'est le processeur qui s'en charge) et **aucun logiciel DJI**. Le téléchargement est un seul fichier nommé avec sa version, `ShramkoGogglesLink-Setup-1.3.1.exe`. Détails dans [docs/STATUS.md](../STATUS.md).

> **🍎 macOS (portage non officiel) :** il existe maintenant une version macOS — affichez l'écran de votre Mac dans les DJI Goggles 3 grâce à l'encodeur matériel d'Apple, à ~100 fps / 1080p avec suivi de tête. L'installation et l'utilisation sont décrites dans **[mac/README.md](../../mac-app/README.md)**. Testé sur Apple Silicon (M1 Pro), macOS 15+, firmware des Goggles 3 01.00.1600.

---

## Les questions auxquelles ce projet répond

- **Comment utiliser mes DJI Goggles 3 comme écran de PC ?** Branchez les lunettes à votre PC avec le câble USB et lancez Shramko Goggles Link. Il fait des lunettes un écran USB et y diffuse votre écran Windows — sans HDMI, sans carte de capture.
- **Puis-je piloter un simulateur FPV dans les DJI Goggles 3 ?** Oui. Lancez votre simulateur (Liftoff, VelociDrone, notre [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) gratuit, ou n'importe quoi à l'écran) et il apparaît dans les lunettes, avec le suivi de tête des lunettes transmis au simulateur.
- **Affichage du PC dans les DJI Goggles 3 par USB avec suivi de tête — est-ce possible ?** Oui, c'est exactement ce que fait cet outil aujourd'hui : 1080p, ~100 fps, suivi de tête à 100 Hz transmis à opentrack.
- **Ai-je besoin d'une carte de capture ou d'un port HDMI sur les lunettes ?** Non. Les DJI Goggles 3 n'ont pas d'entrée HDMI ; l'outil diffuse du H.264 encodé en matériel directement par le câble USB.
- **Puis-je récupérer le suivi de tête des DJI Goggles 3 dans un jeu ou un simulateur sur PC ?** Oui — l'orientation des lunettes (lacet/tangage/roulis, 100 Hz) est envoyée à opentrack (UDP 4242), pour que vous puissiez regarder autour de vous.
- **De quoi ai-je besoin pour le faire fonctionner ?** Windows 10/11 64 bits et des DJI Goggles 3 sur un câble USB-C. Rien d'autre : pas de DJI Assistant 2, pas de carte graphique particulière. Le programme installe lui-même le pilote USB de Windows au premier lancement (une confirmation de Windows).
- **Est-ce que ça fonctionne avec les DJI Goggles Integra ou Goggles 2 ?** Integra : oui, depuis la version 1.6.1 (image seulement, sans suivi de tête). Ouvrez d'abord *More > DJI Virtual Flight* dans les lunettes ; il faut aussi le pilote USB de DJI, fourni avec DJI Assistant 2. Goggles 2 : à titre expérimental seulement. Voir le tableau [Configuration requise](#configuration-requise) ci-dessous.
- **Pourquoi mon PC ne voit-il pas du tout les DJI Goggles 3 en USB ?** Habituellement, les lunettes sont en veille, éteintes, ou ont été allumées avant que le câble soit branché — voir [La fenêtre affiche « Waiting for the goggles »](#la-fenêtre-affiche--waiting-for-the-goggles-) ci-dessous.

## Ce que ça fait

Les lunettes DJI n'ont pas d'entrée HDMI ; vous ne pouvez donc normalement pas y afficher un écran d'ordinateur. Shramko Goggles Link fait des lunettes un **écran USB pour votre PC** : il capture l'écran, l'encode en H.264 sur votre GPU NVIDIA (NVENC) et l'envoie par le câble USB dans les lunettes, où un décodeur matériel l'affiche sur les lentilles. Le résultat est assez bon pour piloter un simulateur : 1080p, ~100 fps, faible latence, avec le suivi de tête des lunettes renvoyé au PC.

- **Un seul lanceur, aucune étape manuelle.** Il détecte le modèle de lunettes par USB et lance la bonne voie pour vous.
- **DJI Goggles 3 (vérifiées en conditions réelles) :** un récepteur tourne dans les lunettes grâce au root obtenu par le débogage USB (ADB) ; un émetteur Windows (`eyepiece-pc`) diffuse le H.264 NVENC et le protocole Eyepiece. Le root et le processus injecté durent jusqu'à ce que les lunettes soient éteintes ; SELinux est remis en mode enforcing quand le programme s'arrête (sinon, le programme affiche les étapes de récupération) ; les fichiers dans `/vendor/natartos/` et `/data/local/tmp/` restent jusqu'à `--uninstall`. Il n'écrit jamais dans `/system`.
- **DJI Goggles Integra (prises en charge depuis la 1.6.1) et Goggles 2 (expérimentales) :** par l'écran *DJI Virtual Flight* intégré aux lunettes (aucune modification des lunettes), sans suivi de tête.
- **Suivi de tête :** l'orientation des lunettes (100 Hz) est transmise à opentrack (UDP 4242) pour que vous puissiez regarder autour de vous dans un simulateur.
- **Compagnon de notre simulateur FPV** — pilotez [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) dans vos lunettes.

## Configuration requise

| Élément | Nécessaire | Remarques |
|---|---|---|
| Windows 10/11, 64 bits | Oui | |
| Carte graphique | N'importe laquelle | essayées dans l'ordre : NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), puis le processeur (`libx264`, 60 fps). Testé en conditions réelles : NVIDIA et processeur seul ; AMD et Intel pas encore essayés sur du vrai matériel |
| DJI Assistant 2 | Non | fonctionne avec son ancien pilote (`libusb0_dji`), son nouveau pilote (`libusb0_device`, Assistant à partir d'août 2023) et sans lui : le pilote WinUSB propre à Windows est alors associé aux lunettes au premier lancement. Fermez-le avant de démarrer : il garde les lunettes pour lui seul. Dans la version qui suit la 1.7.0, le programme ne touche pas aux lunettes tant qu'il est ouvert : il demande avant de le fermer et ne force jamais la fermeture d'une fenêtre d'Assistant restée ouverte. **Les versions jusqu'à la 1.7.0 incluse le ferment de force : ne les lancez jamais pendant qu'Assistant met à jour le firmware des lunettes** |
| **DJI Goggles 3** | **Vérifiées** | les seules lunettes testées et fonctionnelles en conditions réelles aujourd'hui |
| DJI Goggles Integra | Prises en charge (1.6.1) | image seulement, sans suivi de tête ; ouvrez d'abord *More > DJI Virtual Flight* dans les lunettes |
| DJI Goggles 2 | Expérimentales | même voie, non vérifiée par nous |
| Android NDK r26+ | Compilation seulement | uniquement si vous compilez le récepteur des lunettes à partir des sources (voir [Quick start](../../README.md#quick-start)) |

## La fenêtre affiche « Waiting for the goggles »

Dans ce cas, Windows ne voit pas du tout les lunettes en USB, et aucun programme ne peut y changer quoi que ce soit du côté du PC. Après 12 secondes, la fenêtre indique ce qu'elle voit (un appareil DJI qui n'est pas des lunettes, un appareil que Windows n'a pas pu identifier, si ces lunettes ont déjà fonctionné sur ce PC) et ce qu'il faut faire. Les causes que nous avons trouvées sur de vraies DJI Goggles 3, de la plus fréquente à la moins fréquente :

| Ce qui s'est passé | Ce que voit le PC | Que faire |
|---|---|---|
| Les lunettes sont en veille ou éteintes. Laissées de côté, elles se mettent en veille, et après 10 minutes en veille elles s'éteignent | rien | mettez-les sur votre tête ; si l'écran reste noir, allumez-les : appuyez une fois sur le bouton d'alimentation, puis appuyez de nouveau et maintenez 2 secondes |
| Les lunettes ont été allumées **avant** que le câble soit branché. Leur port USB-C reste alors dans le mode prévu pour un téléphone | rien, même si les lunettes sont allumées et que le câble est bon | éteignez puis rallumez les lunettes avec le câble branché |
| Les lunettes sont éteintes, mais se rechargent sur le PC | les lunettes apparaissent dans la liste, mais ne répondent à rien | allumez-les ; la fenêtre continue d'elle-même |
| Un câble de recharge seulement, un concentrateur USB (hub), une fiche mal enfoncée | rien, ou « Unknown USB Device » (« Périphérique USB inconnu ») | le câble USB-C fourni dans la boîte des lunettes, un port directement sur le PC |

Vous n'avez pas à démarrer les choses dans un ordre précis : la fenêtre attend et continue d'elle-même quand les lunettes apparaissent. Elle ramène aussi l'image d'elle-même après que le câble a été débranché ou que les lunettes ont redémarré. Vous pouvez lire ces messages sans aucun matériel : `python scripts/simulate_waiting.py`.
