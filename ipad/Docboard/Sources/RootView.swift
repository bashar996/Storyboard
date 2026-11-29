import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    @AppStorage("sbOpen") private var sbOpen = true
    @AppStorage("theme") private var theme = ""
    @State private var openURL: URL?
    @FocusState private var keysFocused: Bool

    var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
            let m = Metrics(w: geo.size.width, h: geo.size.height)
            layout(m).environment(\.metrics, m)
        }
        .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
        .onAppear { store.undoManager = undoManager; keysFocused = true }
        .onChange(of: undoManager) { _, u in store.undoManager = u }
        .fullScreenCover(isPresented: Binding(get: { store.sketchOpen && store.selected != nil }, set: { store.sketchOpen = $0 })) {
            SketchView().environment(store)
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
        }
        .alert(store.confirm?.title ?? "", isPresented: Binding(get: { store.confirm != nil }, set: { if !$0 { store.confirm = nil } }), presenting: store.confirm) { req in
            Button(req.action, role: req.destructive ? .destructive : nil) { req.perform() }
            Button("Cancel", role: .cancel) {}
        } message: { req in
            if let m = req.message { Text(m) }
        }
        .fileImporter(isPresented: $store.importRequested, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { importFile(url) }
        }
        .onChange(of: store.exportRequested) { _, v in if v { store.exportRequested = false; exportBackup() } }
        .sheet(item: $store.designExport) { req in
            DesignExportSheet(scope: req.scope, board: store.board, selected: store.selId)
                .environment(store)
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
        }
        .sheet(isPresented: $store.syncOpen) {
            SyncSheet()
                .environment(store)
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
        }
        .sheet(isPresented: $store.glossaryOpen) {
            GlossarySheet()
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
        }
        .onChange(of: store.sync.phase) { _, p in
            if p == .choose && !store.syncOpen { store.menuOpen = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { store.syncOpen = true } }
        }
        .onOpenURL { url in openURL = url }
        .alert("Open this backup?", isPresented: Binding(get: { openURL != nil }, set: { if !$0 { openURL = nil } })) {
            Button("Replace Board", role: .destructive) { if let u = openURL { importFile(u) }; openURL = nil }
            Button("Cancel", role: .cancel) { openURL = nil }
        } message: {
            Text("“\(openURL?.lastPathComponent ?? "")” replaces the board on this iPad. You can undo right after.")
        }
    }

    @ViewBuilder
    private func layout(_ m: Metrics) -> some View {
        let hasSel = store.selected != nil
        let sbDocked = m.sbCapable && sbOpen && (!hasSel || m.w >= 1366)
        let showChips = !sbDocked && store.board.sequences.count > 1
        ZStack {
            Backdrop()
            VStack(spacing: 0) {
                HeaderBar(onSidebar: { toggleSidebar(m, hasSel: hasSel) }, sbDocked: sbDocked)
                    .padding(.horizontal, 10).padding(.top, 10)
                    .zIndex(30)
                HStack(alignment: .top, spacing: 10) {
                    if sbDocked {
                        SidebarView().frame(width: 264)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    MainArea(showChips: showChips)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if hasSel && m.docked {
                        ShotEditor(style: .docked)
                            .frame(width: m.inspW)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                }
                .padding(.horizontal, 10).padding(.top, 10)
                .padding(.bottom, m.compact ? 84 : 10)
            }
            .animation(T.ease, value: sbDocked)
            .animation(T.ease, value: hasSel && m.docked)

            // Sidebar as a drawer
            if store.drawer && !sbDocked {
                Scrim { store.drawer = false }.zIndex(61)
                HStack {
                    SidebarView(drawer: true).frame(width: 264).padding(10)
                    Spacer(minLength: 0)
                }
                .transition(.move(edge: .leading))
                .zIndex(62)
            }

            // Side sheet editor (medium widths)
            if hasSel && !m.docked && !m.compact {
                Scrim { store.selId = nil }.zIndex(63)
                HStack {
                    Spacer(minLength: 0)
                    ShotEditor(style: .side)
                        .frame(width: min(440, m.w - 20))
                        .padding(10)
                }
                .transition(.move(edge: .trailing))
                .zIndex(64)
            }

            // Bottom sheet editor (compact widths: Slide Over, narrow Split View)
            if hasSel && m.compact {
                Scrim { store.selId = nil }.zIndex(63)
                VStack {
                    Spacer(minLength: 24)
                    ShotEditor(style: .bottom)
                }
                .ignoresSafeArea(edges: .bottom)
                .transition(.move(edge: .bottom))
                .zIndex(64)
            }

            if m.compact && !hasSel {
                VStack { Spacer(); CompactTabBar() }
                    .padding(.horizontal, 10).padding(.bottom, 10)
                    .zIndex(40)
            }

            if let t = store.toast {
                VStack {
                    Spacer()
                    ToastView(toast: t)
                        .padding(.bottom, m.compact && !hasSel ? 90 : 24)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(95)
            }
        }
        .animation(T.ease, value: store.drawer)
        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.34), value: hasSel)
        .focusable()
        .focusEffectDisabled()
        .focused($keysFocused)
        .onKeyPress(phases: .down) { press in handleKey(press) }
    }

    private func toggleSidebar(_ m: Metrics, hasSel: Bool) {
        if m.sbCapable && (!hasSel || m.w >= 1366) { withAnimation(T.ease) { sbOpen.toggle() } }
        else { store.drawer.toggle() }
    }

    /// Bare-key shortcuts from the prototype (only when no text field has focus).
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        // Key presses bubble up from a focused TextField too, so step aside while text is being edited.
        if UIResponder.isEditingText { return .ignored }
        guard press.modifiers.isEmpty || press.modifiers == .shift else { return .ignored }
        switch press.key {
        case .leftArrow: store.step(-1); return .handled
        case .rightArrow: store.step(1); return .handled
        case .escape:
            if store.selId != nil || store.drawer || store.menuOpen { store.selId = nil; store.drawer = false; store.menuOpen = false; return .handled }
            return .ignored
        default: break
        }
        switch press.characters.lowercased() {
        case "n": store.addShot(); return .handled
        case "d": if store.selId != nil { store.sketchOpen = true; return .handled }
        default: break
        }
        return .ignored
    }

    private func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let b = try Backup.importBoard(data, images: store.images)
            store.replaceBoard(b, name: "Import Backup")
            store.showToast("Board imported", undoSerial: store.undoSerial) { [weak store] in store?.undoManager?.undo() }
        } catch {
            store.showToast("That file isn’t a storyboard backup")
        }
    }

    private func exportBackup() {
        store.menuOpen = false
        do {
            let data = try Backup.export(store.board, images: store.images)
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(Backup.fileName(store.board.title))
            try data.write(to: url)
            // Let the popover finish dismissing before presenting the share sheet.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { ShareSheet.present(url) }
        } catch {
            store.showToast("Couldn’t export the board")
        }
    }
}

@MainActor
extension UIResponder {
    private static weak var captured: UIResponder?

    /// True when a text field or text view is first responder (i.e. the user is typing).
    static var isEditingText: Bool {
        captured = nil
        UIApplication.shared.sendAction(#selector(captureFirstResponder), to: nil, from: nil, for: nil)
        return captured is UITextField || captured is UITextView
    }

    @objc private func captureFirstResponder() { UIResponder.captured = self }
}

struct Scrim: View {
    var onTap: () -> Void
    var body: some View {
        Color(red: 10 / 255, green: 10 / 255, blue: 14 / 255).opacity(0.32)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .transition(.opacity)
            .accessibilityLabel("Close")
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Header

struct HeaderBar: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    @Environment(\.colorScheme) private var scheme
    @AppStorage("theme") private var theme = ""
    var onSidebar: () -> Void
    var sbDocked: Bool

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 8) {
            IconButton(symbol: m.sbCapable ? "sidebar.left" : "line.3.horizontal", iconSize: 20,
                       label: m.sbCapable ? "Show or hide sidebar" : "Sequences and overview", action: onSidebar)
            LogoMark()
            TextField("Untitled documentary", text: Binding(get: { store.board.title }, set: { store.setTitle($0) }))
                .font(F.serif(m.titleSize, .medium))
                .foregroundStyle(T.ink)
                .tracking(-0.2)
                .submitLabel(.done)
                .padding(.horizontal, 4)
                .frame(minWidth: 60)
                .accessibilityLabel("Film title")
            if m.showRuntime {
                let L = store.layout
                HStack(spacing: 6) {
                    Image(systemName: "timer").font(.system(size: 14))
                    Text(fmtTime(L.total)).foregroundStyle(T.ink).font(F.mono(12.5, .semibold))
                    Text("· " + L.shotCountText)
                }
                .font(F.mono(12.5, .medium))
                .foregroundStyle(T.ink3)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 6)
            }
            if !m.compact { ViewSegment() }
            if store.sync.enabled || store.sync.phase == .signedOut {
                let bad = store.sync.phase == .error || store.sync.phase == .signedOut
                IconButton(symbol: SyncBadge.symbol(store.sync), iconSize: 19, tint: bad ? T.danger : T.ink2, label: "Google Drive sync: " + SyncBadge.line(store.sync)) {
                    store.syncOpen = true
                }
            }
            IconButton(symbol: scheme == .dark ? "sun.max" : "moon", iconSize: 19, label: "Light or dark") {
                theme = scheme == .dark ? "light" : "dark"
            }
            if !m.compact {
                Button { store.addShot() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 17, weight: .semibold))
                        Text("Shot").font(F.ui(14.5, .bold))
                    }
                    .padding(.leading, 10).padding(.trailing, 14)
                    .frame(height: m.hb)
                    .foregroundStyle(T.onAccent)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.accent))
                }
                .buttonStyle(PressStyle(scale: 0.97))
                .hoverEffect(.lift)
                .help("New shot (⌘N)")
            }
            IconButton(symbol: "ellipsis", iconSize: 19, bordered: true, label: "Board options") { store.menuOpen.toggle() }
                .popover(isPresented: $store.menuOpen, arrowEdge: .top) {
                    BoardMenu().environment(store)
                        .presentationCompactAdaptation(.popover)
                }
        }
        .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 8)
        .glass(16)
    }
}

struct ViewSegment: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var body: some View {
        HStack(spacing: 2) {
            ForEach(BoardView.allCases) { v in
                let on = store.view == v
                Button { withAnimation(T.ease) { store.view = v } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: v.symbol).font(.system(size: 15, weight: .medium))
                        Text(v.label).font(F.ui(13.5, .bold))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: m.hbIn)
                    .foregroundStyle(on ? T.ink : T.ink3)
                    .background {
                        if on { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(T.surface).shadow(color: T.shadow.opacity(0.12), radius: 1, y: 1) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.96))
                .hoverEffect(.highlight)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.inkRGB.opacity(0.06)))
        .fixedSize()
    }
}

// MARK: - ⋯ menu

struct BoardMenu: View {
    @Environment(BoardStore.self) private var store
    @AppStorage("cardSize") private var cardSize = CardSize.medium.rawValue
    @AppStorage("showAudio") private var showAudio = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text("Frame aspect").label11().padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 4)
                FlowLayout(spacing: 5) {
                    ForEach(Aspect.allCases, id: \.self) { a in
                        Chip(label: a.rawValue, active: store.board.aspect == a, height: 36, mono: true) { store.setAspect(a) }
                    }
                }
                .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 4)
                TermNote(term: store.board.aspect.rawValue, meaning: store.board.aspect.meaning)
                    .padding(.horizontal, 10).padding(.bottom, 8)

                Text("Card size").label11().padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 4)
                HStack(spacing: 5) {
                    ForEach(CardSize.allCases) { c in
                        Chip(label: c.rawValue, active: cardSize == c.rawValue, height: 36) { cardSize = c.rawValue }
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 4)
                Toggle(isOn: $showAudio) {
                    Text("Audio line on cards").font(F.ui(14.5, .semibold)).foregroundStyle(T.ink)
                }
                .tint(T.accent)
                .padding(.horizontal, 10).frame(minHeight: 44)

                Divider().overlay(T.line).padding(.horizontal, 6).padding(.vertical, 4)
                menuRow(store.sync.enabled ? SyncBadge.symbol(store.sync) : "icloud", store.sync.enabled ? "Google Drive sync: On" : "Sync with Google Drive…") {
                    store.menuOpen = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { store.syncOpen = true }
                }
                menuRow("character.book.closed", "Shot terms explained") {
                    store.menuOpen = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { store.glossaryOpen = true }
                }
                menuRow("sparkles", "Export for Claude Design…") { store.exportForDesign(.film) }
                menuRow("square.and.arrow.up", "Export backup…") { store.exportRequested = true }
                menuRow("square.and.arrow.down", "Import backup…") { store.menuOpen = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { store.importRequested = true } }
                Divider().overlay(T.line).padding(.horizontal, 6).padding(.vertical, 4)
                menuRow("doc.badge.plus", "Start a blank board") { store.newBoardAsk() }
                menuRow("book", "Load sample board", dim: true) { store.loadSampleAsk() }
                Text(store.sync.enabled ? "Saved on this iPad and synced with Google Drive\(store.sync.account.map { " (\($0))" } ?? "")." : "Saved on this iPad. Turn on Google Drive sync to keep it the same on your Mac.")
                    .font(F.ui(12.5)).foregroundStyle(T.ink3).lineSpacing(3)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface2))
                    .padding(6)
            }
            .padding(6)
        }
        .frame(width: 320)
        .frame(maxHeight: 560)
        .fixedSize(horizontal: false, vertical: true)
        .background(T.paper.opacity(0.6))
    }

    private func menuRow(_ symbol: String, _ title: String, dim: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(T.ink2).frame(width: 22)
                Text(title).font(F.ui(14.5, .semibold)).foregroundStyle(dim ? T.ink2 : T.ink)
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @Environment(BoardStore.self) private var store
    var drawer = false

    var body: some View {
        let L = store.layout
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Sequences").label11()
                        Spacer()
                        Text(fmtTime(L.total)).font(F.mono(12)).foregroundStyle(T.ink3)
                    }
                    .padding(.horizontal, 10).padding(.bottom, 8)
                    ForEach(L.seqs) { sq in
                        let on = store.selected?.seqId == sq.id
                        Button { store.requestJump(sq.id) } label: {
                            HStack(spacing: 6) {
                                Text(sq.num).font(F.mono(12, .semibold)).foregroundStyle(T.accent).frame(width: 24, alignment: .leading)
                                Text(sq.titleDisp).font(F.ui(14, .bold)).foregroundStyle(T.ink).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(fmtTime(sq.duration)).font(F.mono(11.5)).foregroundStyle(T.ink3)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .frame(minHeight: 42)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? T.inkRGB.opacity(0.06) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle(scale: 0.98))
                        .hoverEffect(.highlight)
                        .dropDestination(for: String.self) { items, _ in
                            guard let id = items.first.flatMap(ShotDrag.id) else { return false }
                            store.drop(id, before: nil, seqId: sq.id); return true
                        }
                        .contextMenu {
                            Button { store.exportForDesign(.sequences([sq.id])) } label: { Label("Export Sequence for Claude Design…", systemImage: "sparkles") }
                        }
                    }
                    Button { store.addSequence() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus").font(.system(size: 16))
                            Text("Add sequence").font(F.ui(14, .semibold))
                        }
                        .foregroundStyle(T.ink3)
                        .padding(.horizontal, 10).frame(minHeight: 42)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Footage mix").label11()
                    let mix = FootageType.allCases.filter { (L.typeDur[$0] ?? 0) > 0 }
                    GeometryReader { g in
                        HStack(spacing: 2) {
                            ForEach(mix, id: \.self) { t in
                                Rectangle().fill(t.color)
                                    .frame(width: max(0, (g.size.width - CGFloat(max(0, mix.count - 1)) * 2) * CGFloat(L.typeDur[t] ?? 0) / CGFloat(max(1, L.total))))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(height: 8)
                    .background(T.inkRGB.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    ForEach(mix, id: \.self) { t in
                        let d = L.typeDur[t] ?? 0
                        HStack(spacing: 8) {
                            Circle().fill(t.color).frame(width: 8, height: 8).frame(width: 10)
                            Text(t.rawValue).font(F.ui(13.5, .semibold)).foregroundStyle(T.ink)
                            Spacer()
                            Text(fmtTime(d)).font(F.mono(11.5)).foregroundStyle(T.ink3)
                            Text("\(L.total > 0 ? Int((Double(d) / Double(L.total) * 100).rounded()) : 0)%")
                                .font(F.mono(11.5)).foregroundStyle(T.ink3).frame(width: 36, alignment: .trailing)
                        }
                    }
                }
                .padding(.horizontal, 10)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Shot status").label11()
                    ForEach(ShotStatus.allCases, id: \.self) { s in
                        HStack(spacing: 8) {
                            Circle().fill(s.color).frame(width: 8, height: 8).frame(width: 10)
                            Text(s.label).font(F.ui(13.5, .semibold)).foregroundStyle(T.ink)
                            Spacer()
                            Text("\(L.statusCount[s] ?? 0)").font(F.mono(12)).foregroundStyle(T.ink3)
                        }
                    }
                }
                .padding(.horizontal, 10)

                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "applepencil").font(.system(size: 18))
                    Text("Tap any frame with Apple Pencil to start sketching it. Long-press a card to reorder or for more actions.")
                        .font(F.ui(13)).lineSpacing(3)
                }
                .foregroundStyle(T.accentInk)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.accentTint))
                .padding(.horizontal, 6)
            }
            .padding(.horizontal, 10).padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            ZStack { shape.fill(.ultraThinMaterial); shape.fill(T.glass.opacity(0.55)) }
                .overlay(shape.strokeBorder(T.glass.opacity(0.62), lineWidth: 1))
                .shadow(color: T.shadow.opacity(drawer ? 0.2 : 0.07), radius: drawer ? 30 : 16, y: drawer ? 24 : 12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Compact tab bar

struct CompactTabBar: View {
    @Environment(BoardStore.self) private var store
    var body: some View {
        HStack(spacing: 4) {
            ForEach(BoardView.allCases) { v in
                let on = store.view == v
                Button { store.view = v } label: {
                    VStack(spacing: 3) {
                        Image(systemName: v.symbol).font(.system(size: 19))
                        Text(v.short).font(F.ui(11.5, .bold))
                    }
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .foregroundStyle(on ? T.accentInk : T.ink3)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? T.accentTint : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
            }
            Button { store.addShot() } label: {
                Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                    .frame(width: 52, height: 52)
                    .foregroundStyle(T.onAccent)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(T.accent))
            }
            .buttonStyle(PressStyle(scale: 0.94))
            .accessibilityLabel("New shot")
        }
        .padding(6)
        .frame(height: 64)
        .glass(20, tint: 0.6)
    }
}

// MARK: - Toast

struct ToastView: View {
    @Environment(BoardStore.self) private var store
    var toast: Toast
    var body: some View {
        HStack(spacing: 12) {
            Text(toast.message).font(F.ui(14.5, .semibold))
            if let undo = toast.undo {
                Button("Undo") { undo(); withAnimation(T.ease) { store.toast = nil } }
                    .font(F.ui(14, .heavy))
                    .foregroundStyle(T.accentTint)
                    .padding(.horizontal, 10).frame(height: 32)
                    .buttonStyle(.plain)
            }
        }
        .foregroundStyle(T.bg)
        .padding(.leading, 18).padding(.trailing, toast.undo == nil ? 18 : 10).padding(.vertical, 10)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.ink))
        .shadow(color: T.shadow.opacity(0.25), radius: 15, y: 12)
        .fixedSize()
    }
}
