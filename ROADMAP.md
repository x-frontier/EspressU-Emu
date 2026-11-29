# EspressU+ roadmap

EspressU+ is a fan-made fork. It is not made by the developers of the original EspressU Emulator and is not
affiliated with Nintendo.

**How to read this:** items are grouped by phase and ordered inside each phase. Effort is relative:
**S** is a small change, **M** is a few sessions, **L** is a big project. Everything needs testing on a real
device, so each phase assumes a working install.

## Where things stand

- [x] Switch-style home screen: tile row, cursor, round dock, footer, clock and battery
- [x] Launch intro, with an on/off switch (Settings → Appearance and Diagnostics)
- [x] News button, fed by `news.json` in this repo (only people with write access can post)
- [x] Screenshots from the in-game HOME menu, and an Album
- [ ] Folders, play time on the home screen, and news extras (pinned posts, images, links, "What's new"): written, not applied yet (`folders-playtime-news.patch`)
- [ ] EspressU Link web page: built, not tested in a browser. The phone side is not written
- [ ] A working install: sideloading needs a new certificate or SideStore

## Phase 0: housekeeping

- [ ] **Get a working install again.** SideStore or AltStore with your own Apple ID is the fallback if enterprise certificates keep getting revoked (S)
- [ ] Apply `folders-playtime-news.patch`, build, and check the three features on the device (S)
- [ ] Delete the `.patch` files from the repo once they are applied (S)
- [ ] **Credits and licences.** Keep the MPL-2.0 notices in every file you edit. The Crema touch-controls files are under their own licence: it asks for the notice to stay and for a credit line ("Crema touch controls by EspressU") in the source, About screen, README, website and release notes. Add that line to your README, your release notes, and an About screen (S)

## Phase 1: finish what is started

- [ ] **Fix adding Update, DLC or a ROM from the app menu** instead of importing through Files by hand. Look at the import code first to find why it fails (M)
- [ ] **EspressU Link, phone side, part 1:** WebRTC pairing and controller input from the laptop (M)
- [ ] **EspressU Link, part 2:** game video to the laptop. Needs a frame hook in the Metal renderer (L, riskiest item on the list)
- [ ] **Remote Display** entry in Settings that opens the Link page, shows the pairing code and an on/off switch (S)
- [ ] **Installable PWA** for the Link page: manifest, icons and a service worker, so Chromebooks can install it (S)
- [ ] **Auto News:** a GitHub Action that adds an entry to `news.json` and a "What's new" card whenever you publish a release (S)

## Phase 2: small wins in settings and UI

- [ ] Hide popups such as "Compiled N shaders" (S)
- [ ] Battery next to the clock, including in portrait (S)
- [ ] Clear Cache in Dev Tools. Be careful not to wipe shader caches people want to keep (S)
- [ ] Download the full `log.txt` from Dev Tools (S)
- [ ] Save and load settings as a `.json` file (M)
- [ ] Controller Tester: a controller picture that lights up as you press buttons (M)
- [ ] "All games" tile at the end of the shelf, like the console's All Software (S)
- [ ] Sort By shown on the Switch-style home: the app already sorts; surface alphabetical, date added and last played (S)
- [ ] Search that is easy to reach from the Switch-style home (S)
- [ ] Require a PIN for chosen games (M)
- [ ] Screensaver that cycles through play time per game when idle, using the new play-time data (M)
- [ ] Colorblind mode: home screen only first (M). A filter inside the game would need a shader change (L)

## Phase 3: personalisation and library

- [ ] Customizable Deck: long press a game to pin it to the dock (M)
- [ ] Homescreen Layout: drag to reorder games, working with folders (M)
- [ ] Assign Update/DLC: pick a folder from a game's menu when a game is not recognised (M)
- [ ] Custom Themes through a `.espresstheme` file (a zip with a settings file and images) (M)
- [ ] Custom Wallpaper from the same file. Still wallpapers are M; live wallpapers are L
- [ ] Auto Background page: seasonal particles by date (snow, blossom, sun, leaves), and weather-based ones. Weather needs a location or a weather service, so make it opt-in (M)
- [ ] Custom App Logo: your own original icons only, such as the espresso background with an "EspressU+" wordmark, in two colours (S)
- [ ] Icons setting: crop the game's own cover art to a square (S)
- [ ] Controller Setup Wizard: pick a layout (PlayStation, Xbox, Switch style) for physical controllers and for touch (M)
- [ ] Homescreen Shortcuts: an `espressu://<gameid>` link plus the saved cover, for the Shortcuts app (M)
- [ ] Album Editor: captions and the share sheet. Sending to friends waits for Phase 5 (M)
- [ ] Stats page in Dev Tools: most played, storage use, best and worst frame rate. Crash counts are the hard part (M)
- [ ] Download Cheats: first decide where the cheats come from (M)

## Phase 4: builds and updates

- [ ] **JIT and Jitless builds** from one codebase using a build flag. The Jitless build hides the JIT tab and setting. Without JIT, games run far slower, so label it clearly (M)
- [ ] **Update source for SideStore/AltStore** pointing at your GitHub Releases, so updating is one tap (M)
- [ ] In-app "update available" notice, driven by `news.json` (S)
- [ ] Backup of saves to iCloud Drive or a repo you own (M)

## Phase 5: online features (decide before building)

These need a server, moderation, a privacy policy and care around younger users. Go in this order, and stop at any step.

1. [ ] **Local profiles:** name, icon and bio stored on the device, with play time per profile (M)
2. [ ] Guest Mode: no account means no online features (S, once accounts exist)
3. [ ] **Accounts and gamertags** on a small server (L)
4. [ ] Friends: see Recently Played, Favourites and Playtime (L)
5. [ ] Posts: share screenshots with tags, with drafts and friends-only (L)
6. [ ] Chat (L)
7. [ ] GameChat voice calls. It can reuse the WebRTC code from Link. Mark it experimental (L)

## Not planned

- **WiiUDownloader or any in-app game downloading.** Games come only from files you have dumped yourself.
- **Official Nintendo icons, the Wii U logo, or other Nintendo artwork** in the app, its icon or its website.
- **Save States.** The emulator core has no save-state support, and a Wii U memory snapshot would be very large. Revisit only if the core gains it.

## Suggested order

1. Phase 0, all of it
2. Fix the Update/DLC/ROM import bug
3. Link part 1, then the Remote Display entry and the PWA
4. Auto News and the update source
5. Phase 2 items that appeal to you, one patch each
6. Link part 2 (video), once input works well
7. Phase 3, then decide about Phase 5
