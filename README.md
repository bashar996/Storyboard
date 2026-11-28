# Docboard

A storyboarding tool for documentary films. A **board** (one film) holds ordered **sequences**, and each sequence holds **shots**. Each shot has a frame (a still and/or an Apple Pencil sketch), footage type, framing, camera movement, duration, video and audio notes, location and status. You can view the board three ways: **Board** (cards), **Strip** (a timeline scaled to duration) and **A/V script** (the classic two-column documentary script).

| App | Folder | Stack |
|---|---|---|
| **iPad** (main) | [`ipad/`](ipad/README.md) | SwiftUI + PencilKit, iPadOS 18+ |
| **Mac** | [`mac/`](mac/README.md) | Electron + React |

Both apps export and import the same `<title>.storyboard.json` backup, so a board can move between iPad and Mac (AirDrop, Files, iCloud Drive…).
