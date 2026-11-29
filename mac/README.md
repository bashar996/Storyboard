# Docboard for macOS

Electron + Vite + React port of the Docboard prototype (`Doc Storyboard v2.dc.html`).

## Run and build

```sh
npm install
npm run dev     # hot reload (renderer HMR; main/preload rebuild and restart)
npm run build   # bundles main, preload and renderer into out/
npm run dist    # build + electron-builder (macOS arm64, unsigned) + ad-hoc signature
```

`npm run dist` produces **`release/mac-arm64/Docboard.app`**. It is unsigned (ad-hoc signed so it
runs on Apple silicon); the first launch may need right-click → Open.

## Layout

```
src/main/index.js      window, app:// protocol + CSP, IPC (load/save/export/import/confirm/theme), flush on quit
src/main/menu.js       native application menu (+ enabled/checked state synced from the renderer)
src/main/store.js      atomic writes (temp file + fsync + rename), serialised writer
src/preload/index.js   window.docboard API via contextBridge
src/renderer/src/App.jsx    the prototype's template + Component class, ported to a React class
src/renderer/src/css.js     turns the prototype's inline CSS strings into React style objects
src/renderer/src/board.js   board normalisation for load/import (old boards, missing aspect)
src/renderer/src/styles.css tokens, keyframes, hover/active/focus classes, window drag regions
src/renderer/src/fonts.css  local Newsreader / Hanken Grotesk / JetBrains Mono / Material Symbols
build/icon.png         app icon (from the handoff's icon-512.png)
scripts/adhoc-sign.sh  ad-hoc codesign in a temp folder (iCloud xattrs break codesign in ~/Documents)
```

## Data

- Board: `~/Library/Application Support/Docboard/board.json`, saved 350 ms after a change and
  flushed when the window closes or the app quits. A corrupt file is renamed aside, not overwritten.
- Unpackaged runs (`npm run dev`) use `~/Library/Application Support/Docboard Dev/`.
  `DOCBOARD_USER_DATA=/some/dir` overrides the folder (for testing).
- UI prefs (`theme`, `sbOpen`) stay in localStorage `docboard.ui`; window bounds and the theme for
  the native title bar are in `window-state.json`.
- Backups (File → Export Backup…, ⌘E) are `<title>.storyboard.json` in the web/iPad format:
  `{title, aspect, sequences, shots:[{id, seqId, type, framing, move, dur, desc, audio, loc, status, photo, ink, img}]}`
  with images as data URLs. Import accepts boards without `aspect` and old boards (img without ink → photo).

## Sync with Google Drive

**⋯ › Sync with Google Drive…** keeps the board in step with the iPad through your Google Drive. Put your OAuth client in `mac/google-oauth.json` (git-ignored) before building. Setup is in [../SYNC.md](../SYNC.md). The engine runs in the main process (`src/main/sync/`): `core.js` (format and merge, mirrors the iPad's `SyncCore.swift`), `engine.js`, `remote-drive.js`, `remote-folder.js` and `auth.js` (browser sign-in with PKCE, token in the Keychain via safeStorage). The renderer sends every save with an edit number, and merged boards come back through `sync:apply`. The renderer refuses one if it has newer edits, and the engine tries again.

## Export for Claude Design

Exports the whole film, chosen sequences, or one shot as a folder (or .zip) to upload to a Claude Design project:

- `README.md`: the brief. Film facts, an optional direction note, how to read the files, the shorthand spelled out, and the shot list with timecodes.
- `storyboard.json`: the same data, machine-readable (`format: docboard.claude-design`).
- `contact-sheet.jpg`: every shot in order on one page.
- Per shot `Sxx-yy_frame.jpg` (as on the board), `Sxx-yy_still.*` (original still) and `Sxx-yy_sketch.png` (the drawing alone, when drawn over a still).

Both apps write the same package: see `ipad/Docboard/Sources/DesignExport.swift` and `mac/src/renderer/src/designExport.js`, and keep them in step.

On the Mac, open it from File → Export for Claude Design (⇧⌘E), the ✦ button on a sequence header, or the ✦ button in the shot inspector.

## Keyboard

Menu: ⌘N new shot · ⇧⌘N new sequence · ⌘O import · ⌘E export · ⌘1/2/3 views · ⌃⌘S sidebar ·
⌘D sketch · ⌘[ / ⌘] previous / next shot. In the window: N, D, ←/→, Esc; in the sketch pad
B/P/M/E, [ ], ⌘Z / ⇧⌘Z, Esc (done).
