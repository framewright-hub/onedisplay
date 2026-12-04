# Installing OneDisplay

## 1. Download

Get `OneDisplay-<version>.zip` from the [latest release](https://github.com/framewright-hub/onedisplay/releases/latest).

To check the download, compare its checksum with the SHA-256 value in the release notes:

```bash
shasum -a 256 ~/Downloads/OneDisplay-*.zip
```

## 2. Move it to Applications

Double click the zip in Finder and drag **OneDisplay.app** into the **Applications** folder.

## 3. First launch

OneDisplay is free and open source and is not notarised by Apple, so macOS asks you to confirm the first launch.

1. Open OneDisplay. macOS says it cannot verify the app. Click **Done**.
2. Open **System Settings → Privacy & Security** and scroll down to the Security section.
3. Click **Open Anyway** next to the message about OneDisplay, then confirm with your password or Touch ID.

This is needed once. On macOS 14 you can instead hold Control, click the app in Finder and choose **Open**.

The same from the terminal, without the dialogs:

```bash
xattr -dr com.apple.quarantine /Applications/OneDisplay.app
```

```bash
open /Applications/OneDisplay.app
```

OneDisplay lives in the menu bar: look for the small ultrawide monitor icon near the clock. It has no Dock icon until you open its main window.

## 4. Permissions

OneDisplay works without any permission for brightness, volume, resolution, refresh rate, HDR, input and themes.

Two features need **Accessibility**, and macOS asks only when you switch them on:

- media keys controlling the monitor (Keys and Startup),
- window snapping.

When asked, open **System Settings → Privacy & Security → Accessibility** and switch OneDisplay on. macOS describes this permission as control of the computer; OneDisplay uses it to read the volume and brightness keys and to move and resize windows, nothing else. The source code is in this repository.

If a feature stops working after an update, switch OneDisplay off and on again in that list.

## 5. Start at login

Open the panel, click **Settings** and tick **Launch at login**.

## 6. The `onedisplay` command (optional)

The app doubles as a command line tool. Add a small launcher to a folder on your PATH:

```bash
mkdir -p ~/.local/bin && printf '#!/bin/sh\nexec /Applications/OneDisplay.app/Contents/MacOS/OneDisplay "$@"\n' > ~/.local/bin/onedisplay && chmod +x ~/.local/bin/onedisplay
```

Use a launcher script like this one rather than a symbolic link, so the command shares its settings with the app. If `~/.local/bin` is not on your PATH yet, add `export PATH="$HOME/.local/bin:$PATH"` to `~/.zshrc`. Then:

```bash
onedisplay list
```

## Updating

OneDisplay checks GitHub for a newer release once a day (switch it off in Updates if you prefer) and whenever you press **Check now**.

When a new version exists, a window shows what is new. Click **Install and Relaunch**: OneDisplay downloads the release, checks its checksum and that it is signed by the same developer as the copy you run, replaces itself and starts again. Your settings, layouts and palette are kept, and so is the Accessibility permission.

Versions 0.17.0 and 0.18.0 cannot install updates themselves: download the latest release once by hand, as in steps 1 to 3.

If you built OneDisplay yourself, your copy carries your own signature and refuses the published release. Update from the source instead.

To update by hand at any time: quit OneDisplay, replace the app in Applications with the new one and open it.

## Uninstalling

1. Quit OneDisplay and untick Launch at login first.
2. Move **OneDisplay.app** from Applications to the Bin.
3. Optional clean up of settings and the command:

```bash
defaults delete cloud.framewright.onedisplay
```

```bash
rm -f ~/.local/bin/onedisplay
```

## Troubleshooting

**"OneDisplay is damaged and can't be opened."** The download flag is still on the app. Run the `xattr` command from step 3.

**No brightness or volume control on an external monitor.** Run `onedisplay list`. If it says `DDC not responding`:
- switch on DDC/CI in the monitor's own menu,
- connect the monitor directly; many docks, hubs and some HDMI adapters do not pass DDC,
- try another port or cable (DisplayPort and USB-C are the most reliable),
- TVs often do not support DDC at all. OneDisplay then falls back to software dimming.

**The brightness slider does nothing with HDR on.** With HDR on, macOS controls the brightness of the monitor itself. OneDisplay uses the system control in that case, so the keys and the slider follow macOS.

**Volume keys still change the Mac's volume.** Switch on "Volume keys control the monitor" in Keys and Startup and grant Accessibility. The keys are taken over only while sound really goes to the monitor over HDMI or DisplayPort.

**Shift + drag does not show zones.** Switch on window snapping and check that OneDisplay is on in the Accessibility list. If another window manager is running, the two may compete for the same shortcuts.

**The screen flickers after a mode change.** Open Optimal Setup and apply it. It selects the monitor's native timing.

**Something else.** Open an issue and include the output of `onedisplay list`, your macOS version and the monitor model.
