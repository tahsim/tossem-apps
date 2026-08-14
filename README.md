# tossem-apps

Personal projects. Not affiliated with any client work.

## mic-bridge

Use your iPhone's microphone as your Mac's mic — for phone calls, Slack
huddles, Zoom, etc. — when you don't have a headset with you.

**Why this exists:** macOS's built-in Continuity Microphone (iPhone auto­matically
becomes a selectable mic) wasn't showing up on this setup, so this is a custom
two-app version of the same idea: one-way only (iPhone mic → Mac), toggled on
when you want it.

### How it works

1. **BlackHole** (free, open-source, notarized virtual audio driver) creates
   a "BlackHole 2ch" device that macOS treats like any other microphone.
   Slack/Zoom/FaceTime can select it just like a real mic.
2. **MicBridge (Mac)** — a menu-bar app that listens on the local network,
   receives audio streamed from your iPhone, and plays it into BlackHole.
3. **MicBridge (iPhone)** — an app with a single on/off toggle. When on, it
   captures your iPhone's mic and streams it to the Mac app over Wi-Fi.

No cloud, no account, no internet required — just your Mac and iPhone on the
same Wi-Fi network.

### One-time setup

1. Install BlackHole (the virtual audio driver):
   ```bash
   brew install blackhole-2ch
   ```
   **Reboot your Mac** after installing — the driver won't be picked up until
   you do.

2. Install XcodeGen (used to generate the `.xcodeproj` from `project.yml` —
   we don't commit the generated project file, since it's fully derived from
   `project.yml`):
   ```bash
   brew install xcodegen
   ```

3. Generate the Xcode project:
   ```bash
   cd mic-bridge
   xcodegen generate
   open MicBridge.xcodeproj
   ```

4. In Xcode, select each target (`MicBridgeMac`, `MicBridgeiOS`) → **Signing
   & Capabilities** → set your Team to your personal Apple ID (free
   provisioning is fine for running on your own devices).

### Running it

1. **Mac app**: select the `MicBridgeMac` scheme, hit Run. Look for a mic
   icon in the menu bar — it shows "Waiting for iPhone…" once it's listening.
2. **iPhone app**: plug your iPhone into the Mac, select the `MicBridgeiOS`
   scheme with your iPhone as the run destination, hit Run. (Free
   provisioning profiles expire after 7 days — you'll need to re-run from
   Xcode occasionally to refresh it.)
3. On the iPhone app, flip the toggle on. The Mac menu bar icon should switch
   to "Receiving from iPhone".
4. In Slack/Zoom/FaceTime, open the app's audio/mic settings and select
   **"BlackHole 2ch"** as the input device.

### Known limitations (v1)

- One iPhone connection at a time; reconnecting is automatic on Wi-Fi drops.
- No encryption/auth on the local stream — fine for trusted home/office Wi-Fi,
  not meant for public networks.
- Both devices must be on the same Wi-Fi network (no cellular relay).
- No system-wide toggle yet — has to be started from each app.

### Repo layout

```
mic-bridge/
  project.yml       # XcodeGen spec — source of truth for the Xcode project
  Shared/            # Wire protocol shared by both apps
  Mac/               # Menu-bar receiver app + BlackHole routing
  iOS/               # Sender app with the on/off toggle
```
