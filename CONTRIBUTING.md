# Contributing

Thank you for helping with OneDisplay.

## Reporting a problem

Open an issue and include:

- the OneDisplay version (bottom of the panel) and your macOS version,
- the Mac model and how the monitor is connected (port, cable, dock or adapter),
- the monitor model,
- the output of `onedisplay list`,
- what you did, what you expected and what happened.

## Building

Command Line Tools are enough:

```bash
./scripts/build-app.sh --install
```

Run `./scripts/setup-signing.sh` once so the Accessibility permission survives your rebuilds.

Useful checks before a pull request:

```bash
onedisplay snap selftest
```

```bash
onedisplay colortest
```

The app can capture its own windows, which helps to show a visual change in a pull request:

```bash
ONEDISPLAY_SNAPSHOT=/tmp/panel.png ONEDISPLAY_THEME=ocean-blue build/OneDisplay.app/Contents/MacOS/OneDisplay window
```

## Translations

Interface texts go through `L("English text")`. The translations live in `Sources/OneDisplay/Strings.swift`, one row per text
with Polish, German, Dutch, Japanese and Finnish in that order. After adding or changing a text, run the check; it fails when
a text has no complete row or a placeholder is missing:

```bash
python3 scripts/check-l10n.py
```

To see a language without changing your settings:

```bash
ONEDISPLAY_LANG=de ONEDISPLAY_SNAPSHOT=/tmp/panel.png build/OneDisplay.app/Contents/MacOS/OneDisplay window
```

Corrections from native speakers are very welcome.

## Code notes

- Swift 5 mode, SwiftPM, no Xcode project.
- No `@State`: the compiler in Command Line Tools lacks the SwiftUI macro plugin. Keep view state in observable objects such as `PanelState`.
- The interface and the code are in English.
- Private system functions are declared in `Sources/CPrivate`. Keep new ones there and guard their use.
- Keep changes focused; one topic per pull request.

## Licence of contributions

By sending a pull request you agree that your contribution is licensed under the Apache License 2.0, like the rest of the project.
