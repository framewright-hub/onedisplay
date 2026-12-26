# Changelog

Versions follow the app's version number. Dates are the days the versions were finished.

## 0.21.0

26 December 2026.

- **Internet** now sits next to Window Snapping in the menu bar panel. See live traffic and one minute of download and upload charts.
- Open Internet and choose **Start test** to check download, upload and idle latency with macOS networkQuality. Tests can use significant data. Cancel or repeat at any time.
- The Wi-Fi name is optional. Only showing it needs Location Services permission. The panel is available in all six interface languages.

## 0.20.0

5 December 2026.

- **Languages.** The interface is now available in English, Polish, German, Dutch, Japanese and Finnish.
- OneDisplay follows the language of macOS by default. Choose another one under Settings, in Appearance in the main window, or in the General tab of the settings window; the change applies at once.
- Country themes and built in layouts are shown under their local names.
- Command line output stays in English.

## 0.19.0

4 December 2026.

- **Updates install from inside the app.** When a newer version is found, a window shows what is new with an **Install and Relaunch** button.
- OneDisplay downloads the release, checks its checksum and that it is signed by the same developer, replaces itself and restarts. Settings, layouts and palettes are kept.
- The update window also opens on its own after the daily automatic check finds a new version.
- `onedisplay update install` does the same from the terminal.

## 0.18.0

4 December 2026.

- Two new premium palettes: Burgundy Cream (deep burgundy with cream silk and red blossoms) and Lavender Royal (pale lavender with royal purple silk and lavender sprigs).

## 0.17.0

4 December 2026. First public release.

- Update check against GitHub releases: once a day and on request, with a button that opens the release page. Nothing is downloaded or installed automatically.
- `onedisplay update` command.
- Release packaging: `scripts/release.sh` builds the zip and its checksum.
- Licence: Apache License 2.0 with a NOTICE file.

## 0.16.0

- Country themes: Finland, the Netherlands and Japan.

## 0.15.0

- Country theme: Germany.

## 0.14.0

- Country theme: Poland.

## 0.13.2

- The sidebar of the main window folds to icons with a smooth animation.

## 0.13.1

- Brightness keys are taken over when the option is on, so the app's own level indicator shows instead of the system one.

## 0.13.0

- Saved snapping layouts can be edited and updated in place.
- Adjustable step for the brightness keys.
- Text over bright parts of illustrated backgrounds stays readable.
- Country themes begin with the United States.

## 0.12.0

- Main window with a sidebar and a tabbed settings window.
- Window snapping: zones, seven layouts, Shift + drag, Control + Option + arrow keys, profiles per display and per Desktop.
- Layout creator with templates, splits and draggable dividers.
- Level indicator in the centre of the screen, in the active palette.
- Adjustable step for the volume keys, 1 percent by default.
- Custom palette with a built in colour picker (HEX, RGB, CMYK).
- Premium palettes with illustrated backgrounds: Midnight Luxe, Sage Serenity, Burgundy Elegance, Ocean Blue.
- New app icon and menu bar icon.

## 0.7.2

- First version kept in version control: brightness and volume over DDC, resolution and refresh rate, HDR, input source, media keys, optimal setup, six colour palettes, Liquid Glass panel that slides in from the right, `onedisplay` command.
