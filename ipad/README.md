# Docboard for iPad

Native SwiftUI + PencilKit app (iPadOS 18+). It recreates the Docboard design handoff: Board, Strip and A/V script views, the shot editor, and a full-screen sketch pad for Apple Pencil.

## Run it

1. Open `Docboard.xcodeproj` in Xcode.
2. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` (git-ignored) and set `DEVELOPMENT_TEAM` to your Apple team id (needed to run on a real iPad). To use Google Drive sync, also set `GOOGLE_IOS_CLIENT_ID` (see [../SYNC.md](../SYNC.md)).
3. Pick an iPad (or an iPad simulator) and press ⌘R.

The project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). After adding or removing source files, run `xcodegen generate`. You can also add files in Xcode as usual.

## Where things are

| File | What |
|---|---|
| `Sources/Model.swift` | Board / sequence / shot model, sample board, numbering and timecodes |
| `Sources/Store.swift` | State, persistence (debounced 350 ms, flushed when the app goes to background), every edit with undo |
| `Sources/Backup.swift` | `.storyboard.json` export/import, the same format as the Mac app |
| `Sources/ImageStore.swift` | Image files on disk, downsampled thumbnails, frame compositing |
| `Sources/Theme.swift` | Colour tokens (light/dark), fonts, glass surfaces, breakpoints |
| `Sources/RootView.swift` | Adaptive layout (sidebar, docked/side/bottom editor), header, ⋯ menu, tab bar |
| `Sources/BoardViews.swift` | Board grid, Strip, A/V script, shot cards, drag and drop, context menus |
| `Sources/ShotEditor.swift` | Shot editor |
| `Sources/SketchCanvas.swift`, `SketchView.swift` | PencilKit sketch pad |

Data lives in `Application Support/Docboard/` (`board.json` plus an `images/` folder).

## iPad-specific behaviour (changes from the web prototype)

- **Pencil drawing uses PencilKit.** You get native pressure, tilt shading on the Pencil tool, low latency, and vector strokes that stay sharp. The first Pencil touch turns on *Pencil only* (palm rejection), and so does the system setting "Only Draw with Apple Pencil". Pinch to zoom up to 5× (a *Fit* button resets it). A two-finger tap undoes. Double-tap or squeeze on Apple Pencil follows the system preference (switch to eraser, previous tool, and so on). A brush-size ring follows a trackpad pointer.
- **Touch reordering.** The prototype only allowed drag-to-reorder with a mouse. Here you long-press a card and drag it onto another card, the *Add shot* tile or a sidebar sequence. A long press also opens a context menu: sketch, status, move to a sequence, earlier/later, duplicate, delete.
- **Undo everywhere.** Every structural edit goes on the system undo stack: delete, move, duplicate, status/footage/framing chips, duration, sketch, remove frame, aspect, blank or sample board, import. Use ⌘Z, a three-finger swipe, or the Edit menu. Removing a frame used to be permanent in the prototype; now it shows an Undo toast.
- **Native dialogs.** Native alerts replace `window.confirm`, and a native popover replaces the ⋯ dropdown. The popover also has the prototype's card-size and audio-line settings.
- **Stills** can come from Photos, the camera or Files, or be dragged in from another app (Split View or Slide Over).
- **Backups** export through the share sheet (AirDrop to your Mac, Save to Files). Opening a `.storyboard.json` from Files or AirDrop offers to import it.
- **Storage:** images are stored as files instead of data URLs in IndexedDB, which Safari can evict, and the board is saved when the app goes to the background.
- **Keyboard / menu bar:** ⌘N new shot, ⇧⌘N new sequence, ⌘1/2/3 views, ⌘D sketch, ⌘[ / ⌘] previous/next, ⌥⌘[ / ⌥⌘] move, ⌘O import, ⌘E export. The bare keys ←/→, N, D and Esc also work when no text field has focus. In the sketch pad: B/P/M/E tools, [ ] size, ⌘Z / ⇧⌘Z, Esc = Done.

## Export for Claude Design

Exports the whole film, chosen sequences, or one shot as a folder (or .zip) to upload to a Claude Design project:

- `README.md`: the brief. Film facts, an optional direction note, how to read the files, the shorthand spelled out, and the shot list with timecodes.
- `storyboard.json`: the same data, machine-readable (`format: docboard.claude-design`).
- `contact-sheet.jpg`: every shot in order on one page.
- Per shot `Sxx-yy_frame.jpg` (as on the board), `Sxx-yy_still.*` (original still) and `Sxx-yy_sketch.png` (the drawing alone, when drawn over a still).

Both apps write the same package: see `ipad/Docboard/Sources/DesignExport.swift` and `mac/src/renderer/src/designExport.js`, and keep them in step.

On iPad, open it from ⋯ → Export for Claude Design, ⇧⌘E, the ✦ button on a sequence header, or a card’s long-press menu.

## Sync with Google Drive

**⋯ › Sync with Google Drive…** keeps this board in step with the Mac through your Google Drive. Setup and details are in [../SYNC.md](../SYNC.md). The code is in `SyncCore.swift` (format and merge, mirrors `mac/src/main/sync/core.js`), `SyncEngine.swift`, `SyncRemote.swift` (Drive REST and a test folder), `GoogleAuth.swift` and `SyncSheet.swift`. Image files are now named by the SHA-256 of their content, the same names sync uses.

## Moving boards between iPad and Mac

Both apps read and write the same `<title>.storyboard.json`, with images as data URLs. iPad ink exports as a PNG layer, so the Mac shows it. The iPad also embeds its PencilKit strokes, so a board that goes iPad → Mac → iPad keeps its strokes editable, unless the Mac changed that sketch. Ink drawn on the Mac comes into the iPad as a raster layer. You can draw over it or clear it, but the eraser only removes iPad strokes.

## Fonts

Newsreader, Hanken Grotesk and JetBrains Mono are bundled under the SIL Open Font License (see `Licenses/`). Icons are SF Symbols.
