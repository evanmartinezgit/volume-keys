# Volume Keys

Use your Mac's volume and mute keys with external displays and other audio outputs that have a disabled volume slider. Volume Keys follows the selected output, starts at sign-in, and briefly shows a volume indicator when you press a key. It runs without a Dock icon, menu bar item, or audio driver.

## Download for Mac

**[Download Volume Keys for macOS (.pkg)](https://github.com/evanmartinezgit/volume-keys/releases/latest/download/Volume-Keys.pkg)** · [Release notes and SHA-256 checksum](https://github.com/evanmartinezgit/volume-keys/releases/latest)

Requires macOS 14.4 or later. The installer includes Apple silicon and Intel builds. Direct display control is designed for Apple silicon. Intel Macs use the software fallback for fixed-volume outputs.

1. Double-click **Volume-Keys.pkg** and follow the installer. It installs for your account and sets up automatic startup at login. No Terminal or developer tools are needed.
2. Open **System Settings → Privacy & Security → Accessibility** and turn on **Volume Keys**. If it is missing, click **+**, press **Command + Shift + G**, and enter `~/Applications/Volume Keys.app`.
3. Choose your output in **System Settings → Sound** and press Volume Down. A small indicator should appear on a fixed-volume output. If necessary, reopen Volume Keys from your personal Applications folder or sign out and back in.

**Before you open the package** — This release is unsigned and has not been notarized by Apple. macOS may block it. If you trust the download, follow [Apple's guidance on opening software from an unidentified developer](https://support.apple.com/en-us/102445) to approve this specific installer under **Privacy & Security → Open Anyway**. Leave system-wide protections enabled.

If you previously installed a local build, macOS may show a stale Accessibility entry after the upgrade. Remove the old entry, add the installed app again, and reopen it.

## Install from source

You'll need macOS 14.4 or later and Apple's Command Line Tools. If you don't have the tools, run `xcode-select --install` and finish that installation first.

```sh
git clone https://github.com/evanmartinezgit/volume-keys.git
cd volume-keys
./manage install
```

1. Open **System Settings → Privacy & Security → Accessibility** and enable **Volume Keys**. If it isn't listed, click **+**, press **Command + Shift + G**, and enter `~/Applications/Volume Keys.app`.
2. Run `./manage restart` in the same Terminal window. Run `./manage status` to check that `mediaKeys` reads `Active`.
3. Select the display in **System Settings → Sound → Output** and try Volume Down. The macOS slider can stay gray while the monitor's actual volume changes.

The hardware controls were tested with an LG HDR 4K over DisplayPort on an Apple silicon Mac. The software fallback has automated tests with synthetic audio and still needs testing on other physical outputs.

## Controls

| Key | Action on fixed-level outputs |
| --- | --- |
| Volume Up / Down | Change by about 5 percentage points. Hold to repeat. |
| Shift + Option + Volume Up / Down | Change by one unit on the device's scale. On a 0–100 display that is 1%. |
| Mute | Toggle between zero and the last nonzero level. |
| Option + Volume | Leave the system shortcut alone. |

For keyboards configured to use F1–F12 as standard function keys, hold Fn or Globe to send a media key.

## How it chooses an output

* **macOS** handles outputs with a writable main or stereo volume control. The utility passes their keys through.
* **Display hardware** uses DDC/CI to change the monitor's own speaker level on Apple silicon. It uses the DisplayPort or HDMI output name and the monitor's EDID. It requires one matching external display and a valid VCP 0x62 read. Two identical displays are ambiguous, so the app avoids choosing one arbitrarily. The device keeps its last hardware level even when the app exits. A disabled macOS Sound slider is expected.
* **Software** handles other fixed-level outputs by scaling audio for that device with a private Core Audio tap. The first adjustment below 100% can trigger a system audio recording permission prompt. The app processes audio in memory only and saves no audio. It remembers the software level per output. At 100% the tap is released. Volume Up at 100% cannot amplify the signal.

Use a comfortable hardware volume as your upper limit. Quitting the helper or losing system audio permission can return software-controlled devices to full signal. Protected playback, exclusive modes, bitstream passthrough and some multichannel devices can bypass software control. The monitor path uses undocumented Apple Silicon IOKit calls, so future macOS updates may affect it.

## Settings and maintenance

- Installed app — `~/Applications/Volume Keys.app`
- Background item — **System Settings → General → Login Items & Extensions → App Background Activity → VolumeKeys**. macOS can label the local build as an unidentified developer.
- Key access — **System Settings → Privacy & Security → Accessibility → Volume Keys**. This permission lets the app take over media keys. Its event filter requests only system-defined events and handles volume and mute. No typing or key history is stored.
- Optional software processing — **Privacy & Security → Screen & System Audio Recording**. Only the system audio permission is needed for the fallback. Direct monitor control does not use it.

From this folder in Terminal, run any of these commands.

| Command | Purpose |
| --- | --- |
| `./manage status` | Check the agent, last output, control path and last level. A level displayed in macOS mode is a placeholder. |
| `./manage restart` | Restart just the helper after a permission change. |
| `./manage stop` / `./manage start` | Pause until the next sign-in or start again. |
| `./manage uninstall` | Unload the agent, remove its launch configuration and status, and move the app to Trash. |
| `./test.sh` | Test key handling and software attenuation with synthetic data. |
| `./test.sh --monitor` | Also read the selected display volume, without changing it. |

The launch agent is `~/Library/LaunchAgents/local.evan.VolumeKeys.plist`. The latest status is in `~/Library/Application Support/Volume Keys/status.json`. The app does not use a network connection.

## Rebuilding

On macOS 14.4 or later with Apple Command Line Tools, run `./manage install`. The build is local and ad-hoc signed by default. A changed binary may require removing the previous app from Accessibility and adding the installed app again, followed by `./manage restart`. Keep the installed copy in place for normal use. You may set `SIGN_IDENTITY` to a trusted local signing identity when building.

Run `./test.sh` and `./package.sh` to build a universal installer without installing it. The script checks the embedded app, both CPU architectures, the destination, installer pages and setup scripts. It produces `dist/Volume-Keys.pkg` and `dist/SHA256SUMS.txt`. The package itself is unsigned even when you sign the embedded app.

See [Apple's Core Audio taps documentation](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) and the [m1ddc DDC/CI reference](https://github.com/waydabber/m1ddc) for background on the two control methods.
