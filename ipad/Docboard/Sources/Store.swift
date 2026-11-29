import SwiftUI
import PencilKit
import Observation

enum BoardView: String, CaseIterable, Identifiable {
    case board, strip, script
    var id: String { rawValue }
    var label: String { self == .script ? "A/V script" : rawValue.capitalized }
    var short: String { self == .script ? "Script" : rawValue.capitalized }
    var symbol: String {
        switch self {
        case .board: return "square.grid.2x2"
        case .strip: return "rectangle.split.3x1"
        case .script: return "doc.plaintext"
        }
    }
}

enum CardSize: String, CaseIterable, Identifiable {
    case small = "Small", medium = "Medium", large = "Large"
    var id: String { rawValue }
    var min: CGFloat { switch self { case .small: return 180; case .medium: return 220; case .large: return 300 } }
}

struct Toast: Equatable {
    let id = UUID()
    var message: String
    var undoSerial: Int? = nil
    var undo: (() -> Void)? = nil
    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

struct ConfirmRequest: Identifiable {
    let id = UUID()
    var title: String
    var message: String?
    var action: String
    var destructive = true
    var perform: () -> Void
}

@MainActor
@Observable
final class BoardStore {
    // Data
    private(set) var board: Board
    // UI state
    var view: BoardView = .board
    var selId: String?
    var sketchOpen = false
    var toast: Toast?
    var activeSeq: String?
    var jump: (id: String, token: UUID)?
    var dragId: String?
    var overId: String?
    var confirm: ConfirmRequest?
    var menuOpen = false
    var drawer = false
    var importRequested = false
    var exportRequested = false
    var designExport: DesignExportRequest?
    var syncOpen = false
    var glossaryOpen = false

    @ObservationIgnored let images: ImageStore
    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private(set) var undoSerial = 0
    /// Bumped on every board change; sync uses it to tell whether the board moved while it was busy.
    @ObservationIgnored private(set) var editSerial = 0
    @ObservationIgnored var onEdit: (() -> Void)?
    let sync = SyncManager()

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Docboard", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("board.json")
        images = ImageStore(dir: base.appendingPathComponent("images", isDirectory: true))
        if let d = try? Data(contentsOf: fileURL), let b = try? JSONDecoder().decode(Board.self, from: d) {
            board = b
        } else {
            board = .sample()
        }
        if ProcessInfo.processInfo.arguments.contains("-resetBoard") { board = .sample() }
        let keep = Set(board.shots.flatMap { [$0.frame.photo, $0.frame.drawing, $0.frame.legacyInk, $0.frame.img].compactMap { $0 } })
        images.collectGarbage(keeping: keep.union(SyncManager.retainedMediaNames()))
        applyLaunchArguments()
        sync.attach(self)
    }

    /// Debug launch arguments, mirroring the prototype's URL params (used for screenshots).
    private func applyLaunchArguments() {
        let d = UserDefaults.standard
        if let v = d.string(forKey: "view"), let bv = BoardView(rawValue: v) { view = bv }
        if d.object(forKey: "sel") != nil {
            let ids = board.orderedIds
            if !ids.isEmpty { selId = ids[min(ids.count - 1, max(0, d.integer(forKey: "sel")))] }
            sketchOpen = d.bool(forKey: "sketch")
        }
    }

    var layout: BoardLayout { BoardLayout(board) }
    var selected: Shot? { board.shot(selId) }

    // MARK: Persistence

    private func scheduleSave() {
        editSerial += 1
        onEdit?()
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel(); saveTask = nil
        do {
            let d = try JSONEncoder().encode(board)
            try d.write(to: fileURL, options: .atomic)
        } catch {
            showToast("Couldn’t save. Export a backup.")
        }
    }

    /// A merged board from Google Drive sync. Not undoable (undo would only fight the other device).
    func applySynced(_ b: Board) {
        board = b
        if let id = selId, b.shot(id) == nil { selId = nil; sketchOpen = false }
        undoManager?.removeAllActions()
        undoSerial += 1
        saveNow()
    }

    // MARK: Undo plumbing

    private func registerUndo(_ name: String, _ handler: @escaping (BoardStore) -> Void) {
        guard let um = undoManager else { return }
        um.registerUndo(withTarget: self) { handler($0) }
        um.setActionName(name)
        undoSerial += 1
    }

    private func setBoard(_ b: Board, undo name: String?) {
        let old = board
        board = b
        scheduleSave()
        if let name { registerUndo(name) { $0.setBoard(old, undo: name) } }
    }

    // MARK: Board-level

    func setTitle(_ t: String) { board.title = t; scheduleSave() }

    func setAspect(_ a: Aspect) {
        let old = board.aspect
        guard a != old else { return }
        board.aspect = a; scheduleSave()
        registerUndo("Frame Aspect") { $0.setAspect(old) }
    }

    func replaceBoard(_ b: Board, name: String) {
        setBoard(b, undo: name)
        selId = nil; sketchOpen = false; menuOpen = false
    }

    // MARK: Shots

    func setShot<V: Equatable>(_ id: String, _ kp: WritableKeyPath<Shot, V>, _ value: V, undo name: String? = nil) {
        guard let i = board.shots.firstIndex(where: { $0.id == id }) else { return }
        let old = board.shots[i][keyPath: kp]
        guard old != value else { return }
        board.shots[i][keyPath: kp] = value
        scheduleSave()
        if let name { registerUndo(name) { $0.setShot(id, kp, old, undo: name) } }
    }

    func binding<V: Equatable>(_ id: String, _ kp: WritableKeyPath<Shot, V>, default d: V) -> Binding<V> {
        Binding(get: { [weak self] in self?.board.shot(id)?[keyPath: kp] ?? d },
                set: { [weak self] in self?.setShot(id, kp, $0) })
    }

    func setDuration(_ id: String, _ v: Int) {
        setShot(id, \.dur, max(0, min(36000, v)), undo: "Duration")
    }

    private func insert(_ s: Shot, at idx: Int, name: String) {
        board.shots.insert(s, at: min(max(0, idx), board.shots.count))
        scheduleSave()
        registerUndo(name) { $0.remove(s.id, name: name) }
    }

    private func remove(_ id: String, name: String) {
        guard let i = board.shots.firstIndex(where: { $0.id == id }) else { return }
        let s = board.shots.remove(at: i)
        if selId == id { selId = nil; sketchOpen = false }
        scheduleSave()
        registerUndo(name) { st in st.insert(s, at: i, name: name); st.selId = s.id }
    }

    func addShot(seqId: String? = nil, after: String? = nil) {
        var seq = seqId, afterId = after
        if seq == nil {
            if let cur = selected { seq = cur.seqId; afterId = cur.id } else { seq = board.sequences.last?.id }
        }
        guard let seq else { return }
        let ns = Shot(id: uid(), seqId: seq)
        let idx: Int
        if let afterId, let i = board.shots.firstIndex(where: { $0.id == afterId }) { idx = i + 1 }
        else if let last = board.shots.lastIndex(where: { $0.seqId == seq }) { idx = last + 1 }
        else { idx = board.shots.count }
        insert(ns, at: idx, name: "New Shot")
        selId = ns.id
        drawer = false
    }

    func duplicate(_ id: String) {
        guard let i = board.shots.firstIndex(where: { $0.id == id }) else { return }
        var ns = board.shots[i]; ns.id = uid()
        insert(ns, at: i + 1, name: "Duplicate Shot")
        selId = ns.id
        showToast("Shot duplicated")
    }

    func delete(_ id: String) {
        guard let s = board.shot(id), let i = board.shots.firstIndex(where: { $0.id == id }) else { return }
        remove(id, name: "Delete Shot")
        let serial = undoSerial
        showToast("Shot deleted", undoSerial: serial) { [weak self] in
            guard let self else { return }
            if self.undoSerial == serial, self.undoManager?.canUndo == true { self.undoManager?.undo() }
            else if self.board.shot(s.id) == nil { self.insert(s, at: i, name: "Delete Shot"); self.selId = s.id }
        }
    }

    /// Swap with the neighbour inside its sequence.
    func move(_ id: String, by d: Int) {
        guard let s = board.shot(id) else { return }
        let sib = board.shots.filter { $0.seqId == s.seqId }
        guard let j0 = sib.firstIndex(where: { $0.id == id }) else { return }
        let j = j0 + d
        guard j >= 0, j < sib.count else { showToast(d < 0 ? "Already first in its sequence" : "Already last in its sequence"); return }
        var b = board
        let a = b.shots.firstIndex(where: { $0.id == id })!, c = b.shots.firstIndex(where: { $0.id == sib[j].id })!
        b.shots.swapAt(a, c)
        setBoard(b, undo: d < 0 ? "Move Earlier" : "Move Later")
    }

    /// Drop `dragId` before `targetId` (taking its sequence), or at the end of `seqId`.
    func drop(_ dragId: String, before targetId: String?, seqId: String? = nil) {
        defer { self.dragId = nil; overId = nil }
        guard dragId != targetId, var d = board.shot(dragId) else { return }
        var b = board
        b.shots.removeAll { $0.id == dragId }
        if let targetId, let t = b.shots.firstIndex(where: { $0.id == targetId }) {
            d.seqId = b.shots[t].seqId
            b.shots.insert(d, at: t)
        } else if let seqId {
            d.seqId = seqId
            let last = b.shots.lastIndex(where: { $0.seqId == seqId })
            b.shots.insert(d, at: last.map { $0 + 1 } ?? b.shots.count)
        } else { return }
        setBoard(b, undo: "Move Shot")
    }

    // MARK: Sequences

    func addSequence() {
        let sq = FilmSequence(id: uid(), title: "Untitled sequence")
        var b = board; b.sequences.append(sq)
        setBoard(b, undo: "New Sequence")
        if view == .strip { view = .board }
        drawer = false
        requestJump(sq.id)
    }

    func setSeqTitle(_ id: String, _ t: String) {
        guard let i = board.sequences.firstIndex(where: { $0.id == id }) else { return }
        board.sequences[i].title = t; scheduleSave()
    }

    func deleteSequence(_ id: String) {
        let n = board.shots.filter { $0.seqId == id }.count
        let go = { [weak self] in
            guard let self else { return }
            if let s = self.selected, s.seqId == id { self.selId = nil }
            var b = self.board
            b.sequences.removeAll { $0.id == id }
            b.shots.removeAll { $0.seqId == id }
            self.setBoard(b, undo: "Delete Sequence")
            self.showToast("Sequence deleted", undoSerial: self.undoSerial) { [weak self] in self?.undoManager?.undo() }
        }
        if n > 0 {
            confirm = ConfirmRequest(title: "Delete this sequence and its \(n) shot\(n == 1 ? "" : "s")?", message: "You can undo this right after.", action: "Delete Sequence", perform: go)
        } else { go() }
    }

    func requestJump(_ id: String) {
        activeSeq = id
        jump = (id, UUID())
        drawer = false
    }

    // MARK: Selection

    func step(_ d: Int) {
        let ids = board.orderedIds
        guard !ids.isEmpty else { return }
        let i = ids.firstIndex(of: selId ?? "") ?? -1
        selId = ids[i < 0 ? 0 : max(0, min(ids.count - 1, i + d))]
    }

    // MARK: Frames

    func setFrame(_ id: String, _ f: FrameFiles, undo name: String) {
        setShot(id, \.frame, f, undo: name)
    }

    func removeFrame(_ id: String) {
        setFrame(id, .empty, undo: "Remove Frame")
        showToast("Frame removed", undoSerial: undoSerial) { [weak self] in self?.undoManager?.undo() }
    }

    /// New still for a shot. If the shot has ink, recomposite.
    func setPhoto(_ id: String, image: UIImage) {
        guard let jpeg = FrameRenderer.jpegForUpload(image), let name = images.write(jpeg, ext: "jpg"), let s = board.shot(id) else {
            showToast("Couldn’t read that image"); return
        }
        var f = s.frame
        f.photo = name
        if f.hasInk, let photo = UIImage(data: jpeg) {
            let size = board.aspect.canvasSize
            let comp = FrameRenderer.composite(photo: photo, legacyInk: images.image(f.legacyInk), drawing: images.drawing(f.drawing), size: size)
            f.img = comp.jpegData(compressionQuality: 0.88).flatMap { images.write($0, ext: "jpg") }
        } else {
            f.img = name
        }
        setFrame(id, f, undo: s.frame.photo == nil ? "Add Still" : "Replace Still")
    }

    func setPhoto(_ id: String, data: Data) {
        guard let img = UIImage(data: data) else { showToast("Couldn’t read that image"); return }
        setPhoto(id, image: img)
    }

    /// Save the sketch pad.
    func saveSketch(_ id: String, drawing: PKDrawing, keepLegacy: Bool) {
        guard let s = board.shot(id) else { return }
        var f = FrameFiles(photo: s.frame.photo, drawing: nil, legacyInk: keepLegacy ? s.frame.legacyInk : nil, img: s.frame.photo)
        let hasStrokes = !drawing.strokes.isEmpty
        if hasStrokes { f.drawing = images.write(drawing.dataRepresentation(), ext: "pkdrawing") }
        if f.hasInk {
            let size = board.aspect.canvasSize
            let comp = FrameRenderer.composite(photo: images.image(f.photo), legacyInk: images.image(f.legacyInk), drawing: hasStrokes ? drawing : nil, size: size)
            f.img = comp.jpegData(compressionQuality: 0.88).flatMap { images.write($0, ext: "jpg") }
        }
        setFrame(id, f, undo: "Sketch")
    }

    // MARK: Toast

    func showToast(_ msg: String, undoSerial: Int? = nil, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        withAnimation(T.ease) { toast = Toast(message: msg, undoSerial: undoSerial, undo: undo) }
        let t = toast?.id
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(undo == nil ? 2200 : 5000))
            guard !Task.isCancelled, let self, self.toast?.id == t else { return }
            withAnimation(T.ease) { self.toast = nil }
        }
    }

    // MARK: Claude Design export

    /// Opens the export sheet (after the ⋯ popover has had time to close, if it was open).
    func exportForDesign(_ scope: ExportScope) {
        let wasOpen = menuOpen
        menuOpen = false
        drawer = false
        let go: () -> Void = { [weak self] in self?.designExport = DesignExportRequest(scope: scope) }
        if wasOpen { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { go() } } else { go() }
    }

    // MARK: Board actions with confirmation

    func newBoardAsk() {
        menuOpen = false
        confirm = ConfirmRequest(title: "Start a blank board?", message: "Export a backup first if you want to keep this one. You can also undo right after.", action: "Start Blank Board") { [weak self] in
            self?.replaceBoard(.blank(), name: "New Board"); self?.view = .board
        }
    }

    func loadSampleAsk() {
        menuOpen = false
        confirm = ConfirmRequest(title: "Replace this board with the sample?", message: "You can undo right after.", action: "Load Sample") { [weak self] in
            self?.replaceBoard(.sample(), name: "Load Sample")
        }
    }
}
