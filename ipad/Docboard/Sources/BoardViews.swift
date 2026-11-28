import SwiftUI
import UniformTypeIdentifiers

enum ShotDrag {
    static let prefix = "docboard-shot:"
    static func token(_ id: String) -> String { prefix + id }
    static func id(_ s: String) -> String? { s.hasPrefix(prefix) ? String(s.dropFirst(prefix.count)) : nil }
}

struct MainArea: View {
    @Environment(BoardStore.self) private var store
    var showChips: Bool
    var body: some View {
        Group {
            switch store.view {
            case .board: BoardGrid(showChips: showChips)
            case .strip: StripView(showChips: showChips)
            case .script: ScriptView(showChips: showChips)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Sequence chips (sticky glass bar with scroll-spy)

struct SeqChipsBar: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var body: some View {
        let L = store.layout
        let active = store.activeSeq ?? L.seqs.first?.id
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(L.seqs) { sq in
                        let on = sq.id == active
                        Button { store.requestJump(sq.id) } label: {
                            HStack(spacing: 7) {
                                Text(sq.num).font(F.mono(11, .semibold)).foregroundStyle(T.accent)
                                Text(sq.titleDisp).font(F.ui(13.5, .bold)).foregroundStyle(on ? T.ink : T.ink2)
                                Text(fmtTime(sq.duration)).font(F.mono(11)).foregroundStyle(T.ink3)
                            }
                            .padding(.leading, 10).padding(.trailing, 12)
                            .frame(height: m.hbChip)
                            .background {
                                if on { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(T.surface).shadow(color: T.shadow.opacity(0.14), radius: 1, y: 1) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle(scale: 0.96))
                        .hoverEffect(.highlight)
                        .id(sq.id)
                    }
                    Button { store.addSequence() } label: {
                        Image(systemName: "plus").font(.system(size: 17)).foregroundStyle(T.ink3)
                            .frame(width: m.hbChip, height: m.hbChip).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New sequence")
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: active) { _, id in
                guard let id else { return }
                withAnimation(T.ease) { proxy.scrollTo(id, anchor: .leading) }
            }
        }
        .padding(5)
        .glass(14, tint: 0.6)
        .padding(.bottom, 6)
    }
}

// MARK: - Board (card grid)

struct BoardGrid: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    @AppStorage("cardSize") private var cardSize = CardSize.medium.rawValue
    var showChips: Bool
    @State private var tops: [String: CGFloat] = [:]
    @State private var atBottom = false
    @State private var spyLock = Date.distantPast

    var body: some View {
        let L = store.layout
        let cardMin = m.compact ? 156 : (CardSize(rawValue: cardSize) ?? .medium).min
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    ForEach(L.seqs) { sq in
                        SequenceSection(sq: sq, cardMin: cardMin, canDelete: L.seqs.count > 1)
                            .id(sq.id)
                            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("main")).minY } action: { tops[sq.id] = $0; spy(L) }
                    }
                    Button { store.addSequence() } label: {
                        SecondaryButtonLabel(symbol: "rectangle.stack.badge.plus", title: "New sequence")
                    }
                    .buttonStyle(PressStyle(scale: 0.97))
                    .hoverEffect(.lift)
                }
                .padding(.horizontal, m.mainPadH).padding(.top, m.mainPadV)
                .padding(.bottom, 120)
            }
            .coordinateSpace(.named("main"))
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) { if showChips { SeqChipsBar() } }
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 4
            } action: { _, v in atBottom = v; spy(L) }
            .onChange(of: store.jump?.token) { _, _ in
                guard let id = store.jump?.id else { return }
                spyLock = Date()
                withAnimation(T.ease) { proxy.scrollTo(id, anchor: .top) }
            }
            .onChange(of: store.selId) { _, id in
                // Keep the selected card visible when stepping with ← / → or the editor's arrows.
                guard let id else { return }
                withAnimation(T.ease) { proxy.scrollTo("card-" + id) }
            }
        }
    }

    /// Active = last section whose top is within 110pt of the top of the scroll area; the last one at the bottom.
    private func spy(_ L: BoardLayout) {
        guard Date().timeIntervalSince(spyLock) > 0.7, !L.seqs.isEmpty else { return }
        var act = L.seqs[0].id
        for sq in L.seqs where (tops[sq.id] ?? .infinity) <= 110 { act = sq.id }
        if atBottom { act = L.seqs[L.seqs.count - 1].id }
        if store.activeSeq != act { store.activeSeq = act }
    }
}

struct SequenceSection: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var sq: SeqInfo
    var cardMin: CGFloat
    var canDelete: Bool
    @State private var tileTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SequenceHeader(sq: sq, canDelete: canDelete)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: cardMin), spacing: m.gridGap, alignment: .top)], alignment: .leading, spacing: m.gridGap) {
                ForEach(sq.shots) { info in
                    ShotCard(info: info).id("card-" + info.id)
                }
                Button { store.addShot(seqId: sq.id) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 24, weight: .light))
                        Text("Add shot").font(F.ui(14, .semibold))
                    }
                    .foregroundStyle(tileTargeted ? T.accentInk : T.ink3)
                    .frame(maxWidth: .infinity, minHeight: 150)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tileTargeted ? T.glass.opacity(0.3) : .clear))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tileTargeted ? T.accent : T.line2, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.98))
                .hoverEffect(.highlight)
                .dropDestination(for: String.self) { items, _ in
                    guard let id = items.first.flatMap(ShotDrag.id) else { return false }
                    store.drop(id, before: nil, seqId: sq.id); return true
                } isTargeted: { tileTargeted = $0 }
            }
        }
    }
}

struct SequenceHeader: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var sq: SeqInfo
    var canDelete: Bool
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 14) { titleBlock; Spacer(minLength: 0); controls }
            VStack(alignment: .leading, spacing: 6) { titleBlock; controls }
        }
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(T.line2).frame(height: 1) }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(sq.label).font(F.mono(11.5, .semibold)).tracking(1.15).foregroundStyle(T.accent)
            TextField("Untitled sequence", text: Binding(get: { sq.seq.title }, set: { store.setSeqTitle(sq.id, $0) }))
                .font(F.serif(m.seqTitleSize, .medium))
                .tracking(-0.3)
                .foregroundStyle(T.ink)
                .submitLabel(.done)
                .accessibilityLabel("Sequence title")
        }
        .frame(minWidth: 220, alignment: .leading)
    }

    private var controls: some View {
        HStack(spacing: 6) {
            Text("\(sq.countText) · \(fmtTime(sq.duration))").font(F.mono(12)).foregroundStyle(T.ink3).lineLimit(1).fixedSize().padding(.trailing, 4)
            Button { store.addShot(seqId: sq.id) } label: {
                SecondaryButtonLabel(symbol: "plus", title: "Shot", height: m.hbIn)
            }
            .buttonStyle(PressStyle(scale: 0.97))
            .hoverEffect(.lift)
            .accessibilityLabel("Add a shot to this sequence")
            IconButton(symbol: "sparkles", size: m.hbIn, iconSize: 17, tint: T.ink3, label: "Export sequence for Claude Design") { store.exportForDesign(.sequences([sq.id])) }
                .help("Export this sequence for Claude Design")
            if canDelete {
                IconButton(symbol: "trash", size: m.hbIn, iconSize: 17, tint: T.ink3, label: "Delete sequence") { store.deleteSequence(sq.id) }
            }
        }
    }
}

// MARK: - Shot card

/// Frame thumbnail: image, or the rule-of-thirds placeholder.
struct FrameThumb: View {
    @Environment(BoardStore.self) private var store
    var shot: Shot
    var radius: CGFloat = 9
    var placeholderSize: CGFloat = 36
    var showMove = true
    var maxPixel: CGFloat = 640

    var body: some View {
        T.frame
            .aspectRatio(store.board.aspect.ratio, contentMode: .fit)
            .overlay {
                if let img = shot.frame.img {
                    StoredImage(name: img, maxPixel: maxPixel)
                } else {
                    ZStack {
                        ThirdsGuide()
                        VStack(spacing: 3) {
                            Text(shot.framing.rawValue).font(F.serif(placeholderSize, .regular, italic: true)).foregroundStyle(T.inkRGB.opacity(0.42))
                            if showMove {
                                Text(shot.move.rawValue.uppercased()).font(F.mono(10, .semibold)).tracking(1.2).foregroundStyle(T.ink3)
                            }
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct NumBadge: View {
    var text: String
    var body: some View {
        Text(text).font(F.mono(11, .semibold)).foregroundStyle(T.bg)
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 5).fill(T.ink))
    }
}

struct StatusDot: View {
    var status: ShotStatus
    var size: CGFloat = 10
    var body: some View {
        Circle().fill(status.color).frame(width: size, height: size)
            .overlay(Circle().stroke(T.card, lineWidth: 2))
            .accessibilityLabel(status.label)
    }
}

struct ShotCard: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    @AppStorage("showAudio") private var showAudioPref = true
    var info: ShotInfo
    @State private var targeted = false

    var body: some View {
        let s = info.shot
        let selected = store.selId == s.id
        VStack(alignment: .leading, spacing: 2) {
            FrameThumb(shot: s, placeholderSize: m.phSize)
                .overlay(alignment: .topLeading) { NumBadge(text: info.num).padding(7) }
                .overlay(alignment: .topTrailing) { StatusDot(status: s.status).padding(9) }
                .overlay(alignment: .bottomTrailing) {
                    Text(fmtTime(s.dur)).font(F.mono(11)).foregroundStyle(Color(hex: 0xFBF9F4))
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color(red: 20 / 255, green: 18 / 255, blue: 16 / 255).opacity(0.78)))
                        .padding(7)
                }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(s.type.color).frame(width: 7, height: 7)
                    Text(s.type.rawValue).font(F.ui(12.5, .bold)).foregroundStyle(T.ink)
                    Text("· \(s.framing.rawValue) · \(s.move.rawValue)").font(F.ui(12.5)).foregroundStyle(T.ink3).lineLimit(1)
                }
                Text(s.desc.isEmpty ? "No description yet" : s.desc)
                    .font(F.ui(14)).lineSpacing(2.5)
                    .foregroundStyle(s.desc.isEmpty ? T.ink3 : T.ink)
                    .lineLimit(2, reservesSpace: false)
                    .multilineTextAlignment(.leading)
                if showAudioPref && !m.compact && !s.audio.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("AUD").font(F.mono(9.5, .semibold)).tracking(0.95)
                        Text(s.audio).font(F.serif(14, .regular, italic: true)).lineLimit(1)
                    }
                    .foregroundStyle(T.ink3)
                }
            }
            .padding(.horizontal, 5).padding(.top, 8).padding(.bottom, 5)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.card))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(T.glass.opacity(0.6), lineWidth: 1))
        .cardShadow()
        .overlay {
            if selected { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(T.accent, lineWidth: 2).padding(-2) }
        }
        .overlay(alignment: .leading) {
            if targeted { Capsule().fill(T.accent).frame(width: 4).padding(.vertical, 2).offset(x: -8) }
        }
        .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 14, style: .continuous))
        .hoverEffect(.lift)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture { open(s.id) }
        .draggable(ShotDrag.token(s.id)) {
            // Drag previews render outside the view tree, so pass the store in explicitly.
            FrameThumb(shot: s, placeholderSize: 28).frame(width: 180).environment(store).onAppear { store.dragId = s.id }
        }
        .onDrop(of: [.utf8PlainText, .image], delegate: CardDrop(store: store, targetId: s.id, targeted: $targeted))
        .contextMenu { ShotMenu(id: s.id) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Shot \(info.num), \(s.type.rawValue), \(s.framing.rawValue), \(fmtTime(s.dur)). \(s.desc)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func open(_ id: String) {
        let pencil = TouchTypeTracker.lastType == .pencil
        TouchTypeTracker.lastType = .direct
        store.menuOpen = false
        store.selId = id
        if pencil { store.sketchOpen = true }
    }
}

/// Drop onto a card: another shot (insert before it, taking its sequence) or an image (becomes its still).
struct CardDrop: DropDelegate {
    let store: BoardStore
    let targetId: String
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.utf8PlainText, .image]) }
    func dropEntered(info: DropInfo) { targeted = info.hasItemsConforming(to: [.utf8PlainText]) || info.hasItemsConforming(to: [.image]) }
    func dropExited(info: DropInfo) { targeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: info.hasItemsConforming(to: [.image]) && !info.hasItemsConforming(to: [.utf8PlainText]) ? .copy : .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        if let p = info.itemProviders(for: [.image]).first, !info.hasItemsConforming(to: [.utf8PlainText]) {
            let target = targetId, store = store
            _ = p.loadDataRepresentation(for: .image) { data, _ in
                guard let data else { return }
                DispatchQueue.main.async { store.setPhoto(target, data: data) }
            }
            return true
        }
        guard let p = info.itemProviders(for: [.utf8PlainText]).first else { return false }
        let target = targetId, store = store
        _ = p.loadObject(ofClass: String.self) { s, _ in
            guard let s, let id = ShotDrag.id(s) else { return }
            DispatchQueue.main.async { store.drop(id, before: target) }
        }
        return true
    }
}

/// Long-press menu on a shot (native touch alternative to the prototype's mouse-only actions).
struct ShotMenu: View {
    @Environment(BoardStore.self) private var store
    var id: String
    var body: some View {
        let L = store.layout
        if let s = store.board.shot(id) {
            Button { store.selId = id; store.sketchOpen = true } label: { Label(s.frame.img == nil ? "Sketch Frame" : "Draw on Frame", systemImage: "pencil.tip.crop.circle") }
            Button { store.selId = id } label: { Label("Edit Shot", systemImage: "slider.horizontal.3") }
            Divider()
            Menu {
                ForEach(ShotStatus.allCases, id: \.self) { st in
                    Button { store.setShot(id, \.status, st, undo: "Status") } label: {
                        if st == s.status { Label(st.label, systemImage: "checkmark") } else { Text(st.label) }
                    }
                }
            } label: { Label("Status", systemImage: "circle.dashed") }
            Menu {
                ForEach(L.seqs) { sq in
                    Button { if sq.id != s.seqId { store.drop(id, before: nil, seqId: sq.id) } } label: {
                        if sq.id == s.seqId { Label("\(sq.num) · \(sq.titleDisp)", systemImage: "checkmark") } else { Text("\(sq.num) · \(sq.titleDisp)") }
                    }
                }
            } label: { Label("Move to Sequence", systemImage: "arrow.right.doc.on.clipboard") }
            Button { store.move(id, by: -1) } label: { Label("Move Earlier", systemImage: "arrow.left") }
            Button { store.move(id, by: 1) } label: { Label("Move Later", systemImage: "arrow.right") }
            Button { store.duplicate(id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            Divider()
            Button { store.exportForDesign(.shot(id)) } label: { Label("Export Shot for Claude Design…", systemImage: "sparkles") }
            Button { store.exportForDesign(.sequences([s.seqId])) } label: { Label("Export Sequence for Claude Design…", systemImage: "rectangle.stack") }
            Divider()
            Button(role: .destructive) { store.delete(id) } label: { Label("Delete Shot", systemImage: "trash") }
        }
    }
}

// MARK: - Strip (timeline)

struct StripView: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var showChips: Bool
    private let pps: CGFloat = 14

    var body: some View {
        let L = store.layout
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 28) {
                            ForEach(L.seqs) { sq in
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        Text(sq.label).font(F.mono(11.5, .semibold)).tracking(1.15).foregroundStyle(T.accent)
                                        Text(sq.titleDisp).font(F.serif(24, .medium)).foregroundStyle(T.ink).lineLimit(1).fixedSize()
                                        Text(fmtTime(sq.duration)).font(F.mono(11.5)).foregroundStyle(T.ink3)
                                    }
                                    .padding(.bottom, 8)
                                    .overlay(alignment: .bottom) { Rectangle().fill(T.line2).frame(height: 1) }
                                    HStack(alignment: .top, spacing: 6) {
                                        ForEach(sq.shots) { info in StripBlock(info: info, pps: pps).id("card-" + info.id) }
                                        StripAddTile(seqId: sq.id)
                                    }
                                }
                                .id(sq.id)
                            }
                        }
                        .padding(.horizontal, 2).padding(.top, 4).padding(.bottom, 18)
                    }
                    .onChange(of: store.jump?.token) { _, _ in
                        guard let id = store.jump?.id else { return }
                        withAnimation(T.ease) { proxy.scrollTo(id, anchor: .leading) }
                    }
                    .onChange(of: store.selId) { _, id in
                        guard let id else { return }
                        withAnimation(T.ease) { proxy.scrollTo("card-" + id) }
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: "hand.draw").font(.system(size: 15))
                    Text("Block width follows shot length. Swipe sideways to move through the film.").font(F.ui(13))
                }
                .foregroundStyle(T.ink3)
            }
            .padding(.horizontal, m.mainPadH).padding(.top, m.mainPadV).padding(.bottom, 110)
        }
        .safeAreaInset(edge: .top, spacing: 0) { if showChips { SeqChipsBar() } }
    }
}

struct StripBlock: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var info: ShotInfo
    var pps: CGFloat
    @State private var targeted = false

    var body: some View {
        let s = info.shot
        let w = (min(440, max(m.compact ? 132 : 150, CGFloat(s.dur) * pps))).rounded()
        let selected = store.selId == s.id
        VStack(alignment: .leading, spacing: 7) {
            Capsule().fill(s.type.color).frame(height: 4)
            T.frame
            .frame(maxWidth: .infinity)
            .frame(height: m.stripH)
            .overlay {
                if let img = s.frame.img { StoredImage(name: img, maxPixel: 900) }
                else { Text(s.framing.rawValue).font(F.serif(30, .regular, italic: true)).foregroundStyle(T.inkRGB.opacity(0.42)) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topLeading) { NumBadge(text: info.num).padding(7) }
            .overlay(alignment: .topTrailing) { StatusDot(status: s.status, size: 9).padding(9) }
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(T.accent, lineWidth: 2).padding(-2) }
            }
            .cardShadow()
            HStack {
                Text(fmtTime(info.tcIn)).foregroundStyle(T.ink3)
                Spacer()
                Text(fmtTime(s.dur)).foregroundStyle(T.ink)
            }
            .font(F.mono(11.5))
            Text(s.desc.isEmpty ? "No description yet" : s.desc).font(F.ui(13.5)).lineSpacing(2)
                .foregroundStyle(s.desc.isEmpty ? T.ink3 : T.ink).lineLimit(3)
            Text(s.audio.isEmpty ? "—" : s.audio).font(F.serif(14, .regular, italic: true)).foregroundStyle(T.ink3).lineLimit(2)
        }
        .frame(width: w, alignment: .leading)
        .overlay(alignment: .leading) {
            if targeted { Capsule().fill(T.accent).frame(width: 4).padding(.vertical, 2).offset(x: -5) }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            let pencil = TouchTypeTracker.lastType == .pencil
            TouchTypeTracker.lastType = .direct
            store.selId = s.id
            if pencil { store.sketchOpen = true }
        }
        .hoverEffect(.highlight)
        .draggable(ShotDrag.token(s.id)) { FrameThumb(shot: s, placeholderSize: 28).frame(width: 160).environment(store) }
        .onDrop(of: [.utf8PlainText, .image], delegate: CardDrop(store: store, targetId: s.id, targeted: $targeted))
        .contextMenu { ShotMenu(id: s.id) }
    }
}

struct StripAddTile: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var seqId: String
    @State private var targeted = false
    var body: some View {
        Button { store.addShot(seqId: seqId) } label: {
            Image(systemName: "plus").font(.system(size: 21, weight: .light))
                .foregroundStyle(targeted ? T.accentInk : T.ink3)
                .frame(width: 56, height: m.stripH)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(targeted ? T.accent : T.line2, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .padding(.top, 11)
        .accessibilityLabel("Add shot")
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first.flatMap(ShotDrag.id) else { return false }
            store.drop(id, before: nil, seqId: seqId); return true
        } isTargeted: { targeted = $0 }
    }
}

// MARK: - A/V script

struct ScriptView: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var showChips: Bool

    var body: some View {
        let L = store.layout
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 22) {
                    ForEach(L.seqs) { sq in
                        ScriptSection(sq: sq).id(sq.id)
                    }
                }
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, m.mainPadH).padding(.top, m.mainPadV).padding(.bottom, 120)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) { if showChips { SeqChipsBar() } }
            .onChange(of: store.jump?.token) { _, _ in
                guard let id = store.jump?.id else { return }
                withAnimation(T.ease) { proxy.scrollTo(id, anchor: .top) }
            }
        }
    }
}

struct ScriptSection: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var sq: SeqInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(sq.label).font(F.mono(11.5, .semibold)).tracking(1.15).foregroundStyle(T.accent)
                Text(sq.titleDisp).font(F.serif(m.seqTitleSize, .medium)).tracking(-0.3).foregroundStyle(T.ink).lineLimit(2)
                Spacer(minLength: 0)
                Text("\(sq.countText) · \(fmtTime(sq.duration))").font(F.mono(12)).foregroundStyle(T.ink3).fixedSize()
            }
            .padding(.bottom, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(T.line).frame(height: 1) }
            ForEach(sq.shots) { info in
                ScriptRow(info: info)
                    .overlay(alignment: .bottom) { Rectangle().fill(T.line).frame(height: 1) }
            }
            Button { store.addShot(seqId: sq.id) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus").font(.system(size: 15))
                    Text("Add shot").font(F.ui(13.5, .semibold))
                }
                .foregroundStyle(T.ink3)
                .padding(.leading, 10).padding(.trailing, 14).frame(height: 40)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(T.line2, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.97))
            .padding(.top, 14)
        }
        .padding(.horizontal, m.compact ? 16 : 28).padding(.top, m.compact ? 18 : 24).padding(.bottom, m.compact ? 16 : 20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(T.card))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(T.glass.opacity(0.75), lineWidth: 1))
        .cardShadow()
    }
}

struct ScriptRow: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var info: ShotInfo

    var body: some View {
        let s = info.shot
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 22) {
                numbers
                video.frame(minWidth: 300)
                audio.frame(minWidth: 240)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 22) { numbers; video }
                audio
            }
        }
        .padding(.vertical, 16)
        .id(s.id)
    }

    private var numbers: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(info.num).font(F.mono(14, .semibold)).foregroundStyle(T.ink)
            Text(fmtTime(info.tcIn)).font(F.mono(11.5)).foregroundStyle(T.ink3)
            Text("+" + fmtTime(info.shot.dur)).font(F.mono(11.5)).foregroundStyle(T.ink3)
        }
        .frame(width: 56, alignment: .leading)
    }

    private var video: some View {
        let s = info.shot
        return HStack(alignment: .top, spacing: 14) {
            FrameThumb(shot: s, radius: 8, placeholderSize: 22, showMove: false, maxPixel: 400)
                .frame(width: m.scriptThumb)
                .overlay {
                    if store.selId == s.id { RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(T.accent, lineWidth: 2).padding(-2) }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    let pencil = TouchTypeTracker.lastType == .pencil
                    TouchTypeTracker.lastType = .direct
                    store.selId = s.id
                    if pencil { store.sketchOpen = true }
                }
                .hoverEffect(.lift)
                .contextMenu { ShotMenu(id: s.id) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("VIDEO").font(F.mono(10, .semibold)).tracking(1.2).foregroundStyle(T.ink3).padding(.trailing, 4)
                    Circle().fill(s.type.color).frame(width: 7, height: 7)
                    Text(s.type.rawValue).font(F.ui(12.5, .bold)).foregroundStyle(T.ink)
                    Text("· \(s.framing.rawValue) · \(s.move.rawValue)").font(F.ui(12.5)).foregroundStyle(T.ink3).lineLimit(1)
                }
                TextField("What we see…", text: store.binding(s.id, \.desc, default: ""), axis: .vertical)
                    .font(F.ui(16)).lineSpacing(3)
                    .foregroundStyle(T.ink)
                    .lineLimit(2...)
            }
        }
    }

    private var audio: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("AUDIO").font(F.mono(10, .semibold)).tracking(1.2).foregroundStyle(T.ink3).frame(height: 18)
            TextField("VO, interview bite, music, SFX…", text: store.binding(info.id, \.audio, default: ""), axis: .vertical)
                .font(F.serif(19, .regular)).lineSpacing(2)
                .foregroundStyle(T.ink)
                .lineLimit(2...)
        }
    }
}
