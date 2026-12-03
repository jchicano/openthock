# OpenThock

A native macOS app that turns your keyboard into a mechanical one. It lives in
the menu bar, listens for keystrokes system-wide, and plays a switch sound with
low latency. Inspired by paid apps such as [Haptyk](https://www.haptyk.com/)
and [Klack](https://tryklack.com/), but free, local, and open source (license
to be decided).

![OpenThock settings](docs/settings.png)

## What's included

| Feature | Status |
| --- | --- |
| Native menu bar app (no Dock icon) | ✅ |
| Global key capture with `CGEventTap` (key-down and key-up) | ✅ |
| 16 synthesized packs + 7 real recorded packs | ✅ |
| Real recordings by key group (alpha/space/enter/backspace/modifier) | ✅ |
| Import custom packs (WAV, AIFF, CAF, M4A, MP3) | ✅ |
| Key-down and key-up sounds, independent volume | ✅ |
| Random pitch variation across 3 variants | ✅ |
| Expressive typing by cadence (soft/medium/hard/slam) | ✅ |
| Spatial audio with random panning per keystroke | ✅ |
| Instant previews from the menu and Settings | ✅ |
| Change pack, pause, and volume without opening a window | ✅ |
| Launch at login | ✅ |
| Local daily keystroke counter | ✅ |
| Accessibility onboarding | ✅ |
| No network, no telemetry, no typing data collection | ✅ |
| Accelerometer force detection | ❌ (out of scope) |
| Built-in 16 packs are recorded from real switches | ❌ (synthesized; real packs ship separately) |
| Trial, licensing, and payments | ❌ (free) |

## Requirements

- macOS 13 or later (Apple Silicon or Intel).
- Swift 6 / Command Line Tools to build. Xcode is not required.
- **Accessibility** permission to listen to the keyboard.

## Build and run

```bash
make check          # synthesizer, catalog, groups, intensity, pack library
make app            # build build/OpenThock.app
make run            # build and open the app
make packs          # install the 7 real recorded packs
make install        # copy the app and packs to /Applications
```

You can also use the scripts directly:

```bash
./scripts/check.sh
./scripts/build-app.sh
open build/OpenThock.app
```

### First launch

1. The Settings window opens.
2. Click **Grant Access**. macOS takes you to
   *System Settings → Privacy & Security → Accessibility*.
3. Enable **OpenThock** in the list.
4. Return to the app: it detects the permission and starts playing without a
   restart.

The app only reads the **key code** to choose a sound. It does not store window
titles, text, passwords, or URLs, and it does not send anything to a server.

> **Signing note:** the bundle is ad-hoc signed for local use. Every rebuild
> changes the CDHash, so macOS may ask for Accessibility permission again. If
> that happens, remove OpenThock from the Accessibility list and add it
> back. Distributing the app requires a Developer ID signature and
> notarization.

## Usage

- **Keyboard icon in the menu bar:** pause/resume, change packs, preview the
  current sound, open Settings, or quit.
- **Settings:**
  - Choose between 16 synthesized packs and real recorded packs.
  - Import your own recordings and delete them when you want.
  - Adjust volume.
  - Toggle pitch variation and spatial audio.
  - Enable **expressive typing**: slow typing uses soft samples, normal typing
    stays medium, fast typing uses hard, and bursts use slam (only for tiered
    packs).
  - In the CC0 pack, space, enter, backspace, and modifiers use their own
    recordings by key group.
  - Decide whether key releases play a sound.
  - Include or exclude modifier keys (Shift, Control, Option, Command, Caps).
  - Launch at login.
  - Daily keystroke counter and permission status.

Settings are stored in `UserDefaults` and applied immediately.

![Real recorded packs in Settings](docs/recorded-packs.png)

## Included real recorded packs

The repository ships **7 packs with real recordings**, installed with
`make packs` (or `./scripts/install-recorded-packs.sh`):

| Pack | Family | Source |
| --- | --- | --- |
| Cherry MX Blue PBT (Real) | Clicky | Mechvibes (MIT) |
| Cherry MX Brown PBT (Real) | Tactile | Mechvibes (MIT) |
| Cherry MX Red ABS (Real) | Linear | Mechvibes (MIT) |
| Cherry MX Black PBT (Real) | Linear | Mechvibes (MIT) |
| EG Crystal Purple (Real) | Tactile | Mechvibes (MIT) |
| Topre Purple Hybrid (Real) | Topre | Mechvibes (MIT) |
| MX Blue CC0 (Real) | Clicky | Keyslam / EricsSoundschmiede (CC0 1.0) |

Each pack contains six key-down and six key-up takes. The CC0 pack contains
**40 key-down takes** split by group (alpha, space, enter, backspace,
modifier) and by four intensity tiers (soft, medium, hard, slam), plus **6
key-up takes**, all converted to mono 48 kHz and normalized. This makes the
space bar, Enter, and Backspace sound different from letter keys.

Full credits and licenses are in `recorded-packs/CREDITS.md` and
`THIRD_PARTY_NOTICES.md`. The `fetch-recorded-packs.py` and
`fetch-keyslam-pack.py` scripts regenerate the packs from the original sources.

The real packs are installed as imported packs, so you can preview, select, and
delete them from Settings like any other custom pack.

## Custom packs

You can import a folder from **Settings → Import Pack…** or drop it into
`~/Library/Application Support/OpenThock/Packs` (use **Reveal Folder** to
open it). A pack folder looks like this:

```
~/Library/Application Support/OpenThock/Packs/My Pack/
  down-1.wav
  down-2.wav
  up-1.wav
  meta.json
```

- `down*`, `keydown*`, or `press*` → key-down samples.
- `up*`, `keyup*`, or `release*` → key-up samples.
- Any other audio file in the folder is treated as a key-down sample.
- WAV, AIFF, CAF, M4A, and MP3 are supported; up to 48 variants per pack.
- If there are no key-up samples, the app derives a shorter, softer release
  from the key-down samples.
- Files are converted to mono 48 kHz and normalized when loaded.

Optional group and tier tokens in filenames are detected in any order:

```
down-space-soft-1.wav
down-alpha-medium-2.wav
down-enter-slam-1.wav
down-backspace-hard-1.wav
down-modifier-medium-1.wav
```

Valid groups are `alpha`, `space`, `enter`, `backspace`, and `modifier`. Valid
tiers are `soft`, `medium`, `hard`, and `slam`. Files without tokens default to
`alpha` and `medium`.

`meta.json` is optional:

```json
{
  "name": "My Pack",
  "family": "tactile",
  "blurb": "Recorded on my keyboard"
}
```

Valid families are `linear`, `tactile`, `clicky`, `topre`, and `buckling`. If
you add a folder by hand, restart the app or import it again so it appears in
the list. Imported packs can be previewed, selected, and deleted from Settings.

## How it works

```
Sources/
  OpenThockCore/       # no AppKit: catalog + deterministic DSP
    SwitchProfile.swift    # parameters for each synthesized switch
    SoundCatalog.swift     # the 16 built-in packs
    SoundPack.swift        # built-in or imported pack
    StrikeTier.swift       # soft/medium/hard/slam + cadence model
    KeyGroup.swift         # alpha/space/enter/backspace/modifier
    Synthesizer.swift      # body, harmonics, noise, click, metallic ping
  OpenThockPacks/      # pack library
    PackLibrary.swift      # scanning, import, metadata, deletion
  OpenThock/           # macOS app
    main.swift             # entry point, .accessory policy
    AppState.swift         # state, menu, permissions, window, stats
    KeyMonitor.swift       # listen-only CGEventTap
    AudioEngine.swift      # AVAudioEngine + 16 player nodes + decoding
    SettingsView.swift     # SwiftUI interface
    LoginItem.swift        # SMAppService
  OpenThockChecks/     # dependency-free check harness
Scripts/
  build-app.sh             # assemble the bundle + ad-hoc signing
  check.sh                 # run the harness
  install-recorded-packs.sh# copy real packs into Application Support
  fetch-recorded-packs.py  # regenerate the Mechvibes packs
  fetch-keyslam-pack.py    # regenerate the CC0 Keyslam pack
  make-icon.swift/.sh      # generate the icon with CoreGraphics
recorded-packs/            # real recordings + credits and licenses
```

### Audio

Built-in packs are **synthesized on first use** and cached as
`AVAudioPCMBuffer`. Imported packs are decoded from their files, converted to
mono 48 kHz with `AVAudioConverter`, and normalized. On every keystroke the
engine only picks a buffer and hands it to one of the 16
`AVAudioPlayerNode`s, so the critical path does no DSP. Built-in packs render
three pitch variants so fast typing does not sound repetitive.

Recorded packs can provide multiple variants per key group and intensity tier.
The engine chooses the group from the physical key code and the tier from the
typing cadence, then falls back to medium or alpha when a pack is missing that
combination. With spatial audio enabled, each keystroke also gets a random pan
(±0.32) and a slight volume variation, widening the stereo image.

Each synthesized sample combines:

1. A low body with a fast pitch drop (`thock`).
2. A harmonic and mid resonance from the keycap (`clack`).
3. Band-passed noise for the switch texture.
4. A high-frequency click transient and a metallic ping for clicky/buckling
   switches.

### Keyboard capture

`CGEventTap` uses `.cgSessionEventTap`, `.headInsertEventTap`, and
`.listenOnly`: the app observes without modifying or blocking events. The tap
is installed on the main run loop. macOS can disable it after a timeout; the
app re-enables it automatically.

## Known limitations

- **No force detection.** Haptyk reads the MacBook accelerometer through private
  APIs. OpenThock does not: expressive intensity is approximated from typing
  cadence, not from real key force.
- **The 16 built-in packs are synthesized.** They sound like switches, but they
  are not recordings of a real Cherry MX Blue. The 7 included real packs and any
  pack you import are recordings.
- **Not an App Store app.** It requires Accessibility permission and local
  signing. Public distribution would need notarization.
- **English-only UI.**
- **Manual reload.** If you copy a folder directly into `Packs`, restart the app
  to see it; the import button reloads immediately.

## Next ideas

- A visual editor to trim, normalize, and tag packs inside the app.
- Record your own samples from the app.
- Global hotkeys to change packs or mute.
- Experimental intensity detection (non-App Store builds only).
- Animated menu bar icon and light/dark panel themes.
- Developer ID signing, notarization, and automatic updates.

## Development

The repository does not use Xcode or XCTest: with Command Line Tools,
`swift test` cannot find the testing plugins. Instead,
`Sources/OpenThockChecks` is an executable that prints every check and
exits with code 1 on failure. The suite covers the synthesizer, catalog,
expressive intensity, key groups, and the pack library (import, metadata,
listing, and deletion) with 172 checks:

```bash
./scripts/check.sh
```

Switch names are used descriptively. They are trademarks of their respective
owners; OpenThock is not affiliated with any of them.
