// What the user reads. The same words as the Python program (orchestrator/notices.py, deploy_goggles3.py,
// tg_coexist.py), so a log means the same whichever of the two wrote it.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).

enum Texts {
    static let recovery = """
        To bring the goggles back, in this order:
          1. Power-cycle the goggles (hold the power button, switch off, switch on).
          2. Run the program with --uninstall to remove our files from the goggles.
          3. Reflash the goggles firmware with DJI Assistant 2.
          4. Contact DJI support.

        """
    static let uninstallDone = """
        Uninstall finished: the receiver files were removed from the goggles.
        SELinux was set back to enforcing if this program found it permissive;
        if that could not be done safely, the recovery steps were printed above.
        Debugging and root last until the goggles are powered off: switch them
        off and on now to end that session. A WinUSB driver set up on your PC stays
        until --restore-usb.
        If anything still looks wrong, the recovery steps are on the details page:
        https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/safety/

        """
    static let staysOn = "Root ADB and service mode stay on until the goggles are powered off; the PC driver is undone "
        + "with --restore-usb. Files on the goggles are removed with --uninstall; the rest resets on power-off."

    static let goggleSilent = "The goggles stopped answering during setup. Switch them off and on, then try again."
    static let notSupported = "this goggles firmware is not supported yet (its protection could not be switched to permissive)"
    static let silentBlock = "SELinux: the goggles stopped answering right after the one write, so this PC could not check "
        + "it; nothing more was written. It may stay permissive until the goggles restart: switch the goggles off and on."

    static let noAnswer = "the goggles did not answer over ADB (check the USB cable and that they are switched on; "
        + "they may still be starting); nothing was changed"
    static let noAnswerChanged = "the goggles did not answer over ADB (check the USB cable and that they are switched on); "
        + "this run had already changed their settings for the receiver, so switch the goggles off and on before flying"

    static let vendorStaysWritable = "WARNING: /vendor on the goggles could not be made read-only again; it stays writable "
        + "until the goggles are powered off. Power them off and on before flying."
    static let staleReceiver = "An earlier receiver in the goggles did not end, so this run stopped before /vendor was opened "
        + "for writing and copied nothing. The lines above show how the goggles were set back. Switch "
        + "the goggles off and on, wait until they show their own screen, then start this program again."
    static let loaderFailed = "dji_glasses did not come up with the loader"

    static let blindOK = "      the goggles' watchdog confirmed that their own screen program runs again (this PC cannot "
        + "see the goggles' processes once their protection is back on)"
    static let blindBad = "The goggles' watchdog reports that their own screen program did not come back."
    static let blindUnknown = "The goggles report their screen service running; this PC could not check further. If the "
        + "goggles do not show their own screen, switch them off and on."

    static let watchdogInGroup = "the watchdog on the goggles may not outlive the USB service; if the goggles leave service "
        + "mode by themselves, power them off and on to get their own view back"
    static let watchdogNotStarted = "the safety watchdog on the goggles did not start, so this run stopped before anything was "
        + "installed; the lines above say whether SELinux reads enforcing again"
    static let refusedWhilePermissive = "the goggles refused the watchdog file in /data/local/tmp even with SELinux "
        + "permissive; nothing else was copied"
    static let receiverLeft = "The receiver on the goggles did not end: switch the goggles off and on to end it. If this program "
        + "ran with --goggles-buttons before, the goggles buttons may stay held until then."

    static let analogNoAnswer = "the goggles did not answer the read-only check for Analog FPV (tinkerglass)"
    static let analogInMemory = "Analog FPV may still run on the goggles until they are switched off. Switch the goggles "
        + "off and on, then press Check my goggles and start again."
    static let analogInstalled = "Analog FPV is installed, and this program cannot check it from here, so the PC screen did not "
        + "start. Nothing was changed on the goggles."
    static let analogInstalledUninstall = "Analog FPV is installed, and this program cannot check it from here, so the receiver "
        + "files were not removed. Nothing was changed on the goggles."
    static let chargerBoot = "These goggles were switched on by charging, not with the power button, so the PC screen did not "
        + "start. Switch them off, then on with the power button, and start again. Nothing was changed on the goggles."
    static let chargerBootUninstall = "These goggles were switched on by charging, not with the power button, so the receiver "
        + "files were not removed. Switch them off, then on with the power button, and start again. "
        + "Nothing was changed on the goggles."
}
