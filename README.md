# Night Shift Bros

[**Download the launcher for Windows x64**](https://github.com/Night-Shift-Bros/Launcher/releases/latest/download/NightShiftLauncher-win-Setup.exe) · [All releases](https://github.com/Night-Shift-Bros/Launcher/releases)

1. Install Night Shift Bros and open **Discover**. Choose **Add to library**.
2. Select **Install** and then **Play**. The gear button changes the destination for new installations.
3. Open the launcher or select **Refresh** to check for releases. Close a game before updating it. **Update and restart** updates the launcher itself.

No player account is required. Installed games remain playable offline. A first download needs internet access. This build has no paid Windows publisher certificate. Keep your Windows protections enabled.

| Game | Availability |
| --- | --- |
| Kepler | Coming soon. You can already add it to your library. |
| The Village | English demo for Windows x64 |

## My Library

Discover and My Library list games A–Z. Select a game in the sidebar for its description, install or play controls and latest dated update. Choose **All notes** for that game’s full in-app history. The launcher remembers the last game you selected on this PC.

The Village includes four screenshots and a 15-second French teaser. Select a thumbnail to open the viewer. Use the arrow keys to browse, Space to pause or resume the teaser and Esc to close. The gallery works offline.

## Patch notes

Open **Patch notes** for the newest updates first. Choose **Kepler**, **The Village** or **Launcher** to filter them. The Patch notes link beside each release date opens that game’s history. Dates use the publication time from GitHub in your local time zone.

The launcher shows five releases at a time and saves up to 20 per product for offline reading. [Browse the full release archive](https://github.com/Night-Shift-Bros/Launcher/releases) for earlier versions.

## For studio publishers

Players only need the installer. Publishers use the repository's [PowerShell release tool](Publish.ps1) with GitHub CLI on Windows and write access to this repository. Open a terminal in a trusted checkout of the catalog branch. Keep game builds and signing keys outside the checkout.

For Kepler, run `.\Publish.ps1 -Game kepler -Setup` once. Send only the printed public key to Floveet through the agreed private Issue. Wait for key approval before your first release. Your private key is protected by Windows on this PC.

Already approved? Keep using the same Windows account and key. Each team can publish its own page and release its game independently. A page may go live before a game is available.

### Publish a game page

From the `catalog` branch, run `git pull --ff-only origin catalog`. On first use, make a dedicated folder outside this checkout and copy [Page.example.json](Page.example.json) into it as `page.json`. Replace the example with your English text in UTF-8. Use one line per field.

| Field | What players see | Maximum characters |
| --- | --- | --- |
| `subtitle` | Genre and style | 36 |
| `description` | Who you play, what you do and what makes it fun | 210 |
| `facts` | Language, length or other details. Use `""` to omit | 44 |

Optionally put these files beside `page.json`. Include only material approved for public release. Check the media for personal information and embedded metadata.

- `cover.png` or `cover.jpg` supplies the artwork. Use a landscape image with the subject toward the right. Omitting it uses the built-in cover.
- `shot1.png` through `shot4.png` are ordered gameplay screenshots. JPG also works. Use one file per slot, up to 5 MiB per image, 4,096 pixels per side and 9 megapixels.
- `trailer.mp4` is optional. Use H.264 and a maximum of 32 MiB.

Preview the text and file list locally. This command uploads nothing.

```powershell
.\Publish.ps1 -Game kepler -Page D:\KeplerPage
```

With the game owner's approval, publish the entire page to this **public** repository.

```powershell
.\Publish.ps1 -Game kepler -Page D:\KeplerPage -PublishPage
```

Keep your local folder for future edits. Each publication replaces the full page, so keep every screenshot and trailer you still want displayed. Old files remain in public Git history. Repeating an unchanged publication has no effect. If a concurrent update interrupts publication, pull again and check the page before retrying. The Village uses the same commands with `-Game the-village` and its own key.

On Windows, update the launcher to **1.2.2** or later once. Reopen it or choose **Refresh**. Allow a few minutes for GitHub to serve the new files, then select the game in **My Library**. The launcher checks the signature and downloads the media for offline use. A failed transfer keeps the previous complete page. Trailers only play on request. Further page edits need no new installer, game release or version number.

### Publish a Windows build

The first release enables installation and displays dated notes on the library page.

Before each release, run `git pull --ff-only origin catalog`. Create a UTF-8 `notes.md` or `notes.txt` outside the checkout. Start with a short heading, then list player-facing changes with a dash per line. Use up to 1,600 bytes and 18 lines. Leave the date and version to the publisher.

Example notes for a game update

```text
Clearer menus
- Added a larger text option.
- Fixed a missing label when returning to the main menu.
```

Have the developer approve the ZIP and notes together. Use the actual new version, paths and executable name. A nested path could look like `Kepler/Kepler.exe`.

```powershell
.\Publish.ps1 -Game kepler -Version 0.1.0 -Zip D:\Builds\Kepler.zip -Exe Kepler.exe -NotesFile D:\Builds\notes.md
```

This publishes the ZIP and patch notes publicly on GitHub. The same notes and GitHub publication time appear in the signed catalog. Include only the files needed to play, including licenses. Use a simple ZIP filename without spaces, under 2 GiB. Never upload secrets, source trees or development folders.

The tool verifies the public download before changing the catalog. Check the game in the launcher with **Refresh**. A new version may take a few minutes to appear. If an upload is interrupted, retry with the exact same version, ZIP and notes. If a version conflicts, stop and check the existing release. Keep older releases available.

The launcher, The Village and Kepler each have an independent signed catalog entry. Use the publishing tool for updates so that the latest installer link continues to point to the launcher.
