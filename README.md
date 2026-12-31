# Cadence

**Looking for the combined app?** [Drift 0.9.0](Drift/) brings the notch player, Dock, search and focus controls together. Run `cd Drift && ./build.sh` to build it. The standalone Cadence player remains at the repository root. Quit Cadence before enabling Drift’s island.

Open Cadence.app, then hover at the top center of the built-in display. When idle, the island offers shortcuts to installed players. During playback, hover for controls, drag the timeline to seek, click the cover to activate the player, or use the pin to keep it expanded. The waveform menu in the macOS menu bar includes Hide Island, Silent Preview and Quit. Exit preview from the menu or click its cover. Preview uses simulated tracks and never sends commands to your music player.

Cadence uses the current macOS Now Playing session. Browsers, videos and podcasts may take over that session. Players determine which data and controls are available. Animated bars indicate playback, not measured sound levels. The app records no audio. Only opt-in lyric searches use the network. It does not install a login item.

## New in 1.4

- Click the animated bars on the right, the idle audio icon, or the menu bar’s **Audio Output** submenu. Pick an available output to change the Mac’s default sound output. Connect Bluetooth devices in macOS first. Silent Preview leaves real output settings alone.
- The checked output has its own **Fine Volume**, **Volume Gestures** and **Show on Connect** settings. They follow the Core Audio device identifier, even if two devices have the same name. The old Fine Volume setting is the initial default. No volume is restored on switching.
- Output details show the physical PCM stream’s reported bit depth and rate when available, otherwise the nominal rate. These cannot establish the source recording’s quality or the wireless codec.
- **Notch Alignment** adjusts center, width and height for this display. Reset This Display returns to automatic sizing. Changes take effect without restarting.
- **Focus Mode** suppresses hover, track and connection expansions until turned off. Click the cover to open manually. Volume gestures still work when enabled.
- Cadence rechecks the pointer on movement and after Spaces changes without polling. Pinned playback stays expanded, while unpinned playback collapses at a desktop switch.

## Controls introduced in 1.3

- Hold Option while scrolling for slower volume adjustment, or enable Fine Volume in the waveform menu to keep it on. Fine mode uses three times the finger travel per percentage point. Actual steps depend on the device. No gain or volume changes are made on connection.
- Choose Audio Output to see the current system output. USB DACs show their nominal sample rate when available. This is the device setting, not an indication of track quality. A player using a separate exclusive output may differ. Use the DAC control if macOS cannot set the volume.
- Cadence anchors to the full screen edge, shortens hover delays and updates the volume bar without smoothing successive changes.

## Gestures and notifications

- With the pointer over a playing or paused track, swipe left with two fingers for next or right for previous. Slide up or down to adjust the default output volume. Fixed-volume outputs may need their own controls. Preview simulates volume locally. Haptics follow the Trackpad Haptics setting.
- Show Track Changes expands the island for 2.4 seconds. Moving into it opens the controls. Turn this off in the waveform menu for privacy during screen sharing.
- When the active output changes, Cadence identifies the device. Bluetooth earbuds show battery levels when macOS exposes them, otherwise the Bluetooth connection and available sample rate. Use Audio Output in the menu to refresh. macOS may request Bluetooth access. These readings use optional private IOBluetooth properties. The case may be asleep or stale. Silent Preview uses example readings.
- Click the speech bubble for synced lyrics. Enable Lyrics allows Cadence to send title and artist to https://lrclib.net/api/search when lyrics are visible. Artist, song and duration are matched locally. Use the menu to revoke access. The last few results stay in memory until quit. Preview lyrics are local.
- Cadence listens for output changes instead of polling. The meter animates on Core Animation layers. The lyric clock sleeps until the next cue. The seek bar pauses its timeline while collapsed.

## Player controls

- Click the title to copy the track and artist. Hover over the title to see full metadata.
- Click the time on the right to switch between total and remaining time. Cadence remembers this choice.
- Click the source label or cover to return to the player. In preview, either exits preview.
- On supported trackpads, Cadence requests a light tick on hover expansion, pinning, copying, and seeking, and a firmer click on playback controls. Toggle Trackpad Haptics in the waveform menu.
- The expanded player uses a horizontal layout. Reduce Motion in macOS disables the expanding spring and animated bars.

## Build on this Mac

Run `./build.sh` with Apple Command Line Tools and the macOS 26 SDK. Output is an ad-hoc signed app for the build machine's architecture, targeting macOS 14+. Quit Cadence before rebuilding. Run `bash test-adapter.sh` from a desktop session with other media stopped. It briefly publishes silent test metadata, checks the connection, exercises preview controls and saves compact, expanded and reopened window captures under build/.

## Dependency

Vendor/adapter contains the source, script and BSD license of [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter/tree/9e9dcbe4f05e322a35e818c256b3e960c3a74f28). The build compiles it locally. It uses system Perl and Apple's private MediaRemote framework. OS updates may affect compatibility. The license is included in the built app's Resources.
