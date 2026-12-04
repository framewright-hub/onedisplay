# Roadmap

Where OneDisplay is heading. Nothing here is a promise or a date.

## Next

- Configurable shortcuts for window snapping, with a check for clashes with other window managers.
- A choice for media keys that needs no Accessibility permission: custom global shortcuts.
- Layered app icon, so the system can apply its own glass treatment.
- Homebrew cask.
- More country themes.

## Later

- Named workspaces that restore a whole arrangement of apps and windows.
- Developer ID signing and notarisation, which would remove the extra step on first launch and allow in-app updates.

## Not verified yet

Help with testing these is welcome:

- macOS 14 and 15 (the app is developed on macOS 27),
- several external monitors at once, and an iPad used as a display,
- monitors connected through docks and adapters.

## Technical notes

- The DDC checksum always starts from `0x6E ^ 0x51`, for reads as well as writes.
- Brightness keys are ordinary key events (key codes 144 and 145), not media keys like volume.
- A monitor can offer several variants of one resolution and refresh rate. OneDisplay picks the one the system flags as default; a non native variant can cause visible flicker.
- macOS does not show its own level indicator on request, so OneDisplay draws one.
