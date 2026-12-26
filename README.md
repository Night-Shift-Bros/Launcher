# Night Shift Bros

[**Download the launcher for Windows x64**](https://github.com/Night-Shift-Bros/Launcher/releases/latest/download/NightShiftLauncher-win-Setup.exe) · [All releases](https://github.com/Night-Shift-Bros/Launcher/releases)

1. Install Night Shift Bros and open **Discover**. Choose **Add to library**.
2. Select **Install** and then **Play**. The gear button changes the destination for new installations.
3. Open the launcher or select **Refresh** to check for releases. Close a game before updating it. **Update and restart** updates the launcher itself.

No player account is required. Installed games remain playable offline. A first download needs internet access. This build has no paid Windows publisher certificate. Keep your Windows protections enabled.

| Game | Availability |
| --- | --- |
| The Village | English demo for Windows x64 |
| Kepler | Coming soon. You can already add it to your library. |

## For studio publishers

Players only need the installer. Publishers use the repository's [PowerShell release tool](Publish.ps1) with GitHub CLI on Windows and write access to this repository. Open a terminal in a trusted checkout of the catalog branch. Keep game builds and signing keys outside the checkout.

For Kepler, run `.\Publish.ps1 -Game kepler -Setup` once. Send only the printed public key to Floveet through the agreed private Issue. Wait for key approval before your first release. Your private key is protected by Windows on this PC.

After approval of the build, use your own version, ZIP path and exact path to the executable inside the ZIP. A nested executable could look like `Kepler/Kepler.exe`.

```powershell
.\Publish.ps1 -Game kepler -Version 0.1.0 -Zip D:\Builds\Kepler.zip -Exe Kepler.exe
```

This publishes the ZIP publicly. Include only the files needed to play, including licenses. Use a simple ZIP filename without spaces, under 2 GiB. Never upload secrets, source trees or development folders.

The tool verifies the public download before changing the catalog. Check the game in the launcher with **Refresh**. A new version may take a few minutes to appear. If an upload is interrupted, retry with the exact same version and files. If a version conflicts, stop and check the existing release. Keep older releases available.

The launcher, The Village and Kepler each have an independent signed catalog entry. Use the publishing tool for updates so that the latest installer link continues to point to the launcher.
