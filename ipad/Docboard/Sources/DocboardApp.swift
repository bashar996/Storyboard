import SwiftUI
import UIKit

@main
struct DocboardApp: App {
    @State private var store = BoardStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .onAppear { TouchTypeTracker.install() }
        }
        .onChange(of: phase) { _, p in
            if p != .active { store.saveNow() }
            if p == .background { store.sync.flushInBackground() }
            if p == .active { store.sync.poke() }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Shot") { store.addShot() }.keyboardShortcut("n")
                Button("New Sequence") { store.addSequence() }.keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("Import Backup…") { store.importRequested = true }.keyboardShortcut("o")
                Button("Export Backup…") { store.exportRequested = true }.keyboardShortcut("e")
                Button("Export for Claude Design…") { store.exportForDesign(.film) }.keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandGroup(before: .toolbar) {
                ForEach(Array(BoardView.allCases.enumerated()), id: \.element) { i, v in
                    Button(v.label) { store.view = v }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
                Divider()
            }
            CommandMenu("Shot") {
                Button("Sketch Frame") { if store.selId != nil { store.sketchOpen = true } }
                    .keyboardShortcut("d").disabled(store.selId == nil)
                Button("Previous Shot") { store.step(-1) }.keyboardShortcut("[")
                Button("Next Shot") { store.step(1) }.keyboardShortcut("]")
                Divider()
                Button("Move Earlier") { if let id = store.selId { store.move(id, by: -1) } }
                    .keyboardShortcut("[", modifiers: [.command, .option]).disabled(store.selId == nil)
                Button("Move Later") { if let id = store.selId { store.move(id, by: 1) } }
                    .keyboardShortcut("]", modifiers: [.command, .option]).disabled(store.selId == nil)
                Button("Duplicate") { if let id = store.selId { store.duplicate(id) } }.disabled(store.selId == nil)
                Button("Export Shot for Claude Design…") { if let id = store.selId { store.exportForDesign(.shot(id)) } }.disabled(store.selId == nil)
                Button("Delete Shot", role: .destructive) { if let id = store.selId { store.delete(id) } }
                    .disabled(store.selId == nil)
            }
        }
    }
}

/// Remembers whether the latest touch came from Apple Pencil, so a Pencil tap on a
/// card can open the sketch pad directly (SwiftUI taps don't carry the touch type).
final class TouchTypeTracker: UIGestureRecognizer, UIGestureRecognizerDelegate {
    @MainActor static var lastType: UITouch.TouchType = .direct
    @MainActor private static var installed = false

    @MainActor static func install() {
        guard !installed else { return }
        DispatchQueue.main.async {
            guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
            let g = TouchTypeTracker(target: nil, action: nil)
            g.cancelsTouchesInView = false
            g.delaysTouchesBegan = false
            g.delaysTouchesEnded = false
            g.delegate = g
            window.addGestureRecognizer(g)
            installed = true
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first { MainActor.assumeIsolated { TouchTypeTracker.lastType = t.type } }
        state = .failed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Presents the system share sheet (AirDrop to a Mac, Save to Files, Mail…).
enum ShareSheet {
    @MainActor static func present(_ url: URL, from rect: CGRect? = nil) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.keyWindow?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            if let rect, let window = top.view.window {
                // `rect` is in window coordinates (SwiftUI's global space).
                pop.sourceView = window
                pop.sourceRect = rect
                pop.permittedArrowDirections = .any
            } else {
                pop.sourceView = top.view
                let b = top.view.bounds
                pop.sourceRect = CGRect(x: b.maxX - 60, y: b.minY + 70, width: 1, height: 1)
                pop.permittedArrowDirections = [.up]
            }
        }
        top.present(vc, animated: true)
    }
}
