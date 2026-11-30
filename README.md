# HunterPlates

Enemy nameplates for hunters on **WoW: Forever 1.60.x**: a silver damage animation, a death animation, HP number and percent on the bar, and the range (Melee, Dead zone, Auto Shot range, Out of range) as the bar's border color or a label. Settings: `/hplates options`, or the game's Options → AddOns → HunterPlates.

## Install and keep it up to date

1. Download **[Update HunterPlates.bat](Update%20HunterPlates.bat)** (on that page: the download button at the top right of the file).
2. Double-click it. If Windows warns you about the file, click **More info**, then **Run anyway** (or just **Run**).
3. Done. It finds WoW: Forever, installs HunterPlates and checks for a new version every time you sign in to Windows. In the game, a new version loads at your next login or after `/reload`.

What it does on your PC: it keeps a copy of itself in `%LOCALAPPDATA%\HunterPlatesUpdater` and a shortcut "HunterPlates Updater" in your Startup folder. At each sign-in it downloads this repository's ZIP and copies the addon's files (`.toc`, `.lua`, `.xml`, `.md`, `.txt`) into `AddOns\HunterPlates`. It never runs anything it downloads. Its log is `%LOCALAPPDATA%\HunterPlatesUpdater\log.txt`.

## Turn the automatic updates off

Press **Win+R**, type `shell:startup`, press Enter and delete **HunterPlates Updater**. HunterPlates stays installed; to remove it too, delete the `HunterPlates` folder in your AddOns folder.

## Install by hand

**Code → Download ZIP**, then copy the `HunterPlates` folder from it to `World of Warcraft\_forever_\Interface\AddOns\`.

## More

- [HunterPlates/PATCHNOTES.txt](HunterPlates/PATCHNOTES.txt): what changed in each update, in plain words.
- [HunterPlates/GUIDE.txt](HunterPlates/GUIDE.txt): short guide for players.
- [HunterPlates/README.md](HunterPlates/README.md): everything the addon does, its commands and its history.
