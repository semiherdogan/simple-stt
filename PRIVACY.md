# Privacy

SimpleSTT has no server, no account and no telemetry. This page lists what the app does with your voice, your text and your settings.

## Audio

- The microphone is opened only while you hold a dictation shortcut, and closed when you release it or cancel.
- A recording lives in memory. It is never written to disk, and it is discarded once it has been transcribed, cancelled or failed.
- **Apple (on device) engine:** the recording is handed to Apple's speech framework on your Mac. SimpleSTT makes no network request for it.
- **OpenAI Compatible engine:** the recording is uploaded to the endpoint you configured, together with the model name, your API key and your custom headers. What happens to it there is up to that service and anything in front of it.
- A failure of the on-device engine is shown as a failure. The app never sends audio to the network as a fallback.

## Text

- The transcription is pasted into the app you were typing in. If you switched apps in the meantime, it is placed on the clipboard instead.
- The most recent transcription is kept in memory for the **Copy Last Transcription** menu item, until the next one replaces it or the app quits. There is no history.

## Clipboard

- Pasting goes through the clipboard. SimpleSTT keeps a copy of the previous clipboard contents in memory for about half a second, then puts them back, unless something else changed the clipboard in between.
- While the transcription is on the clipboard for pasting, it is marked as transient so that clipboard managers skip it.

## Keyboard

- SimpleSTT listens for modifier keys (Command, Option, Control, Shift, Fn) so it can notice your shortcut. This needs the Accessibility permission.
- Other keys are observed only while you hold a dictation shortcut or a dictation is in progress, to tell a dictation apart from an ordinary keyboard shortcut and to cancel when you press Escape or another key.
- No key press is stored or sent anywhere.

## Stored on your Mac

- **Preferences** (`UserDefaults`): engine, endpoint URL, model name, shortcuts and their languages, overlay position, and whether the welcome window was completed.
- **Keychain** (this device only, not synced): the API key and the custom headers.
- Nothing else. The app writes no logs and no recordings.

## Network

SimpleSTT makes exactly one kind of request: the transcription upload of the OpenAI Compatible engine, to the endpoint you entered, when you dictate with that engine selected.

- HTTPS is required, except for localhost.
- Redirects are not followed.
- There is no analytics, crash reporting or update check.

When you choose **Download Language...** in Settings, macOS downloads that dictation language from Apple. The download is performed by the system, and SimpleSTT sends nothing of its own. macOS may also contact Apple on its own behalf.

## Permissions

- **Microphone:** to record while you hold the shortcut.
- **Accessibility:** to detect the shortcut in any app and to paste the text.
