# Drift 0.9.0

A compact macOS companion inspired by [Smooth](https://github.com/fursonek/smooth). The local build targets Apple silicon and macOS 14+. Open Drift.app. The wave in the menu bar is always available, even with the bar hidden.

## Build from this repository

From the repository root, run `cd Drift && ./build.sh` with Apple Command Line Tools and the macOS 26 SDK. Open `Drift.app` from that folder. The relative `Vendor` link shares the existing [media adapter](../Vendor/adapter/) and its license with Cadence. Keep the repository layout intact.

## Search

Enable ⌘Space under Behavior for a new installation. Command Space opens a separate search window slightly above the center of the display under your pointer. It leaves the auto-hidden bar tucked away. Clicking the magnifier aligns the panel with the launcher. On the default layout this puts the panel’s left edge over the Dock’s left edge. Arrow keys navigate. Return opens, Command Return reveals a file or application in Finder, and Escape closes.

Drift registers the shortcut while running and temporarily suspends Spotlight’s default binding using a private system API. A small recovery process restores the binding if Drift exits unexpectedly. This depends on the macOS version. To use Spotlight, turn off **Use ⌘Space for Drift search** in Settings → Behavior. Control Option Space is the default fallback. You can choose Control Shift Space in Behavior. Health shows shortcut conflicts.

- Use ⌘K or the ellipsis on a result to open Actions. Choose with arrows and Return. Available actions include opening a result, revealing it in Finder, copying its path, and pinning or unpinning apps.
- Select a file with the arrow keys and press Space to preview it. ⌘Y and the eye button also open Quick Look. Space or Escape returns to the same query. While typing normally, spaces remain part of the query.
- Search by app name or initials. Drift remembers the last eight apps opened through its search locally.
- Search local filenames in Desktop, Documents and Downloads using the macOS metadata index. Matches depend on indexing and file access. Turn this off in Settings → Behavior.
- Enter arithmetic such as `(42 + 8) * 15%` and press Return to copy the result.
- Enter `timer 15` or `task Buy milk` and press Return. Confirm to replace a running timer. Pause, resume or add five minutes from Home or click the time in the expanded island. Enable Resume timer on launch in Behavior to save its deadline.
- Enter `web Tokyo` to search Google in your browser or enter an HTTPS address. Network navigation requires selecting a result.
- Try Wi-Fi, Sound, Displays or Bluetooth for shortcuts into System Settings.

## Settings

Click the wave menu → Settings or the gear on Home. Adaptive glass uses the native system material on macOS 26 and later, with behind-window blur on older releases. Tint strength changes the color cast. Select Custom tint for fixed color and glass opacity. Reduce Transparency and Increase Contrast use solid surfaces. The bar does not take screenshots to adapt. Only the optional window previews need Screen Recording access.

The bar stays visible until you close the window. Appearance changes apply immediately. Adjust the bar size, widget and icon gaps, background and accent colors, and glass opacity. On smaller screens Drift limits the icon count before reducing the scale.

In Widgets, drag the dashed groups directly onto another widget on the bar, or reorder rows in the list. Toggle individual groups off to hide them. Close Settings or switch tabs to resume normal app dragging. Reset Appearance keeps widget order. Reset Widgets preserves appearance.

## Dynamic Island

Enable the island in Settings → Island. The black camera strip expands directly into the player. The island follows the bar’s accent and size. Choose Small, Medium or Large for an independent island size. Hover timing, motion and haptics follow Behavior settings.

When nothing is playing, open Music, Search, Clips or a 25-minute timer. During playback, click the track title to copy it, pin the island to keep it open, or use the wave button to open Home. Use Silent preview in settings to try the controls.

The island shares Drift’s playback listener. Quit the standalone Cadence app before enabling. Focus, track notices, time display, output preferences and per-display alignment are imported on first enable. Drift keeps separate settings thereafter. Network lyrics permission is never imported.

With Compact Home enabled, the bar keeps a Home button and countdown while the island handles music. Disable it under Dynamic Island to show both players. Hover at the notch to expand. Swipe sideways to skip or scroll vertically for volume. Option slows volume adjustments. Click the animated bars to switch audio outputs. Choose Dynamic Island from the wave menu for output options, Click to Expand, notch calibration, playback preview and lyrics permissions. Click to expand suppresses hover and track peeks. Bluetooth permission may be requested for headphone information.

## Behavior

Open the wave menu and select **Settings → Behavior**. Use **Widgets** to toggle CPU, memory, and unpinned apps. Set the hide delay, hover delay, icon limit, running app visibility, icon magnification, widget visibility and stats refresh interval. The Instant option removes the delay before the animation. Enable Reduce Motion to skip the animation too.

Hover over CPU or RAM to see the chip, core counts, recent CPU samples, estimated unified memory usage, compression, swap, disk space, battery and uptime. Memory usage is an estimate from VM page counters, so it can differ from Activity Monitor. The chart samples while the bar is visible. Hover over the date for a calendar, the central pill for playback controls, and apps for names and status.

## Bar and shortcuts

Move to the middle of the bottom edge to reveal the bar. On another screen, touch its center edge to bring the same bar across. With a fixed Apple Dock, use the edge immediately above it. Move away to hide after 120 ms by default. The wave menu includes manual hiding and a Tools submenu. Settings → Behavior includes automatic hiding, placement, motion and separate hover feedback. For quieter interaction, disable Hover haptics and set Hover delay to 0.5 s. System Reduce Motion also limits animations. Haptics depend on a compatible trackpad and system settings.

| Keys | Action |
| --- | --- |
| Control Option Space | Search installed apps. Use arrows and Return or click. |
| Control Option W | Switch apps. Grant Accessibility from Switch for individual windows. |
| Control Option H | Home with Now Playing, countdown, tasks and Mac shortcuts. |
| Control Option V | Search clipboard history. Click an item to copy, then use Command V. |
| Escape | Close the panel. Repeating its shortcut also closes it. |

Use Actions → Pin to bar on an app result, right-click a bar icon, or drag an app from Finder onto the magnifier. Drop an app onto another icon to pin it before that app. Extra apps remain in Switch or Launch. Click CPU for Activity Monitor, the date for Calendar or the middle pill for Home. Right-click the pill for playback controls. The waveform indicates playback and does not sample audio. The timer ends with a sound. By default it stops on quit.

## Dock replacement

Choose **Replace Apple Dock…** in the wave menu and confirm to enable it for this session. Drift saves the previous autohide and autohide-delay preferences, enables auto-hide, sets the reveal delay to 86,400 seconds and restarts your Dock. This hides the interface while retaining Apple's process and system features. The delay is an undocumented preference and behavior can change across macOS versions. Drift restores each preference only if its value still matches the one it applied.

Choose **Restore Apple Dock** or quit Drift to restore both values. A helper waits on a pipe to restore them if the main process crashes. Reopen Drift for recovery after a power loss. The replacement does not start automatically at login. Drift floats over windows on the primary display and leaves other macOS shortcuts intact.

## Privacy and resource use

- Live Window Previews is optional. Enable in Settings → Behavior and grant Screen Recording access, then restart Drift if prompted. Hover over a running app to see up to three on-screen windows, captured once by default or refreshed about twice a second with Refresh live enabled. Protected or minimized content may be unavailable. Clicking raises a matching window when Accessibility is enabled and a title matches, otherwise activates the app.
- Clipboard history is opt-in and remembers that choice. It retains up to 25 recent text, image and file entries in memory with a 12 MB payload limit. Marked transient and concealed items are skipped. Unmarked secrets can still appear. Clear or disable in Clips. Quitting clears the list. File entries reference the original file.
- Tasks and pins persist locally. No analytics or cloud sync. If you explicitly enable lyrics in the island, title and artist are sent to LRCLIB for synced lyrics. The bundled BSD-licensed MediaRemote adapter uses a local Perl process and private macOS APIs. Availability, artwork, seeking and controls depend on the active player and OS version. License included in Resources.
- Build with ./build.sh using Command Line Tools with the macOS 26 SDK. The app is ad-hoc signed. Rebuilds may require renewing permissions.

## Shortcuts and files

- Enter `>` for available actions or `@` for the window list. With no Accessibility access, Switch still works at the app level.
- Right-click the Switch button for the folder stack. It lists up to ten recent entries from the first 200 visible items. Change the folder there. The ellipsis opens Switch with overflow apps first.
- Drop local files on the island to stage up to 12 references. Drag them from the tray into another app. Clear removes references only. The tray expires 15 minutes after the last drop. Closing the island feature, locking the Mac or entering presentation mode discards the tray.
- The Essential, Focus and Studio layout buttons are on Appearance. Undo layout restores the captured layout from the settings session or before applying a preset. Export writes a skin JSON without personal data.

## Privacy and recovery

Privacy includes a presentation mode, history pause and expiry, source exclusions for apps that mark copied content, local data settings, search scopes, Bluetooth details and playback consent. Source filtering cannot guarantee exclusion of unmarked secrets. Presentation mode only affects Drift. Other apps and the macOS clipboard remain visible to their normal users.

Health shows shortcut and helper state, a local text report, opt-in login launch, retry playback and a restart into safe mode. To launch manually after quitting, use `open Drift.app --args --safe-mode`. Use the wave menu to restore macOS controls before switching versions.

## Verification

Run `Tests/run.sh` for parser replay, strict type-checking and a separate debug build. Add `--gui` for visual and interaction tests with a disposable Dock domain and no global shortcut registration. Use the debug binary with `--smoke --bench` for synthetic layout timing. For a separate release candidate, use `DRIFT_OUT=.build/candidate ./build.sh`. The normal build is local and ad hoc signed. Tests/distribute.sh is a separate, explicit Developer ID workflow that submits the signed candidate to Apple and requires signing credentials.
