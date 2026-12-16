# Cadence

Open Cadence.app, then hover at the top center of the built-in display. When idle, the island offers shortcuts to installed players. During playback, hover for controls, drag the timeline to seek, click the cover to activate the player, or use the pin to keep it expanded. The waveform menu in the macOS menu bar includes Hide Island, Silent Preview and Quit. Exit preview from the menu or click its cover. Preview uses simulated tracks and never sends commands to your music player.

Cadence uses the current macOS Now Playing session. Browsers, videos and podcasts may take over that session. Players determine which data and controls are available. Animated bars indicate playback, not measured sound levels. The app records no audio. Only opt-in lyric searches use the network. It does not install a login item.

## New in 1.2

- With the pointer over a playing or paused track, swipe left with two fingers for next or right for previous. Slide up or down to adjust the default output volume. Fixed-volume outputs may need their own controls. Preview simulates volume locally. Haptics follow the Trackpad Haptics setting.
- Show Track Changes expands the island for 2.4 seconds. Moving into it opens the controls. Turn this off in the waveform menu for privacy during screen sharing.
- When AirPods become the active Bluetooth output, Cadence shows the available battery readings. Use AirPods Battery in the menu to refresh. macOS may request Bluetooth access. These readings use optional private IOBluetooth properties. The case may be asleep or stale. Silent Preview uses example readings.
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
