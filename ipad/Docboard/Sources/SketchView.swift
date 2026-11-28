import SwiftUI
import PencilKit

struct SketchView: View {
    @Environment(BoardStore.self) private var store
    @State private var c = SketchController()
    @State private var shotId: String?
    @State private var askDiscard = false
    @State private var w: CGFloat = 1180
    @State private var flash: String?
    @FocusState private var focused: Bool

    var body: some View {
        let L = store.layout
        let s = store.selected
        GeometryReader { geo in
            VStack(spacing: 10) {
                topBar(s, L)
                canvasArea
                bottomBar(s, L)
            }
            .padding(10)
            .onAppear { w = geo.size.width }
            .onChange(of: geo.size.width) { _, v in w = v }
        }
        .background(T.bg.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let flash {
                Text(flash).font(F.ui(14.5, .semibold)).foregroundStyle(T.bg)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.ink))
                    .padding(.bottom, 90)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(phases: .down) { handleKey($0) }
        .onAppear { focused = true; c.onTwoFingerUndo = { show("Undo") } }
        .alert("Discard changes to this frame?", isPresented: $askDiscard) {
            Button("Discard", role: .destructive) { c.dirty = false; store.sketchOpen = false }
            Button("Keep Drawing", role: .cancel) {}
        }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
    }

    // MARK: Canvas

    private var canvasArea: some View {
        let aspect = store.board.aspect
        return GeometryReader { g in
            let maxW = g.size.width, maxH = g.size.height
            let fitW = min(maxW, maxH * aspect.ratio)
            ZStack {
                SketchCanvas(controller: c, drawingSize: aspect.canvasSize)
                    .frame(width: fitW, height: fitW / aspect.ratio)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: T.shadow.opacity(0.1), radius: 1, y: 1)
                    .shadow(color: T.shadow.opacity(0.16), radius: 30, y: 24)
                    .overlay(alignment: .topTrailing) {
                        if c.zoomed {
                            Button { c.resetZoom() } label: {
                                Label("Fit", systemImage: "arrow.down.right.and.arrow.up.left")
                                    .font(F.ui(13, .bold)).foregroundStyle(Color(hex: 0x1F1D1A))
                                    .padding(.horizontal, 12).frame(height: 34)
                                    .background(Capsule().fill(Color(hex: 0xFBF9F4).opacity(0.92)))
                                    .overlay(Capsule().strokeBorder(Color(hex: 0x1F1D1A).opacity(0.12)))
                            }
                            .buttonStyle(PressStyle())
                            .padding(10)
                            .transition(.opacity)
                        }
                    }
            }
            .frame(width: maxW, height: maxH)
        }
        .onAppear { DispatchQueue.main.async { loadShot() } }
        .onChange(of: store.board.aspect) { _, _ in DispatchQueue.main.async { loadShot() } }
    }

    private func loadShot() {
        guard let s = store.selected, let host = c.host else { return }
        shotId = s.id
        let ids = store.board.orderedIds
        let i = ids.firstIndex(of: s.id) ?? 0
        let prev = i > 0 ? store.board.shot(ids[i - 1]) : nil
        host.load(photo: store.images.image(s.frame.photo), legacyInk: store.images.image(s.frame.legacyInk),
                  drawing: store.images.drawing(s.frame.drawing), onion: store.images.image(prev?.frame.img))
    }

    private func commit() {
        guard c.dirty, let id = shotId, let host = c.host else { return }
        store.saveSketch(id, drawing: host.canvas.drawing, keepLegacy: host.hasLegacyInk)
        c.dirty = false
    }

    private func save() { commit(); store.sketchOpen = false }

    private func cancel() {
        if c.dirty { askDiscard = true } else { store.sketchOpen = false }
    }

    private func go(_ d: Int) {
        let ids = store.board.orderedIds
        guard let cur = shotId, let i = ids.firstIndex(of: cur) else { return }
        let n = i + d
        guard n >= 0, n < ids.count else { show(d > 0 ? "Last shot" : "First shot"); return }
        commit()
        store.selId = ids[n]
        loadShot()
    }

    private func show(_ msg: String) {
        withAnimation(T.ease) { flash = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(T.ease) { if flash == msg { flash = nil } } }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        if press.modifiers.contains(.command) {
            if press.characters.lowercased() == "z" { press.modifiers.contains(.shift) ? c.redo() : c.undo(); return .handled }
            return .ignored
        }
        if press.key == .escape { save(); return .handled }
        let ch = press.characters.lowercased()
        if let t = SketchTool.allCases.first(where: { String($0.key) == ch }) { c.tool = t; return .handled }
        if ch == "[" { c.stepSize(-1); return .handled }
        if ch == "]" { c.stepSize(1); return .handled }
        return .ignored
    }

    // MARK: Bars

    private func topBar(_ s: Shot?, _ L: BoardLayout) -> some View {
        HStack(spacing: 8) {
            IconButton(symbol: "xmark", iconSize: 17, label: "Discard changes") { cancel() }
            VStack(alignment: .leading, spacing: 1) {
                Text("SHOT \(s.flatMap { L.nums[$0.id] } ?? "")").font(F.mono(11.5, .semibold)).tracking(1.15).foregroundStyle(T.accent)
                Text(s.map { shot in shot.desc.isEmpty ? (store.board.sequences.first { q in q.id == shot.seqId }?.title ?? "Untitled") : shot.desc } ?? "")
                    .font(F.serif(18, .medium)).foregroundStyle(T.ink).lineLimit(1)
            }
            .frame(minWidth: 80, maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 6)
            FlowLayout(spacing: 8) {
                segment {
                    ForEach(SketchTool.allCases) { t in
                        segButton(on: c.tool == t, width: 44, label: t.title) { c.tool = t } content: {
                            Image(systemName: t.symbol).font(.system(size: 19))
                        }
                    }
                }
                segment {
                    ForEach(SketchSize.all) { z in
                        segButton(on: c.size == z.k, width: 40, label: z.title) { c.size = z.k } content: {
                            Circle().fill(T.ink).frame(width: z.d, height: z.d)
                        }
                    }
                }
                HStack(spacing: 4) {
                    ForEach(SketchColor.all) { col in
                        let on = c.color == col.hex && c.tool != .eraser
                        Button {
                            c.color = col.hex
                            if c.tool == .eraser { c.tool = c.previousTool == .eraser ? .pen : c.previousTool }
                        } label: {
                            Circle().fill(Color(hex: col.hex)).frame(width: 34, height: 34)
                                .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                                .padding(3)
                                .overlay(Circle().strokeBorder(on ? T.accent : .clear, lineWidth: 2))
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressStyle(scale: 0.92))
                        .accessibilityLabel(col.title)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                HStack(spacing: 2) {
                    IconButton(symbol: "arrow.uturn.backward", iconSize: 18, label: "Undo (⌘Z · two-finger tap)") { c.undo() }
                        .opacity(c.canUndo ? 1 : 0.4)
                    IconButton(symbol: "arrow.uturn.forward", iconSize: 18, label: "Redo (⇧⌘Z)") { c.redo() }
                        .opacity(c.canRedo ? 1 : 0.4)
                    IconButton(symbol: "trash", iconSize: 18, label: "Clear drawing") { c.clear() }
                }
            }
            .fixedSize(horizontal: w >= 1100, vertical: false)
        }
        .padding(7)
        .glass(16, tint: 0.6)
    }

    private func bottomBar(_ s: Shot?, _ L: BoardLayout) -> some View {
        let idx = s.flatMap { L.ordered.firstIndex(of: $0.id) } ?? 0
        return HStack(spacing: 8) {
            HStack(spacing: 2) {
                IconButton(symbol: "chevron.left", iconSize: 18, label: "Save and go to previous shot") { go(-1) }
                Text("\(idx + 1) / \(L.ordered.count)").font(F.mono(12.5, .semibold)).foregroundStyle(T.ink2).frame(minWidth: 64)
                IconButton(symbol: "chevron.right", iconSize: 18, label: "Save and go to next shot") { go(1) }
            }
            FlowLayout(spacing: 6) {
                toggle("square.3.layers.3d", "Previous frame", c.onion, help: "Show the previous shot faintly underneath for continuity") { c.onion.toggle() }
                toggle("square.grid.3x3", "Thirds", c.thirds, help: "Rule-of-thirds guide") { c.thirds.toggle() }
                toggle("applepencil", "Pencil only", c.pencilOnly, help: "Only Apple Pencil draws. Fingers pan and zoom; two-finger tap undoes.") {
                    c.pencilToggleTouched = true; c.pencilOnly.toggle()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if w >= 1100 {
                Text(c.pencilOnly ? "Pressure and tilt shading · pinch to zoom · two-finger tap to undo" : "Draw with Pencil or finger · pinch to zoom")
                    .font(F.ui(12.5)).foregroundStyle(T.ink3).lineLimit(1).padding(.horizontal, 6)
            }
            Button { save() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .semibold))
                    Text("Done").font(F.ui(15, .bold))
                }
                .padding(.leading, 14).padding(.trailing, 18).frame(height: 44)
                .foregroundStyle(T.onAccent)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.accent))
            }
            .buttonStyle(PressStyle(scale: 0.97))
            .hoverEffect(.lift)
        }
        .padding(7)
        .glass(16, tint: 0.6)
    }

    private func segment<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 2) { content() }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.inkRGB.opacity(0.06)))
    }

    private func segButton<C: View>(on: Bool, width: CGFloat, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content()
                .frame(width: width, height: 44)
                .foregroundStyle(on ? T.accentInk : T.ink3)
                .background {
                    if on { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(T.surface).shadow(color: T.shadow.opacity(0.14), radius: 1, y: 1) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .hoverEffect(.highlight)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .help(label)
    }

    private func toggle(_ symbol: String, _ label: String, _ on: Bool, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 15))
                if w >= 700 { Text(label).font(F.ui(13.5, .semibold)) }
            }
            .padding(.leading, 9).padding(.trailing, w >= 700 ? 12 : 9)
            .frame(height: 42)
            .foregroundStyle(on ? T.accentInk : T.ink2)
            .background(Capsule().fill(on ? T.accentTint : .clear))
            .overlay(Capsule().strokeBorder(on ? T.accent : T.line2, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .help(help)
    }
}
