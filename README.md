# Remember Chit
*You got the print right. Now what the Chit were those settings?*

**[Download the Mac installer (DMG)](Remember-Chit-0.7.0-r2.dmg?raw=true)** · [ZIP alternative](Remember-Chit-0.7.0.zip?raw=true) · [License](License.txt)

Keep a copy of your resin, print and advanced settings beside each CHITUBOX 2025 project. The Mac menu bar app tracks one folder and printer at a time.

## Try it with a test project

1. Open the DMG. Quit any earlier ChituRecall watcher and move the old app out of Applications. Follow the arrow to drag Remember Chit.app onto Applications, eject the disk image and launch it from Applications. This beta is ad hoc signed and unnotarized. macOS may block it.
2. Choose a folder and printer. To switch later, use **Remember Chit → Change Watch Folder…**. Subfolders are excluded.
3. In CHITUBOX click **Apply to Project**, then save a test project in that folder. Wait for **Remember Chit ✓** and check the filename in its menu.
4. Keep both files together. For example, double-click **Test.chitubox.printsettings** to restore settings for **Test.chitubox**. Review the values and choose **Restore Settings & Open Project**.

**Restore changes the shared printer profile.** Save open work first. If settings differ, the app requests a normal CHITUBOX quit and waits up to 60 seconds. Verify the printer and exposure before slicing. Only open trusted snapshots.

## If a snapshot is missing

Monitoring works while the app runs. It cannot recover earlier settings from a project alone. Check the selected printer, folder and recent save history. Use **Save Settings…** only after verifying the current values. Avoid copying projects into the monitored folder. Backups and previous automatic snapshots are under `~/Library/Application Support/ChituRecall/`.

## Build and test

On macOS with Swift and Xcode Command Line Tools, run `sh build.sh`. The app appears in `build/`. Run `sh build.sh --test` with CHITUBOX 2025 printer configurations already set up. Please report bugs in Issues with your macOS and CHITUBOX versions, printer and steps to reproduce. Omit personal files and account details.

## Credits

Original idea and product design by Jerry W. Jewell. Developed with OpenAI Codex. Independent utility, unaffiliated with CHITUBOX.

© 2026 Jerry W. Jewell. Free for personal and commercial use. No redistribution or resale without written permission.
