import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

enum EditorStyle { case docked, side, bottom }

struct ShotEditor: View {
    @Environment(BoardStore.self) private var store
    @Environment(\.metrics) private var m
    var style: EditorStyle
    @State private var dragY: CGFloat = 0
    @State private var dragStart = Date()
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var showFiles = false
    @State private var durText = ""
    @FocusState private var durFocused: Bool

    var body: some View {
        if let s = store.selected {
            let L = store.layout
            VStack(spacing: 0) {
                if style == .bottom { grabber }
                header(s, L)
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        framePanel(s)
                        section("Footage", info: true) {
                            FlowLayout(spacing: 6) {
                                ForEach(FootageType.allCases, id: \.self) { t in
                                    Chip(label: t.rawValue, active: s.type == t, dot: t.color, height: m.hbChip) { store.setShot(s.id, \.type, t, undo: "Footage") }
                                }
                            }
                            TermNote(term: s.type.rawValue, meaning: s.type.meaning)
                        }
                        section("Framing") {
                            FlowLayout(spacing: 6) {
                                ForEach(Framing.allCases, id: \.self) { f in
                                    Chip(label: f.rawValue, active: s.framing == f, height: m.hbChip) { store.setShot(s.id, \.framing, f, undo: "Framing") }
                                }
                            }
                            TermNote(term: "\(s.framing.rawValue) · \(s.framing.displayName)", meaning: s.framing.meaning)
                        }
                        section("Camera movement") {
                            FlowLayout(spacing: 6) {
                                ForEach(CameraMove.allCases, id: \.self) { mv in
                                    Chip(label: mv.rawValue, active: s.move == mv, height: m.hbChip) { store.setShot(s.id, \.move, mv, undo: "Movement") }
                                }
                            }
                            TermNote(term: s.move.rawValue, meaning: s.move.meaning)
                        }
                        section("Duration") { duration(s) }
                        section("Video — what we see") {
                            field(TextField("The image, the action, the subject…", text: store.binding(s.id, \.desc, default: ""), axis: .vertical)
                                .font(F.ui(16)).lineSpacing(4).lineLimit(3...))
                        }
                        section("Audio — VO, sync, music, SFX") {
                            field(TextField("ARTHUR (V.O.): …", text: store.binding(s.id, \.audio, default: ""), axis: .vertical)
                                .font(F.serif(19, .regular)).lineSpacing(3).lineLimit(3...))
                        }
                        section("Location · subject · source") {
                            field(TextField("Where, who, or archive reference", text: store.binding(s.id, \.loc, default: ""))
                                .font(F.ui(16)).submitLabel(.done), minHeight: 46)
                        }
                        section("Status") {
                            FlowLayout(spacing: 6) {
                                ForEach(ShotStatus.allCases, id: \.self) { st in
                                    Chip(label: st.label, active: s.status == st, dot: st.color, height: m.hbChip) { store.setShot(s.id, \.status, st, undo: "Status") }
                                }
                            }
                            TermNote(term: s.status.label, meaning: s.status.meaning)
                        }
                        section("Sequence") {
                            FlowLayout(spacing: 6) {
                                ForEach(L.seqs) { sq in
                                    Chip(label: "\(sq.num) · \(sq.titleDisp)", active: s.seqId == sq.id, height: m.hbChip) {
                                        if sq.id != s.seqId { store.drop(s.id, before: nil, seqId: sq.id) }
                                    }
                                }
                            }
                        }
                        actions(s)
                    }
                    .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
                if style == .bottom { footer(s, L) }
            }
            .background {
                let shape = UnevenRoundedRectangle(cornerRadii: radii, style: .continuous)
                ZStack { shape.fill(.ultraThinMaterial); shape.fill(T.paper.opacity(0.92)) }
                    .overlay(shape.strokeBorder(T.glass.opacity(0.7), lineWidth: 1))
                    .shadow(color: T.shadow.opacity(style == .docked ? 0.07 : 0.22), radius: style == .docked ? 16 : 30, y: style == .bottom ? -12 : (style == .docked ? 12 : 24))
                    .ignoresSafeArea(edges: style == .bottom ? .bottom : [])
            }
            .clipShape(UnevenRoundedRectangle(cornerRadii: radii, style: .continuous))
            .offset(y: dragY)
            .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                let id = s.id
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) { store.setPhoto(id, data: data) }
                    else { store.showToast("Couldn’t read that image") }
                    photoItem = nil
                }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: url) { store.setPhoto(s.id, data: d) } else { store.showToast("Couldn’t read that image") }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { img in store.setPhoto(s.id, image: img) }.ignoresSafeArea()
            }
            .onDrop(of: [.image], isTargeted: nil) { providers in
                guard let p = providers.first else { return false }
                let id = s.id
                _ = p.loadDataRepresentation(for: .image) { d, _ in if let d { DispatchQueue.main.async { store.setPhoto(id, data: d) } } }
                return true
            }
        }
    }

    private var radii: RectangleCornerRadii {
        switch style {
        case .docked: return .init(topLeading: 18, bottomLeading: 18, bottomTrailing: 18, topTrailing: 18)
        case .side: return .init(topLeading: 20, bottomLeading: 20, bottomTrailing: 20, topTrailing: 20)
        case .bottom: return .init(topLeading: 22, bottomLeading: 0, bottomTrailing: 0, topTrailing: 22)
        }
    }

    // Drag down > 120pt, or a quick flick, closes the bottom sheet.
    private var grabber: some View {
        Capsule().fill(T.inkRGB.opacity(0.22)).frame(width: 40, height: 5)
            .frame(maxWidth: .infinity).frame(height: 22)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if dragY == 0 { dragStart = Date() }
                    dragY = max(0, v.translation.height)
                }
                .onEnded { v in
                    let fast = v.translation.height > 40 && Date().timeIntervalSince(dragStart) < 0.22
                    if v.translation.height > 120 || fast || v.predictedEndTranslation.height > 300 {
                        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)) { store.selId = nil }
                        dragY = 0
                    } else {
                        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.24)) { dragY = 0 }
                    }
                })
            .accessibilityLabel("Drag down to close")
    }

    private func header(_ s: Shot, _ L: BoardLayout) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SHOT \(L.nums[s.id] ?? "")").font(F.mono(11.5, .semibold)).tracking(1.15).foregroundStyle(T.accent)
                Text(store.board.sequences.first { $0.id == s.seqId }?.title.nonEmpty ?? "Untitled")
                    .font(F.serif(21, .medium)).foregroundStyle(T.ink).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if style != .bottom {
                IconButton(symbol: "chevron.left", iconSize: 18, label: "Previous shot (←)") { store.step(-1) }
                IconButton(symbol: "chevron.right", iconSize: 18, label: "Next shot (→)") { store.step(1) }
            }
            IconButton(symbol: "xmark", iconSize: 16, bordered: true, label: "Close (Esc)") { store.selId = nil }
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(T.line).frame(height: 1) }
    }

    private func framePanel(_ s: Shot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { store.sketchOpen = true } label: {
                T.frame
                    .aspectRatio(store.board.aspect.ratio, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 440)
                    .overlay {
                        if let img = s.frame.img { StoredImage(name: img, maxPixel: 1200) }
                        else {
                            ZStack {
                                ThirdsGuide()
                                VStack(spacing: 8) {
                                    Text(s.framing.rawValue).font(F.serif(44, .regular, italic: true)).foregroundStyle(T.inkRGB.opacity(0.42))
                                    HStack(spacing: 6) {
                                        Image(systemName: "applepencil").font(.system(size: 14))
                                        Text("Tap to sketch, or add a still").font(F.ui(13, .semibold))
                                    }
                                    .foregroundStyle(T.ink3)
                                }
                                .padding(16)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(T.inkRGB.opacity(0.06), lineWidth: 1))
            }
            .buttonStyle(PressStyle(scale: 0.99))
            .hoverEffect(.lift)
            .accessibilityLabel("Sketch this frame")

            FlowLayout(spacing: 8) {
                PrimaryButton(symbol: "pencil.tip.crop.circle", title: s.frame.img == nil ? "Sketch frame" : "Draw on frame") { store.sketchOpen = true }
                Menu {
                    Button { showPhotos = true } label: { Label("Photo Library", systemImage: "photo.on.rectangle") }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: { Label("Take Photo", systemImage: "camera") }
                    }
                    Button { showFiles = true } label: { Label("Choose File", systemImage: "folder") }
                } label: {
                    SecondaryButtonLabel(symbol: "photo.badge.plus", title: s.frame.photo == nil ? "Add still" : "Replace still")
                }
                .menuStyle(.button)
                .buttonStyle(PressStyle(scale: 0.97))
                if s.frame.img != nil {
                    IconButton(symbol: "rectangle.slash", iconSize: 17, tint: T.ink3, label: "Remove frame") { store.removeFrame(s.id) }
                }
            }
        }
    }

    private func duration(_ s: Shot) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                Button { store.setDuration(s.id, s.dur - 1) } label: {
                    Image(systemName: "minus").font(.system(size: 17)).frame(width: 46, height: 46).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(T.ink2).accessibilityLabel("Shorter")
                .buttonRepeatBehavior(.enabled)
                TextField("0", text: $durText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(F.mono(16, .semibold))
                    .frame(width: 64, height: 46)
                    .focused($durFocused)
                    .overlay(alignment: .leading) { Rectangle().fill(T.line).frame(width: 1) }
                    .overlay(alignment: .trailing) { Rectangle().fill(T.line).frame(width: 1) }
                    .onAppear { durText = "\(s.dur)" }
                    .onChange(of: s.dur) { _, v in if !durFocused { durText = "\(v)" } }
                    .onChange(of: s.id) { _, _ in durText = "\(store.selected?.dur ?? 0)" }
                    .onChange(of: durFocused) { _, f in if !f { commitDur(s.id) } }
                    .onSubmit { commitDur(s.id) }
                    .accessibilityLabel("Duration in seconds")
                Button { store.setDuration(s.id, s.dur + 1) } label: {
                    Image(systemName: "plus").font(.system(size: 17)).frame(width: 46, height: 46).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(T.ink2).accessibilityLabel("Longer")
                .buttonRepeatBehavior(.enabled)
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(T.line2, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("sec · \(fmtTime(s.dur))").font(F.mono(12.5)).foregroundStyle(T.ink3)
        }
    }

    private func commitDur(_ id: String) {
        let v = Int(durText.filter(\.isNumber)) ?? 0
        store.setDuration(id, v)
        durText = "\(store.board.shot(id)?.dur ?? v)"
    }

    private func actions(_ s: Shot) -> some View {
        HStack(spacing: 6) {
            Button { store.move(s.id, by: -1) } label: { SecondaryButtonLabel(symbol: "arrow.left", title: "Earlier") }
                .buttonStyle(PressStyle(scale: 0.97)).help("Move earlier")
            Button { store.move(s.id, by: 1) } label: { SecondaryButtonLabel(symbol: nil, title: "Later", trailingSymbol: "arrow.right") }
                .buttonStyle(PressStyle(scale: 0.97)).help("Move later")
            IconButton(symbol: "plus.square.on.square", iconSize: 16, bordered: true, label: "Duplicate") { store.duplicate(s.id) }
            Spacer(minLength: 4)
            Button(role: .destructive) { store.delete(s.id) } label: {
                HStack(spacing: 5) {
                    Image(systemName: "trash").font(.system(size: 15))
                    Text("Delete").font(F.ui(14, .bold))
                }
                .foregroundStyle(T.danger)
                .padding(.horizontal, 12).frame(height: m.hb)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.97))
            .hoverEffect(.highlight)
        }
        .padding(.top, 16)
        .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 1) }
    }

    private func footer(_ s: Shot, _ L: BoardLayout) -> some View {
        HStack(spacing: 6) {
            navButton("chevron.left", "Previous shot") { store.step(-1) }
            VStack(spacing: 3) {
                Text(L.nums[s.id] ?? "").font(F.mono(13, .semibold)).foregroundStyle(T.ink)
                Text("\((L.ordered.firstIndex(of: s.id) ?? 0) + 1) of \(L.ordered.count)").font(F.mono(11)).foregroundStyle(T.ink3)
            }
            .frame(maxWidth: .infinity)
            navButton("chevron.right", "Next shot") { store.step(1) }
            Button { store.sketchOpen = true } label: {
                HStack(spacing: 7) {
                    Image(systemName: "pencil.tip.crop.circle").font(.system(size: 18))
                    Text("Sketch").font(F.ui(15, .bold))
                }
                .padding(.leading, 12).padding(.trailing, 16).frame(height: 48)
                .foregroundStyle(T.onAccent)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.accent))
            }
            .buttonStyle(PressStyle(scale: 0.97))
        }
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 8)
        .background(T.paper.opacity(0.7).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 1) }
    }

    private func navButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 20))
                .frame(width: 48, height: 48)
                .foregroundStyle(T.ink2)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(T.surface))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(T.line2, lineWidth: 1))
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .accessibilityLabel(label)
    }

    private func section<C: View>(_ title: String, info: Bool = false, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Text(title).label11()
                Spacer(minLength: 0)
                if info {
                    Button { store.glossaryOpen = true } label: {
                        Label("What do these mean?", systemImage: "questionmark.circle")
                            .font(F.ui(12.5, .semibold)).foregroundStyle(T.accent)
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                }
            }
            content()
        }
    }

    private func field<V: View>(_ v: V, minHeight: CGFloat = 84) -> some View {
        v.foregroundStyle(T.ink)
            .padding(.horizontal, 13).padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(T.surface))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(T.line2, lineWidth: 1))
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Camera capture for location scouting stills.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
