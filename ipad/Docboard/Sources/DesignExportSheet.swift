import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Export for Claude Design": pick what to send (whole film, some sequences, one shot),
/// optionally add direction for Claude, then save the package folder to Files or share it as a .zip.
struct DesignExportSheet: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("designDirection") private var direction = ""
    @State private var mode: Mode
    @State private var seqIds: Set<String>
    @State private var shotId: String?
    @State private var busy = false
    @State private var exporter = FolderExporter()
    @FocusState private var directionFocused: Bool

    enum Mode: String, CaseIterable, Identifiable {
        case film = "Whole film", sequences = "Sequences", shot = "One shot"
        var id: String { rawValue }
        var symbol: String { switch self { case .film: return "film"; case .sequences: return "rectangle.stack"; case .shot: return "photo" } }
    }

    init(scope: ExportScope, board: Board, selected: String?) {
        let sel = board.shot(selected)
        switch scope {
        case .film:
            _mode = State(initialValue: .film)
            _seqIds = State(initialValue: Set([sel?.seqId ?? board.sequences.first?.id].compactMap { $0 }))
            _shotId = State(initialValue: sel?.id ?? board.orderedIds.first)
        case .sequences(let ids):
            _mode = State(initialValue: .sequences)
            _seqIds = State(initialValue: ids)
            _shotId = State(initialValue: sel?.id ?? board.orderedIds.first)
        case .shot(let id):
            _mode = State(initialValue: .shot)
            _seqIds = State(initialValue: Set([board.shot(id)?.seqId].compactMap { $0 }))
            _shotId = State(initialValue: id)
        }
    }

    private var scope: ExportScope? {
        switch mode {
        case .film: return .film
        case .sequences: return seqIds.isEmpty ? nil : .sequences(seqIds)
        case .shot: return shotId.map { .shot($0) }
        }
    }

    var body: some View {
        let L = store.layout
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles").font(.system(size: 20, weight: .medium)).foregroundStyle(T.accent)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(T.accentTint))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Export for Claude Design").font(F.serif(26, .medium)).foregroundStyle(T.ink)
                    Text("A folder with your frames, stills, sketches and a written brief, ready to upload to a Claude Design project.")
                        .font(F.ui(13.5)).foregroundStyle(T.ink3).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                IconButton(symbol: "xmark", iconSize: 16, label: "Close") { dismiss() }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("What to send").label11()
                        HStack(spacing: 6) {
                            ForEach(Mode.allCases) { md in
                                Chip(label: md.rawValue, active: mode == md, height: 40) { withAnimation(T.ease) { mode = md } }
                            }
                        }
                    }
                    switch mode {
                    case .film: filmSummary(L)
                    case .sequences: sequenceList(L)
                    case .shot: shotList(L)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Direction for Claude · optional").label11()
                        TextField("e.g. Build an animatic with temp titles. Cold, foggy palette; let the archival stay black-and-white.",
                                  text: $direction, axis: .vertical)
                            .font(F.ui(14.5)).foregroundStyle(T.ink)
                            .lineLimit(3...8)
                            .focused($directionFocused)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(directionFocused ? T.accent : T.line2, lineWidth: 1))
                        Text("Added to the top of the brief. It stays here for your next export.")
                            .font(F.ui(12)).foregroundStyle(T.ink3)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)

            footer
        }
        .background(T.paper)
        .presentationSizing(.form)
    }

    // MARK: Scope panes

    private func filmSummary(_ L: BoardLayout) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(L.seqs) { sq in
                HStack(spacing: 8) {
                    Text(sq.num).font(F.mono(12, .semibold)).foregroundStyle(T.accent).frame(width: 24, alignment: .leading)
                    Text(sq.titleDisp).font(F.ui(14, .semibold)).foregroundStyle(T.ink).lineLimit(1)
                    Spacer()
                    Text("\(sq.countText) · \(fmtTime(sq.duration))").font(F.mono(11.5)).foregroundStyle(T.ink3)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
    }

    private func sequenceList(_ L: BoardLayout) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(seqIds.count) of \(L.seqs.count) selected").font(F.ui(12.5, .semibold)).foregroundStyle(T.ink3)
                Spacer()
                Button(seqIds.count == L.seqs.count ? "Clear" : "Select all") {
                    seqIds = seqIds.count == L.seqs.count ? [] : Set(L.seqs.map(\.id))
                }
                .font(F.ui(13, .bold)).foregroundStyle(T.accent)
                .buttonStyle(.plain).hoverEffect(.highlight)
            }
            VStack(spacing: 2) {
                ForEach(L.seqs) { sq in
                    let on = seqIds.contains(sq.id)
                    Button {
                        if on { seqIds.remove(sq.id) } else { seqIds.insert(sq.id) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20)).foregroundStyle(on ? T.accent : T.line2)
                            Text(sq.num).font(F.mono(12, .semibold)).foregroundStyle(T.accent)
                            Text(sq.titleDisp).font(F.ui(14.5, .semibold)).foregroundStyle(T.ink).lineLimit(1)
                            Spacer(minLength: 6)
                            Text("\(sq.countText) · \(fmtTime(sq.duration))").font(F.mono(11.5)).foregroundStyle(T.ink3)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? T.accentTint.opacity(0.6) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.99))
                    .hoverEffect(.highlight)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(4)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
        }
    }

    private func shotList(_ L: BoardLayout) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2, pinnedViews: []) {
                    ForEach(L.seqs) { sq in
                        Text("SEQ \(sq.num) · \(sq.titleDisp)").font(F.mono(11, .semibold)).tracking(1).foregroundStyle(T.ink3)
                            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                        ForEach(sq.shots) { info in
                            let on = shotId == info.id
                            Button { shotId = info.id } label: {
                                HStack(spacing: 10) {
                                    FrameThumb(shot: info.shot, radius: 6, placeholderSize: 14, showMove: false, maxPixel: 200)
                                        .frame(width: 72)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(info.num).font(F.mono(12, .semibold)).foregroundStyle(T.accent)
                                            Text("\(info.shot.framing.rawValue) · \(info.shot.dur)s").font(F.mono(11.5)).foregroundStyle(T.ink3)
                                        }
                                        Text(info.shot.desc.isEmpty ? "No description" : info.shot.desc)
                                            .font(F.ui(13.5, .medium)).foregroundStyle(info.shot.desc.isEmpty ? T.ink3 : T.ink).lineLimit(2)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20)).foregroundStyle(on ? T.accent : T.line2)
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? T.accentTint.opacity(0.6) : .clear))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle(scale: 0.99))
                            .hoverEffect(.highlight)
                            .id(info.id)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                .padding(4)
            }
            .frame(height: 340)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
            .onAppear { if let shotId { proxy.scrollTo(shotId, anchor: .center) } }
        }
    }

    // MARK: Footer

    private var footer: some View {
        let sel = scope.map { DesignPackage.select(store.board, $0) }
        return VStack(spacing: 12) {
            Divider().overlay(T.line)
            HStack(spacing: 10) {
                if let sel, sel.shotCount > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(sel.shotCount) shot\(sel.shotCount == 1 ? "" : "s") · \(fmtTime(sel.runtime))").font(F.mono(13, .semibold)).foregroundStyle(T.ink)
                        Text("\(sel.frames) frame\(sel.frames == 1 ? "" : "s") · \(sel.stills) still\(sel.stills == 1 ? "" : "s")").font(F.mono(11.5)).foregroundStyle(T.ink3)
                    }
                } else {
                    Text(mode == .sequences ? "Pick at least one sequence" : "Nothing to export yet").font(F.ui(13.5, .semibold)).foregroundStyle(T.ink3)
                }
                Spacer(minLength: 8)
                if busy { ProgressView().padding(.trailing, 6) }
                GeometryReader { g in
                    Button { run(share: true, anchor: g.frame(in: .global)) } label: {
                        SecondaryButtonLabel(symbol: "square.and.arrow.up", title: "Share .zip…")
                    }
                    .buttonStyle(PressStyle(scale: 0.97))
                    .hoverEffect(.lift)
                }
                .frame(width: 142, height: 44)
                PrimaryButton(symbol: "folder.badge.plus", title: "Save to Files…") { run(share: false, anchor: nil) }
            }
            .disabled(busy || (sel?.shotCount ?? 0) == 0)
            .opacity((sel?.shotCount ?? 0) == 0 ? 0.5 : 1)
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .background(T.paper)
    }

    private func run(share: Bool, anchor: CGRect?) {
        guard let scope, !busy else { return }
        directionFocused = false
        busy = true
        Task { @MainActor in
            await Task.yield()
            defer { busy = false }
            do {
                let folder = try DesignPackage.build(board: store.board, images: store.images, scope: scope, direction: direction)
                if share {
                    let zip = try DesignPackage.zip(folder)
                    ShareSheet.present(zip, from: anchor)
                } else {
                    exporter.export(folder) { ok in
                        if ok { store.showToast("Saved for Claude Design"); dismiss() }
                    }
                }
            } catch {
                store.showToast("Couldn’t build the export")
            }
        }
    }
}

/// Saves a folder to a location the user picks in Files.
@MainActor
final class FolderExporter: NSObject, UIDocumentPickerDelegate {
    private var done: ((Bool) -> Void)?

    func export(_ folder: URL, done: @escaping (Bool) -> Void) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              var top = scene.keyWindow?.rootViewController else { done(false); return }
        while let p = top.presentedViewController { top = p }
        self.done = done
        let picker = UIDocumentPickerViewController(forExporting: [folder], asCopy: true)
        picker.delegate = self
        top.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done?(true); done = nil }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done?(false); done = nil }
}
