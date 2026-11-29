import SwiftUI

/// "Sync with Google Drive": sign in, status, and the first-sync question.
struct SyncSheet: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReplace = false
    @State private var confirmStop = false

    private var sync: SyncManager { store.sync }

    var body: some View {
        let choosing = sync.phase == .choose && sync.choice != nil
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: choosing ? "arrow.triangle.2.circlepath.icloud" : "icloud").font(.system(size: 19, weight: .medium)).foregroundStyle(T.accent)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(T.accentTint))
                VStack(alignment: .leading, spacing: 3) {
                    Text(choosing ? "Google Drive already has a board" : "Sync with Google Drive").font(F.serif(26, .medium)).foregroundStyle(T.ink)
                    Text(choosing ? "Pick which board to keep. From then on, changes on your iPad and Mac merge automatically."
                         : sync.isFolder ? "Test mode: syncing through a folder instead of Google Drive."
                         : "Keeps this board the same on your iPad and Mac. It’s saved in a “Docboard” folder in your Google Drive, and Docboard only sees the files it creates.")
                        .font(F.ui(13.5)).foregroundStyle(T.ink3).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if !choosing { IconButton(symbol: "xmark", iconSize: 16, label: "Close") { dismiss() } }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 14) {
                if !sync.configured {
                    note("This build has no Google sign-in keys yet. Add your iOS client id to ipad/Config/Secrets.xcconfig and rebuild. The README explains how.")
                } else if choosing, let c = sync.choice {
                    chooser(c)
                } else if sync.phase == .signingIn {
                    note("Finish signing in to Google in the window that opened.")
                } else if sync.enabled || sync.phase == .signedOut {
                    status
                } else {
                    if let m = sync.message { Text(m).font(F.ui(13.5)).foregroundStyle(T.danger) }
                    HStack {
                        Spacer()
                        PrimaryButton(symbol: "person.crop.circle.badge.checkmark", title: "Sign in with Google") { Task { await sync.signIn() } }
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.paper)
        .interactiveDismissDisabled(choosing)
        .presentationSizing(.form)
        .confirmationDialog("Replace the board in Google Drive?", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Replace with This iPad’s Board", role: .destructive) { Task { await sync.choose(.local) } }
        } message: { Text("Your Mac will switch to this iPad’s board the next time it syncs.") }
        .confirmationDialog("Stop syncing with Google Drive?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop Syncing", role: .destructive) { Task { await sync.disconnect() } }
        } message: { Text("The board stays on this iPad and in your Google Drive. You can turn sync back on later.") }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(F.ui(14)).foregroundStyle(T.ink2).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
    }

    private func chooser(_ c: SyncManager.Choice) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title.isEmpty ? "Untitled documentary" : c.title).font(F.serif(19, .medium)).foregroundStyle(T.ink)
                Text(choiceMeta(c)).font(F.mono(12)).foregroundStyle(T.ink3)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
            Text("If you use Drive’s board, this iPad’s board is first saved as a backup in Files › On My iPad › Docboard › Backups.")
                .font(F.ui(12.5)).foregroundStyle(T.ink3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Cancel") { Task { await sync.disconnect(); dismiss() } }
                    .font(F.ui(14, .bold)).foregroundStyle(T.ink2).padding(.horizontal, 10).frame(height: 44)
                Spacer()
                Button { confirmReplace = true } label: { SecondaryButtonLabel(symbol: "ipad", title: "Use This iPad’s") }
                    .buttonStyle(PressStyle(scale: 0.97))
                PrimaryButton(symbol: "icloud.and.arrow.down", title: "Use Drive’s Board") { Task { await sync.choose(.remote) } }
            }
        }
    }

    private var status: some View {
        let bad = sync.phase == .error || sync.phase == .signedOut
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: SyncBadge.symbol(sync)).font(.system(size: 20)).foregroundStyle(bad ? T.danger : T.success)
                VStack(alignment: .leading, spacing: 3) {
                    Text(sync.account ?? (sync.isFolder ? "Test folder" : "Google Drive")).font(F.ui(14.5, .bold)).foregroundStyle(T.ink).lineLimit(1)
                    Text(SyncBadge.line(sync)).font(F.ui(13)).foregroundStyle(bad ? T.danger : T.ink3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
            HStack(spacing: 8) {
                Spacer()
                Button("Stop Syncing") { confirmStop = true }
                    .font(F.ui(14, .bold)).foregroundStyle(T.ink2).padding(.horizontal, 10).frame(height: 44)
                if sync.phase == .signedOut {
                    PrimaryButton(symbol: "person.crop.circle.badge.checkmark", title: "Sign In Again") { Task { await sync.signIn() } }
                } else {
                    Button { sync.syncNow() } label: { SecondaryButtonLabel(symbol: "arrow.triangle.2.circlepath", title: "Sync Now") }
                        .buttonStyle(PressStyle(scale: 0.97))
                }
            }
        }
    }

    private func choiceMeta(_ c: SyncManager.Choice) -> String {
        var s = "\(c.shots) shot\(c.shots == 1 ? "" : "s") in \(c.sequences) sequence\(c.sequences == 1 ? "" : "s") · last changed on \(c.device)"
        if let d = c.savedAt { s += ", " + SyncBadge.ago(d) }
        return s
    }
}

enum SyncBadge {
    @MainActor static func symbol(_ s: SyncManager) -> String {
        switch s.phase {
        case .syncing: return "arrow.triangle.2.circlepath.icloud"
        case .error: return "icloud.slash"
        case .signedOut: return "exclamationmark.icloud"
        default: return "checkmark.icloud"
        }
    }

    @MainActor static func line(_ s: SyncManager) -> String {
        switch s.phase {
        case .syncing: return "Syncing…"
        case .error, .signedOut: return s.message ?? "Couldn’t sync"
        default:
            if let m = s.message { return m }
            if let d = s.lastSync { return "Synced " + ago(d) }
            return "Waiting to sync…"
        }
    }

    static func ago(_ d: Date) -> String {
        let m = Int((Date().timeIntervalSince(d) / 60).rounded())
        if m < 1 { return "just now" }
        if m < 60 { return "\(m) min ago" }
        if m < 1440 { return "\(m / 60) h ago" }
        return d.formatted(date: .abbreviated, time: .omitted)
    }
}
