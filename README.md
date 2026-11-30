<p align="center">
  <img src="SimpleSTT/Resources/Assets.xcassets/AppIcon.appiconset/icon_256.png" width="128" alt="SimpleSTT icon">
</p>

# SimpleSTT

A small macOS menu bar app for dictation. Hold a shortcut, speak, release, and the text is typed where your cursor is. Speech is transcribed on your Mac, or by an OpenAI-compatible endpoint that you choose.

Free and open source. No account, no telemetry, no subscription.

## Preview

<p align="center">
  <img src="docs/screenshots/simplestt-preview.png" width="520" alt="Illustration of SimpleSTT's ready menu bar icon and recording overlay">
</p>

## Features

- **Push to talk:** hold a shortcut to record, release to transcribe. Escape cancels.
- **On-device transcription:** Apple's dictation engine, with no network request and nothing to configure.
- **Bring your own endpoint:** any OpenAI-compatible `/audio/transcriptions` API, with the API key and custom HTTP headers kept in the Keychain.
- **A language per shortcut:** for example Right Command for Turkish and Right Command + Right Shift for English. Adding the second key while recording switches the language. Languages apply to the on-device engine.
- **Recording overlay:** at the notch, top center or bottom center, with a live waveform. It never takes focus.
- **Quieter while you speak:** an optional setting turns the system volume down while recording and restores it when you release the shortcut.
- **Clipboard friendly:** the text is pasted and your previous clipboard contents come back.
- **Copy Last Transcription** in the menu, and launch at login.

## Requirements

- macOS 26 or later.
- A Mac with Apple silicon.

## Install

1. Download `SimpleSTT-x.y.z.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move `SimpleSTT.app` to `/Applications`.
3. Open it. SimpleSTT is not notarized, so macOS blocks the first launch. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
4. The welcome window asks for two permissions: **Microphone**, to hear you, and **Accessibility**, to detect the shortcut and paste the text.

If you prefer the terminal, this removes the download quarantine instead of step 3:

```sh
xattr -dr com.apple.quarantine /Applications/SimpleSTT.app
```

### Updating

Replace the app in `/Applications` with the new version. Releases are not signed with a Developer ID, so macOS treats each version as a different app:

- Accessibility usually has to be granted again. Remove SimpleSTT from **Privacy & Security > Accessibility**, then add it back.
- With the remote engine, macOS may ask for your login password before the new version can read the API key from the Keychain.

## Usage

Hold **Right Command**, speak, and release. The waveform icon in the menu bar and the overlay show what is happening.

- Recording starts once you have held the shortcut for 0.15 seconds, so a quick shortcut such as Right Command + C does not start it. Releasing the shortcut less than 0.3 seconds after pressing it discards the recording.
- Pressing another key while you hold the shortcut cancels the recording, so combinations such as Right Command + C keep working.
- Escape cancels a recording or a transcription in progress.
- If you switch to another app before the text arrives, nothing is pasted there. The text stays on the clipboard, and **Copy Last Transcription** in the menu brings it back later.

**Settings...** in the menu holds the engine, shortcuts, on-device languages, overlay position and launch at login, and a button that opens the welcome window again. While a permission is missing, the menu also shows **Setup Guide...**.

### Shortcuts

Record as many shortcuts as you like. A shortcut is one or more modifier keys: Command, Option, Control, Shift and Fn, with left and right keys counted separately. Letter and number keys are not supported, because the app only listens to the keyboard and cannot stop a key from reaching the app in front.

### Engines

**Apple (on device)** is the default. Audio is transcribed on your Mac and is not sent anywhere. Output is lowercase using the recognition language, with a final sentence period removed; ellipses and other punctuation are preserved. Each shortcut has its own language. Shortcuts can use the dictation languages installed on your Mac, and **Download Language...** in Settings adds more. macOS downloads them from Apple.

**OpenAI Compatible** uploads the recording to the endpoint you configure:

- Enter a base URL such as `https://api.example.com/v1`, or the full `/audio/transcriptions` URL.
- The request carries only the audio file and the model name.
- HTTPS is required, except for localhost. Redirects are never followed, so your key cannot end up at another host.
- Custom headers are sent with every request, which is how an endpoint behind an access proxy can be reached. `Authorization`, `Content-Type`, `Content-Length` and `Host` are reserved.

If the on-device engine fails, SimpleSTT reports the failure. It never falls back to the network.

## Privacy

SimpleSTT has no telemetry and no update check, and it keeps no history. See [PRIVACY.md](PRIVACY.md) for what is stored, what is sent, and when.

## Build from source

Requires Xcode with the macOS 26 SDK or later (developed with Xcode 27) and [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.

```sh
make run      # build the Debug app and launch it
make install  # build Release and copy it to /Applications
make test     # run the unit tests
```

Builds are ad-hoc signed by default, which makes macOS forget the Accessibility permission on every rebuild. To sign with your own certificate, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill it in.

## Releasing

Push a tag such as `v0.1.0`, or run the **Release** workflow by hand with a tag. It runs the tests, builds the app and publishes `SimpleSTT-x.y.z.zip` as a GitHub release.

## Roadmap

See [ROADMAP.md](ROADMAP.md) for what is planned and what was left out on purpose.

## License

[MIT](LICENSE)
