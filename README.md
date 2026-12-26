<p align="center">
  <img src="docs/media/icon.png" width="128" alt="OneDisplay icon">
</p>

<h1 align="center">OneDisplay</h1>
<p align="center">by Framewright</p>

<p align="center">
A free menu bar app for macOS that puts your displays one click away:<br>
brightness and volume of external monitors, resolution, refresh rate, HDR, input source, media keys and window snapping.
</p>

<p align="center">
  <a href="https://github.com/framewright-hub/onedisplay/releases/latest"><b>Download the latest release</b></a>
  · <a href="docs/INSTALL.md">Installation guide</a>
  · <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <a href="docs/media/onedisplay-demo.mp4"><img src="docs/media/demo-preview.gif" width="760" alt="OneDisplay demo: the panel slides in from the menu bar"></a><br>
  <sub>A 90 second tour: <a href="docs/media/onedisplay-demo.mp4">watch the film</a> (English, with captions).</sub>
</p>

## What it does

| | |
|---|---|
| **Brightness** | Dims external monitors over DDC/CI. Uses the system control where macOS can dim the display itself (built in panels, HDR monitors) and software dimming when a monitor does not answer DDC. |
| **Volume and mute** | For monitor speakers, which macOS cannot control over HDMI or DisplayPort. |
| **Resolution and refresh rate** | Modes in the panel's native aspect ratio, favourites on top, a separate refresh rate menu. The monitor's native timing is always preferred. |
| **HDR** | One switch. |
| **Input source** | DisplayPort, HDMI, USB-C. |
| **Optimal setup** | Finds the native resolution, the highest refresh rate and HDR support, shows what differs and applies it on request. |
| **Media keys** | Volume and brightness keys control the monitor, in a step you choose: 1, 2 or 5 percent, or the classic 16 steps. The level indicator appears in the centre of the screen in your palette. |
| **Window snapping** | Hold Shift while dragging a window to drop it into a zone, or move the front window with Control + Option + arrow keys. Seven layouts plus your own from the layout creator, saved per display and per Desktop. |
| **Themes** | Six colour palettes, six premium palettes with illustrated backgrounds, six country themes and one palette of your own with a built in colour picker (HEX, RGB, CMYK). |
| **Languages** | English, Polish, German, Dutch, Japanese and Finnish. Follows macOS, or pick one in Settings. |
| **Command line** | `onedisplay` for scripts and shortcuts. |

No virtual screens, no streaming, no account, no licence key.

## Screenshots

![Panel with quick settings](docs/screenshots/panel-settings.png)

![Main window](docs/screenshots/main-displays.png)

![Window snapping and the layout creator](docs/screenshots/main-snapping.png)

![Premium palettes: Midnight Luxe, Sage Serenity, Burgundy Elegance, Ocean Blue, Burgundy Cream, Lavender Royal](docs/screenshots/themes-palettes.png)

![Country themes: United States, Poland, Germany, Finland, Netherlands, Japan](docs/screenshots/themes-countries.png)

## Requirements

- A Mac with Apple Silicon.
- macOS 14 or later. Liquid Glass is used on macOS 26 and later, older systems get a tinted material.
- For brightness, volume and input control: an external monitor that answers DDC/CI. Most monitors do; some TVs, docks and adapters block it.

OneDisplay is developed and used daily on macOS 27. Older systems down to macOS 14 are supported by the code but have not been tested yet. Reports are welcome.

## Install

1. Download `OneDisplay-<version>.zip` from the [latest release](https://github.com/framewright-hub/onedisplay/releases/latest).
2. Unzip it and move **OneDisplay.app** to **Applications**.
3. Open it. The first time, macOS stops the app because it is not notarised by Apple:
   open **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to OneDisplay, then confirm.
4. A small ultrawide monitor icon appears in the menu bar. Click it.

Prefer the terminal? This removes the download flag so the app opens straight away:

```bash
xattr -dr com.apple.quarantine /Applications/OneDisplay.app
```

The [installation guide](docs/INSTALL.md) covers permissions, the `onedisplay` command, updating, uninstalling and troubleshooting.

## Permissions and privacy

- OneDisplay asks for one permission, **Accessibility**, and only when you switch on media keys or window snapping. macOS needs it to let an app read keys and move windows. Everything else works without it.
- The Internet tile reads local interface counters. Open it for the last minute of traffic (KB/s or MB/s). This includes local transfers. The chart and last test result stay in memory.
- **Start test** runs macOS `networkQuality`. It transfers data to and from Apple's test service and can use substantial bandwidth on metered networks. The live reading includes other traffic. The final result shows download and upload in Mb/s and idle latency in milliseconds when available.
- **Show Wi-Fi name** optionally requests Location Services permission to read the network name. OneDisplay does not request coordinates. The test works without permission.
- Update checks contact GitHub once a day and when you press Check now. Downloads start when you choose to install an update. Automatic checks can be disabled in Updates.
- No analytics, no account, no telemetry.

## Using it

- **Panel**: click the menu bar icon. The panel slides in from the right with sliders and tiles for the selected display. Settings, Updates and Window Snapping open as a quick pane beside it. Click outside or press Esc to close.
- **Main window**: the button in the top right corner of the panel. All displays, optimal setup, window snapping with the layout creator, appearance, keys and startup, updates. The sidebar folds to icons.
- **Settings window**: Command + comma.

Window snapping shortcuts:

| Keys | Action |
|---|---|
| Shift + drag | Show the zones and drop the window into one |
| Control + Option + ← → ↑ ↓ | Move the front window to the next zone |
| Control + Option + Return | Fill the screen |

Command line (the [installation guide](docs/INSTALL.md) shows how to add the `onedisplay` command):

```text
onedisplay list                      displays, mode, brightness, volume
onedisplay brightness [0-100]        read or set brightness
onedisplay volume [0-100]            read or set monitor volume
onedisplay mute on|off               mute the monitor speakers
onedisplay input <code>              15 DP1, 16 DP2, 17 HDMI1, 18 HDMI2, 27 USB-C
onedisplay modes                     available resolutions and refresh rates
onedisplay mode 3440x1440[@240] [hidpi]
onedisplay hdr [on|off]              read or switch HDR
onedisplay optimal [apply]           show or apply the recommended setup
onedisplay snap <command>            status, layouts, left, right, up, down, fill, zone <n>
onedisplay update [install]          check GitHub for a newer release, or install it
```

## Build from source

Command Line Tools are enough, Xcode is not required.

```bash
git clone https://github.com/framewright-hub/onedisplay.git
```

```bash
cd onedisplay && ./scripts/build-app.sh --install
```

`build-app.sh` builds `build/OneDisplay.app`; with `--install` it copies the app to `/Applications`, adds the `onedisplay` command to `~/.local/bin` and launches it. `scripts/release.sh` packs a release zip with its checksum.

A build without a signing identity is ad hoc signed, and macOS then treats every rebuild as a new app, so the Accessibility permission has to be granted again each time. Run `./scripts/setup-signing.sh` once to create a local self signed identity in its own keychain; your builds keep the permission after that.

## Known limitations

- Apple Silicon only. Intel Macs talk to monitors in a different way that is not implemented.
- The app is not notarised by Apple, hence the extra step on first launch.
- DDC, HDR switching and Desktops use private system functions. A major macOS update can break them until the app is updated.
- With HDR on, macOS controls the brightness of an external monitor itself; OneDisplay then uses the system control.
- Windows cannot be moved between Desktops.
- The snapping shortcuts are fixed for now.

See the [roadmap](docs/ROADMAP.md) for what is planned.

## Code layout

| File | Contents |
|---|---|
| `Sources/CPrivate` | Declarations of the private IOKit functions used for DDC |
| `DDC.swift` | DDC/CI packets, VCP reads and writes |
| `Builtin.swift` | System brightness, audio output, HDR |
| `Displays.swift` | Display model, modes, favourites, optimal setup |
| `MediaKeys.swift`, `HUD.swift` | Media keys and the level indicator |
| `Snapping.swift`, `SnappingViews.swift`, `LayoutEditor.swift` | Window snapping, zones, layout creator |
| `Theme.swift`, `ThemeEditor.swift` | Palettes, country themes, the custom palette editor |
| `App.swift`, `Panel.swift`, `MainWindow.swift` | Menu bar item, panel, main window, settings |
| `Updater.swift` | Update check, the update window and the verified install |
| `Localization.swift`, `Strings.swift` | Interface languages and their translations |
| `CLI.swift` | Command line mode |

View state lives in observable objects rather than `@State`, because the compiler shipped with Command Line Tools lacks the SwiftUI macro plugin.

## Contributing

Bug reports and pull requests are welcome, see [CONTRIBUTING.md](CONTRIBUTING.md). When you report a problem with a monitor, include the output of `onedisplay list`.

## Licence

OneDisplay is free. You may use, change and share it under the [Apache License 2.0](LICENSE), as long as the [NOTICE](NOTICE) file and the "by Framewright" credit stay with it.

The illustrated backgrounds and the icon were generated for this project and are covered by the same licence. The names OneDisplay and Framewright and the icon identify the original project; please give a changed version its own name and icon.

## Acknowledgements

OneDisplay stands on what the community has documented about DDC on Apple Silicon, with thanks to the authors of MonitorControl. Window snapping was shaped by looking at DeskJig, Zones and Setpiece. No code from these projects is included.

<p align="center"><sub>OneDisplay by <a href="https://framewright.cloud">Framewright</a></sub></p>
