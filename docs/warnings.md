# How it works and safety

Everything there is to know about what Shramko Goggles Link does with your goggles, in one place. This page is the GitHub copy of the details page on the project site: <https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/safety/>.

Shramko Goggles Link is an unofficial tool made by an FPV pilot for other pilots. It is not made, endorsed or supported by DJI. This text is not legal advice.

## What the program does on the goggles

On DJI Goggles 3 the program uses the goggles' own service mode and puts a small receiver on them:

- **Service mode and root ADB.** It turns on USB debugging (ADB) through an undocumented DJI command. The debugging session runs as root and is open to anything on the USB link until the goggles are powered off. Connect the goggles only to a PC you trust.
- **SELinux permissive during the session.** While the picture runs, a security setting of the goggles (SELinux) is set to permissive in memory and the goggles' `dji_glasses` service is replaced by an injected copy. When the session ends, SELinux is set back to enforcing and the goggles' own `dji_glasses` starts again. If SELinux cannot be set back safely, nothing is written, the recovery steps are printed (or logged on the goggles) and it stays permissive until power-off.
- **Receiver files.** A small receiver is copied to `/vendor/natartos/` and `/data/local/tmp/`. These files stay until you run `--uninstall`. `/vendor` is remounted read-only after each write.
- **Goggles buttons** (1.3.1; experimental, off by default). By default the receiver is started as in 1.3.0: it does not take the goggles' buttons, they act on the goggles' own menu behind the picture as in 1.3.0, and there is no need to press them during the picture. What we saw on real goggles without the key (presses sent from the PC): 5D down and up opened no DJI menu over the picture; Back held for 2 seconds stopped the picture, and the program brought it back by itself about 35 seconds later (it sets the receiver up again, as after a lost connection). To stop the picture for good, close the program on the PC. Only with `--goggles-buttons` is it started with `-b`: it takes over the goggles' button inputs (`gpio_keys` and `omc_keys`) while it runs and swallows the 5D; Back (a short click, or held 1.5 s; ignored in the first 2 s) ends it. This was checked from the PC with simulated presses on real goggles; a finger on the buttons and the power button during the picture are not yet tried. If the goggles do not react to their buttons, close the program on the PC or unplug the USB cable. The buttons are held only as long as the receiver lives: when it ends for any reason (Back, program closed, PC gone), the watchdog starts the goggles' own `dji_glasses` again and the buttons are theirs. If a receiver ever stayed alive, the program says so, and a power cycle frees them.
- **One kernel attribute for the watchdog** (1.3.2 and later). The watchdog script writes its own process number into `/acct/cgroup.procs`, so that it leaves the process group of the USB debugging service: one attempt at its start, then at most one per watchdog tick (about one a second) on at most 120 ticks, and only while its own group still shows the old one (at most 121 writes of the same number). It does this only if `/acct` is a `cgroup` mount with `cpuacct`, the script's own group starts with `/uid_` and the file already exists; it never creates a file and writes no other pid and no other path. Nothing is stored: it ends with the process and at power-off. If the write is not allowed, the watchdog log says so and the watchdog works as before. Right after switching the goggles' protection to permissive, and before it changes anything else on them, the program reads the watchdog's group without writing, for up to 10 seconds, on every connection round, and says in the log whether it is outside the group, or that it may not outlive the USB service. It never refuses to go on because of it.
- **Never touched:** `/system`.
- **On the PC:** if no DJI driver is present, Windows' own WinUSB driver is set up on one USB interface of the goggles (one Windows confirmation, first run only). Undo it with `--restore-usb`.

The table with every change, where it lives and how long it lasts is in [SECURITY.md](../SECURITY.md#what-this-tool-changes-on-the-goggles-dji-goggles-3).

## How the goggles get back to normal

- **Close the program** (close the window or press Ctrl+C). Since 1.3.0 the goggles return to the DJI screen by themselves: the receiver stops, the goggles' own `dji_glasses` starts again, `/vendor` is read-only and SELinux is enforcing again.
- **The watchdog.** A small script on the goggles starts before the program changes anything. If the PC goes away without a word (the process was killed, the PC sleeps or crashed, the cable was pulled), it does the same stop by itself. What we measured on real goggles (firmware 01.00.1400): after you close the window they are back within about a quarter of a minute; if the program is killed, in about half a minute; if the PC's side is gone while the cable stays connected (the program is stuck or its connection service died), in under a minute (measured from source). A sleeping PC and a pulled cable use the same watchdog but are covered by tests only, not yet tried on real goggles. If the goggles ever stay on the last picture, switch them off and on. The watchdog is meant to keep running if the goggles leave service mode by themselves (its group is left as described above, seen on real goggles with firmware 01.00.1400); the moment itself, the goggles leaving service mode, was not provoked on real goggles, and the repeated connection drops some users see are not explained by it.
- **Back on the goggles** (1.3.1, only with `--goggles-buttons`; experimental). Back ends the picture; the watchdog does the same stop as above, the goggles' own screen comes back in about 15 seconds, and the program on the PC ends with no error and does not start the picture again. Checked from the PC with simulated presses; a finger on Back and the power button during the picture are not yet tried. Without the key the program does not hold Back: held for about 2 seconds it still stops the picture (the receiver stops by itself on a long Back), and the program then brings the picture back by itself in about 35 seconds; a short Back without the key was not tried.
- **Power off and on.** A power cycle ends service mode, root ADB and everything that runs in memory. It is the first step whenever something looks wrong.

When you check by adb: right after the goggles' SELinux is set back to enforcing, the root adb shell can for a while answer `getenforce` with "Permission denied" and no longer see `dji_glasses` or `/proc/uptime` in `pidof` or `ps`. That means enforcing, not a fault. Confirm the stock `dji_glasses` by `getprop init.svc.dji_glasses` (`running`) and by `/data/local/tmp/natartos_watchdog.log`, not by its process maps.

**Versions 1.2.0 and 1.3.0, and 1.3.1 without `--goggles-buttons`, do not hold the buttons.** If you pressed the 5D or other buttons during the picture, DJI's hidden menu may have received those presses and changed a setting of the goggles (for example a display or OSD size). The program cannot undo that. Reset it in the goggles' own settings; which menu item holds it is not verified, so look through the display and OSD settings, or reset the goggles' settings to default as DJI describes.

**One copy per PC.** Run one Shramko Goggles Link window at a time. A second window tells you that another one is running, does nothing and closes by itself (to stop the picture, close the first window).

## What stays and how to remove it

- **Until power-off:** service mode and root ADB.
- **Until `--uninstall`:** the receiver files in `/vendor/natartos/` and `/data/local/tmp/`.
- **On the PC until `--restore-usb`:** the WinUSB driver, if the program set it up.
- **To remove everything:** close the program first, then run it with `--uninstall` (with the goggles connected) and switch the goggles off and on. Run `--restore-usb` only if you want DJI Assistant 2 to use its own driver again.
- **If something goes wrong, in this order:** power-cycle the goggles; run `--uninstall`; reflash the firmware with DJI Assistant 2; contact DJI support. This project cannot repair goggles.
- **DJI updates:** whether a DJI over-the-air update installs while our folder is present is not verified. Run `--uninstall` before you update the goggles.

### Removing the program from the PC

The Windows download is one self-contained file (`ShramkoGogglesLink-Setup-<version>.exe`). It does not install itself: it is not in Windows' *Installed apps* list or *Programs and Features*, and package managers (winget, UniGet UI) do not see it. There is no uninstaller to run. To remove it, in this order:

1. **Goggles 3 only:** with the goggles connected and the program closed, run `ShramkoGogglesLink-Setup-<version>.exe --uninstall` from a terminal in the folder of the file. It removes the receiver files from the goggles. Integra and Goggles 2 get nothing installed on them.
2. **Only if the program set up the WinUSB driver:** run the same file with `--restore-usb` (Windows asks for administrator rights).
3. Delete the `.exe` file.
4. Delete the two folders the program keeps for your user: `%LOCALAPPDATA%\ShramkoGogglesLink` (run logs, the 360 browser profile with its logins, the update check, the community cache) and `%APPDATA%\ShramkoGogglesLink` (settings). Do this with the screen at its usual resolution: `%LOCALAPPDATA%\ShramkoGogglesLink\web360-display.json` is what the program uses to put the screen mode back after an interrupted 360 session.
5. **Optional:** delete the folder `%USERPROFILE%\.android` (the files `adbkey` and `adbkey.pub`). The adb tool that comes with the program creates this key pair the first time it starts, to identify this PC to Android devices; it can be there even if you only used an Integra. Other Android tools (Android Studio, scrcpy, another adb) use the same folder: if you use one, keep it, or your phones and other devices will ask again to allow USB debugging from this PC.

While it runs, the program unpacks itself into a `%TEMP%\_MEI…` folder that it removes when it closes; after a crash that folder can stay and can be deleted.

## Which goggles and firmware are verified

- **Verified by us on real goggles:** DJI Goggles 3, firmware 01.00.1400, on a Windows laptop with an RTX 3070 (the 1.3.0 live gate); DJI Goggles Integra, our own, with the 1.6.0 installer.
- **Reported working by users:** DJI Goggles 3 on firmware 01.00.1300, 01.00.1400 and 01.00.1600; DJI Goggles Integra on firmware 01.09.00.00.
- **Not verified:** other firmware versions, AMD and Intel hardware encoders on real hardware, a DJI update with our files present.
- **DJI Goggles Integra (supported since 1.6.1) and Goggles 2 (experimental)** get the picture through the goggles' own *More > DJI Virtual Flight* screen: no service mode, no adb, nothing installed on the goggles. Goggles 2 was run only by the author of that code, on an earlier version.
- **Goggles N3 and unknown devices are refused:** they get no service-mode command; the program says what it found and changes nothing. The N3 is not supported; its experimental tools are described [below](#dji-goggles-n3-experimental-tools).
- Two DJI Goggles 3 on one PC need `--goggles <name>`.

## DJI Goggles N3: experimental tools

The N3 is not supported. Owners can help the research with the experimental tools (off by default). Each tool has its own flag, and each stops unless an N3 is the only DJI device on USB.

- **`--experimental-n3-report` and `--experimental-n3-check`** only read. They write nothing to the goggles.
- **`--experimental-n3-analog`** (N3 on 01.00.0900 only) does what `--experimental-n3-adb` does, then turns on adb with full rights on the goggles' USB network link (192.168.60.2:5555) and runs the analog package's Try over it. It reads the old adb settings first and puts them back at the end, also after an error or Ctrl+C, and closes the command shell; closing the console or the window, or Windows logging off or shutting down, runs the same rollback within a few seconds (the dead man, as for `--experimental-n3-stream`). It never changes the USB composition, the firmware or `/system`. If that rollback cannot finish (the program is killed, the PC loses power, the cable is pulled), analog, root adb over the cable and the command shell stay on the goggles: switch them off and on, which ends all three; files the Try copied to `/data/local/tmp/odji` can stay there. On 01.00.1000 and newer it refuses and changes nothing: a one-time downgrade to 01.00.0900 in DJI Assistant 2 is your own step.
- **`--experimental-n3-adb` and `--experimental-n3-stream`** change things on the goggles: they open a command shell with full rights, place small scripts in `/data/local/tmp` and switch the goggles' USB port to a mode with adb. Until you run the same command with `--stop`, or switch the goggles off, any program on this PC can use that shell without a password. They never write to `/system`. On some firmware the PC keeps the address 192.168.60.1 on the goggles' network adapter afterwards.
- **Checked so far:** N3 owners ran the report and the adb step on their own goggles (firmware 01.00.09.00), the adb step in test builds. A picture on the N3 from this version is not confirmed. Owners did see one with a separate test build (v1.6.6-n3-test-7), which sends it another way; one of them had to switch the goggles off and on afterwards.

The test for owners, step by step: [n3-activation-test.md](n3-activation-test.md).

## What users reported

- Many pilots use it on DJI Goggles 3 without problems.
- One report on an older version: after the window was closed, the goggles froze on the last picture, and later they did not power on until a charger was connected (cause unknown). With 1.2.0 and earlier, closing the window left the goggles frozen until power-off. Since 1.3.0 the goggles return to the DJI screen by themselves. After using an older version, switch the goggles off and on; if they do not power on, connect a charger.

## Heat, battery and comfort

- **Heat and battery.** The Goggles 3 firmware we tested reports neither its temperature nor its battery level, so the program cannot pause for heat or a low battery and does not promise to. It says so once when the picture starts. In long sessions give the goggles airflow, take breaks and stop if they feel hot.
- **Screens.** A picture that does not change for a long time can wear the panels; the program dims a static picture after 10 minutes (`--idle-minutes`).
- **Menus.** The goggles' own menu and anti-fog may be unavailable while the picture runs.
- **Buttons during a stream.** Leave the buttons on the goggles alone while the PC picture is on (unless you started the program with the experimental `--goggles-buttons`, see above). The DJI menu is hidden under the picture but still gets the presses, so a setting (for example the size of the on-screen display) can change without you seeing it. We read this from the code after one user report; it is not yet reproduced on our goggles: in the 1.3.1 live check, 5D presses sent from the PC opened no menu over the picture, and whether the hidden menu took them was not read. Back held for about 2 seconds stops the picture; the program puts it back by itself in about 35 seconds.
- **You.** Stop on discomfort, eye strain, dizziness or nausea. Do not fly a real aircraft with this tool: it shows your PC screen, not a drone feed.

## Hardware and software limits

- **Encoder.** NVIDIA, AMD and Intel hardware encoders are tried first; the processor (x264) is the fallback.
- **DJI Assistant 2.** Close it before you start the program, and never start the program while Assistant is updating the goggles' firmware. In the version after 1.7.0 the program does not touch the goggles while Assistant is open: it asks you whether to close it (the answer is No unless you say yes), it never ends an open Assistant window by force, and a run with nobody to ask (a script) stops with exit code 4. **Versions 1.1.0 to 1.7.0 closed Assistant by force after 5 seconds, which can cut a firmware update off and can leave the goggles unusable.**
- **Exact 1080p.** The goggles' panel has no scaler and its decoder is strict (one reference frame, one slice, Annex-B).
- **Updates elsewhere.** DJI firmware or driver updates, antivirus software and graphics driver changes can break a working setup. Open an issue with the goggles model, firmware, graphics card and the log.

## The installer and Windows SmartScreen

- The installer is not code-signed, so SmartScreen may show a notice. Choose **More info, Run anyway**. Free signing does not fit this program, and a certificate costs €49 a year; it is a proposed goal of the [open fund](https://opencollective.com/shramko-goggles-link), see [Discussion #392](https://github.com/AndriiShramko/shramko-goggles-link/discussions/392).
- Check the SHA-256 shown on the download page: `certutil -hashfile <installer>.exe SHA256`.
- It is distributed only from the project's own site: <https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/>.

## Warranty and DJI

- Shramko Goggles Link is unofficial and not affiliated with DJI. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra and DJI Goggles N3 are trademarks of their owner.
- DJI's warranty excludes damage caused by unauthorized modification. Using this tool may affect your DJI warranty, DJI Care Refresh or your DJI account. Your statutory consumer rights against the seller are not changed by anything written here, but we cannot say how DJI or a seller will treat a modified device.
- Modifying a device you own for interoperability is lawful in many places, but rules differ. Check the law where you live.

## Terms of use

Using the program means accepting these terms. The program prints them in short at every start; the download page shows them next to the button.

Shramko Goggles Link is free software: you can redistribute it and/or modify it under the terms of the GNU Affero General Public License, version 3 or (at your option) any later version ([LICENSE](../LICENSE)). It is provided as is and you use it at your own risk. Sections 15 and 16 of the license say:

> **15. Disclaimer of Warranty.** THERE IS NO WARRANTY FOR THE PROGRAM, TO THE EXTENT PERMITTED BY APPLICABLE LAW. EXCEPT WHEN OTHERWISE STATED IN WRITING THE COPYRIGHT HOLDERS AND/OR OTHER PARTIES PROVIDE THE PROGRAM "AS IS" WITHOUT WARRANTY OF ANY KIND, EITHER EXPRESSED OR IMPLIED, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE. THE ENTIRE RISK AS TO THE QUALITY AND PERFORMANCE OF THE PROGRAM IS WITH YOU. SHOULD THE PROGRAM PROVE DEFECTIVE, YOU ASSUME THE COST OF ALL NECESSARY SERVICING, REPAIR OR CORRECTION.
>
> **16. Limitation of Liability.** IN NO EVENT UNLESS REQUIRED BY APPLICABLE LAW OR AGREED TO IN WRITING WILL ANY COPYRIGHT HOLDER, OR ANY OTHER PARTY WHO MODIFIES AND/OR CONVEYS THE PROGRAM AS PERMITTED ABOVE, BE LIABLE TO YOU FOR DAMAGES, INCLUDING ANY GENERAL, SPECIAL, INCIDENTAL OR CONSEQUENTIAL DAMAGES ARISING OUT OF THE USE OR INABILITY TO USE THE PROGRAM (INCLUDING BUT NOT LIMITED TO LOSS OF DATA OR DATA BEING RENDERED INACCURATE OR LOSSES SUSTAINED BY YOU OR THIRD PARTIES OR A FAILURE OF THE PROGRAM TO OPERATE WITH ANY OTHER PROGRAMS), EVEN IF SUCH HOLDER OR OTHER PARTY HAS BEEN ADVISED OF THE POSSIBILITY OF SUCH DAMAGES.

Nothing here excludes liability that the law does not allow to be excluded.

## Contact

- Questions and problems: <https://github.com/AndriiShramko/shramko-goggles-link/issues> (attach the log named at the end of the run).
- Security reports: e-mail **zmei116@gmail.com** with "SECURITY" in the subject (see [SECURITY.md](../SECURITY.md)).
- Author: Andrii Shramko, <https://github.com/AndriiShramko>.
