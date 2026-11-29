# Docboard

A storyboarding tool for documentary films. A **board** (one film) holds ordered **sequences**, and each sequence holds **shots**. Each shot has a frame (a still and/or an Apple Pencil sketch), footage type, framing, camera movement, duration, video and audio notes, location and status. You can view the board three ways: **Board** (cards), **Strip** (a timeline scaled to duration) and **A/V script** (the classic two-column documentary script).

| App | Folder | Stack |
|---|---|---|
| **iPad** (main) | [`ipad/`](ipad/README.md) | SwiftUI + PencilKit, iPadOS 18+ |
| **Mac** | [`mac/`](mac/README.md) | Electron + React |

**Sync:** both apps can keep the board in step through your Google Drive. See [SYNC.md](SYNC.md) for the one-time setup.

**Shot terms:** each footage type, framing, camera move and status is explained in the shot panel (under the chips) and in **⋯ › Shot terms explained**.

Both apps also export and import the same `<title>.storyboard.json` backup, so you can move a board by hand (AirDrop, Files…).
