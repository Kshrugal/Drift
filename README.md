# Drift

A floating bar for macOS. Launch apps, find files, control music, and check system stats without leaving your desktop.

![Drift bar with pinned apps, music, clipboard, system stats, and clock](docs/images/native.png)

Hover over the notch for playback controls. Swipe to skip tracks, scroll to adjust volume, or click the waveform to switch outputs.

<p align="center">
  <img src="docs/images/notch.png" width="480" alt="Drift’s expanded notch player showing Night Drive">
</p>

## Search and customize

Press **⌃⌥Space** to search. Open **Settings** from the wave menu to change the layout, colors, and widgets.

<p align="center">
  <img src="docs/images/search.png" width="46%" alt="Search panel with pinned and running apps">
  <img src="docs/images/settings.png" width="46%" alt="Appearance settings with glass, tint, and layout options">
</p>

## Build and run

Requires Apple silicon, macOS 14 or later, and Apple Command Line Tools with the macOS 26 SDK.

```sh
./build.sh
open Drift.app
```

[Shortcuts, setup, and privacy](GUIDE.md) · [Media adapter](Vendor/adapter/) · Inspired by [Smooth](https://github.com/fursonek/smooth)
