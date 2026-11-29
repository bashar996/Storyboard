import Foundation
import UIKit
import CryptoKit
import Observation
import AuthenticationServices

/// Keeps the board in step with Google Drive (see SyncCore.swift for the format).
@MainActor
@Observable
final class SyncManager {
    enum Phase: Equatable { case off, signingIn, idle, syncing, ok, error, signedOut, choose }

    struct Choice: Equatable {
        var title: String
        var shots: Int
        var sequences: Int
        var device: String
        var savedAt: Date?
    }

    private(set) var phase: Phase = .off
    private(set) var message: String?
    private(set) var choice: Choice?
    private(set) var account: String?
    private(set) var lastSync: Date?
    let isFolder: Bool
    var configured: Bool { isFolder || GoogleAuth.isConfigured }
    var enabled: Bool { st.enabled }

    private struct State: Codable {
        var deviceId: String?
        var enabled = false
        var account: String?
        var lastSync: Date?
        var aliases: [String: String] = [:]   // local file name -> media name (files from before names were hashes)
        var inkCache: [String: String] = [:]  // "drawing|legacyInk|WxH" -> rendered ink PNG name
    }

    @ObservationIgnored private weak var store: BoardStore?
    @ObservationIgnored private var st = State()
    @ObservationIgnored private var published: SyncDoc?
    @ObservationIgnored private var remote: SyncRemote?
    @ObservationIgnored private var opened = false
    @ObservationIgnored private var others: [String: (stamp: String, doc: SyncDoc)] = [:]
    @ObservationIgnored private var remoteMedia = Set<String>()
    @ObservationIgnored private var pendingRemote: SyncDoc?
    @ObservationIgnored private var lastWritten: SyncDoc?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var poller: Task<Void, Never>?
    @ObservationIgnored private let auth = GoogleAuth()
    @ObservationIgnored private let folder: URL?

    private static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Docboard/sync", isDirectory: true)
    }
    private static var statePath: URL { dir.appendingPathComponent("state.json") }
    private static var publishedPath: URL { dir.appendingPathComponent("published.json") }

    /// Media files the sync state still points at, so the image store's clean-up keeps them.
    static func retainedMediaNames() -> Set<String> {
        guard let d = try? Data(contentsOf: statePath), let s = try? JSONDecoder().decode(State.self, from: d) else { return [] }
        return Set(s.aliases.values).union(s.inkCache.values)
    }

    init() {
        let f = UserDefaults.standard.string(forKey: "syncFolder")
        folder = f.map { URL(fileURLWithPath: $0, isDirectory: true) }
        isFolder = folder != nil
        try? FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: Self.statePath), let s = try? JSONDecoder().decode(State.self, from: d) { st = s }
        if let d = try? Data(contentsOf: Self.publishedPath) { published = try? JSONDecoder().decode(SyncDoc.self, from: d) }
        if st.deviceId == nil { st.deviceId = "ipad-" + UUID().uuidString.lowercased(); saveState() }
        if isFolder { st.enabled = true }
        account = st.account
        lastSync = st.lastSync
        phase = st.enabled ? .idle : .off
    }

    func attach(_ store: BoardStore) {
        self.store = store
        store.onEdit = { [weak self] in self?.schedule(2.5) }
        if st.enabled { startPolling(); schedule(0.5) }
    }

    private func saveState() {
        if let d = try? JSONEncoder().encode(st) { try? d.write(to: Self.statePath, options: .atomic) }
    }
    private func savePublished() {
        if let p = published, let d = try? JSONEncoder().encode(p) { try? d.write(to: Self.publishedPath, options: .atomic) }
        else { try? FileManager.default.removeItem(at: Self.publishedPath) }
    }

    // MARK: Board ⇄ plain

    private static func sha(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    private func mediaName(_ local: String?) -> String? {
        guard let local, let images = store?.images else { return nil }
        if SyncCore.isMediaName(local) { return local }
        if let h = st.aliases[local] { return h }
        guard let d = images.data(local) else { return nil }
        let ext = (local as NSString).pathExtension.lowercased()
        let name = Self.sha(d) + "." + (ext == "png" || ext == "pkdrawing" ? ext : "jpg")
        images.writeNamed(d, name)
        st.aliases[local] = name
        return name
    }

    private func inkKey(_ drawing: String?, _ legacy: String?, _ size: CGSize) -> String {
        "\(drawing ?? "")|\(legacy ?? "")|\(Int(size.width))x\(Int(size.height))"
    }

    /// The ink as a PNG (what the Mac edits), rendered once per drawing.
    private func inkName(_ f: FrameFiles, size: CGSize) -> String? {
        guard let images = store?.images else { return nil }
        let k = inkKey(f.drawing, f.legacyInk, size)
        if let n = st.inkCache[k], remoteMedia.contains(n) || images.data(n) != nil { return n }
        let png = FrameRenderer.ink(drawing: images.drawing(f.drawing), legacyInk: images.image(f.legacyInk), size: size).pngData()
        guard let png, let n = images.write(png, ext: "png") else { return nil }
        st.inkCache[k] = n
        return n
    }

    private func plainFrame(_ f: FrameFiles, size: CGSize) -> PlainFrame {
        var p = PlainFrame(photo: mediaName(f.photo), img: mediaName(f.img))
        if f.drawing != nil {
            p.ink = inkName(f, size: size)
            if f.legacyInk == nil { p.drawing = mediaName(f.drawing); p.inkSig = p.ink }
        } else if let l = f.legacyInk {
            p.ink = mediaName(l)
        }
        return p.cleaned
    }

    private func plain(_ b: Board) -> PlainBoard {
        let size = b.aspect.canvasSize
        return PlainBoard(title: b.title, aspect: b.aspect.rawValue, sequences: b.sequences, shots: b.shots.map { s in
            PlainShot(id: s.id, seqId: s.seqId, type: s.type.rawValue, framing: s.framing.rawValue, move: s.move.rawValue, dur: Double(s.dur),
                      desc: s.desc, audio: s.audio, loc: s.loc, status: s.status.rawValue, frame: plainFrame(s.frame, size: size))
        })
    }

    private func board(from p: PlainBoard, current: Board) -> Board {
        let aspect = Aspect(rawValue: p.aspect) ?? .wide
        let size = aspect.canvasSize
        let cur = Dictionary(current.shots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let shots = p.shots.map { ps -> Shot in
            var f: FrameFiles
            if let c = cur[ps.id], plainFrame(c.frame, size: size) == ps.frame {
                f = c.frame
            } else {
                let pf = ps.frame
                f = FrameFiles(photo: pf.photo, drawing: nil, legacyInk: nil, img: pf.img ?? pf.photo)
                if let ink = pf.ink {
                    if let d = pf.drawing, pf.inkSig == ink {
                        f.drawing = d
                        st.inkCache[inkKey(d, nil, size)] = ink
                    } else {
                        f.legacyInk = ink
                    }
                }
            }
            return Shot(id: ps.id, seqId: ps.seqId, type: FootageType(rawValue: ps.type) ?? .broll, framing: Framing(rawValue: ps.framing) ?? .WS,
                        move: CameraMove(rawValue: ps.move) ?? .Static, dur: max(0, min(36000, Int(ps.dur.rounded()))), desc: ps.desc,
                        audio: ps.audio, loc: ps.loc, status: ShotStatus(rawValue: ps.status) ?? .planned, frame: f)
        }
        var seqs = p.sequences
        if seqs.isEmpty { seqs = current.sequences.isEmpty ? [FilmSequence(id: uid(), title: "Sequence 1")] : [current.sequences[0]] }
        return Board(title: p.title, aspect: aspect, sequences: seqs, shots: shots)
    }

    // MARK: Remote

    private func makeRemote() -> SyncRemote {
        if let folder { return FolderRemote(dir: folder) }
        return DriveRemote(auth: auth)
    }

    private func openRemote() async throws {
        if remote == nil { remote = makeRemote() }
        guard let remote, !opened else { return }
        if let acct = try await remote.open() { st.account = acct; account = acct }
        remoteMedia = try await remote.listMedia()
        opened = true
        saveState()
    }

    private func readOthers() async throws -> [SyncDoc] {
        guard let remote else { return [] }
        let mine = (st.deviceId ?? "") + ".json"
        var live = Set<String>()
        for f in try await remote.listDevices() where f.name != mine {
            live.insert(f.ref)
            if others[f.ref]?.stamp == f.stamp { continue }
            if let d = try? await remote.readDevice(f.ref), let doc = try? JSONDecoder().decode(SyncDoc.self, from: d), doc.format == SyncDoc.formatName {
                others[f.ref] = (f.stamp, doc)
            }
        }
        for k in others.keys where !live.contains(k) { others[k] = nil }
        return others.keys.sorted().compactMap { others[$0]?.doc }
    }

    /// Download media the merged board needs. False if something isn't on Drive yet.
    private func fetchMedia(_ names: Set<String>) async throws -> Bool {
        guard let remote, let images = store?.images else { return false }
        let missing = names.filter { images.data($0) == nil }
        if missing.isEmpty { return true }
        if missing.contains(where: { !remoteMedia.contains($0) }) { remoteMedia = try await remote.listMedia() }
        for n in missing {
            guard remoteMedia.contains(n) else { return false }
            images.writeNamed(try await remote.downloadMedia(n), n)
        }
        return true
    }

    private func upload(_ names: Set<String>) async throws {
        guard let remote, let images = store?.images else { return }
        for n in names.sorted() where !remoteMedia.contains(n) && SyncCore.isMediaName(n) {
            guard let d = images.data(n) else { continue }
            try await remote.uploadMedia(n, d)
            remoteMedia.insert(n)
        }
    }

    private func publish(_ doc: SyncDoc) async throws {
        guard let remote, lastWritten != doc.content else { return }
        var out = doc
        out.device = st.deviceId
        out.deviceName = UIDevice.current.name
        out.app = "ipad"
        out.savedAt = Self.now
        try await remote.writeDevice((st.deviceId ?? "") + ".json", try JSONEncoder().encode(out))
        lastWritten = doc.content
    }

    private static var now: Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    // MARK: One pass

    private func cycle() async {
        guard st.enabled, let store else { return }
        if running { again = true; return }
        running = true
        defer {
            running = false
            if again { again = false; schedule(1) }
        }
        phase = .syncing
        do {
            try await openRemote()
            let serial = store.editSerial
            let local = plain(store.board)
            let docs = try await readOthers()
            if published == nil {
                let rm = SyncCore.merge(docs)
                if !docs.isEmpty && !rm.isEmptyBoard {
                    let rp = SyncCore.toPlain(rm)
                    let newest = docs.max { ($0.savedAt ?? 0) < ($1.savedAt ?? 0) }
                    pendingRemote = rm
                    choice = Choice(title: rp.title, shots: rp.shots.count, sequences: rp.sequences.count, device: newest?.deviceName ?? "another device",
                                    savedAt: newest?.savedAt.map { Date(timeIntervalSince1970: $0 / 1000) })
                    phase = .choose
                    return
                }
            }
            let mine = SyncCore.snapshot(local, prev: published, now: Self.now)
            let merged = SyncCore.merge([mine] + docs)
            let mp = SyncCore.toPlain(merged)
            guard try await fetchMedia(mp.media) else {
                phase = .ok; message = "Waiting for images from another device"
                return
            }
            if mp != local {
                guard store.editSerial == serial else { again = true; return }
                store.applySynced(board(from: mp, current: store.board))
            }
            try await upload(SyncCore.toPlain(mine).media)
            published = merged
            savePublished()
            try await publish(merged)
            pruneCaches()
            st.lastSync = Date()
            lastSync = st.lastSync
            saveState()
            phase = .ok
            message = nil
            choice = nil
        } catch let e as SyncAuthError {
            st.enabled = false
            saveState()
            stopPolling()
            phase = .signedOut
            message = "Google sign-in expired (\(e.message)). Sign in again to keep syncing."
        } catch {
            phase = .error
            let ns = error as NSError
            message = ns.domain == NSURLErrorDomain ? "Offline. Changes will sync when you’re back online." : String(error.localizedDescription.prefix(200))
        }
    }

    private func pruneCaches() {
        guard let b = store?.board else { return }
        let names = Set(b.shots.flatMap { [$0.frame.photo, $0.frame.drawing, $0.frame.legacyInk, $0.frame.img].compactMap { $0 } })
        st.aliases = st.aliases.filter { names.contains($0.key) }
        st.inkCache = st.inkCache.filter { k, _ in
            let parts = k.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            return parts.count == 3 && (parts[0].isEmpty || names.contains(parts[0])) && (parts[1].isEmpty || names.contains(parts[1]))
        }
    }

    // MARK: Scheduling

    func schedule(_ seconds: Double) {
        guard st.enabled else { return }
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
            guard !Task.isCancelled else { return }
            await self?.cycle()
        }
    }

    private func startPolling() {
        poller?.cancel()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self else { return }
                if UIApplication.shared.applicationState == .active { await self.cycle() }
            }
        }
    }
    private func stopPolling() { poller?.cancel(); poller = nil }

    /// App came to the foreground.
    func poke() { if st.enabled && !running { schedule(0.3) } }

    /// App is going to the background: one last pass so edits leave the device.
    func flushInBackground() {
        guard st.enabled else { return }
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg) }
        Task { [weak self] in
            await self?.cycle()
            UIApplication.shared.endBackgroundTask(bg)
        }
    }

    // MARK: User actions

    func signIn() async {
        message = nil
        if !isFolder {
            phase = .signingIn
            do { try await auth.signIn() } catch {
                let cancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin || (error as? URLError)?.code == .cancelled
                phase = .off
                message = cancelled ? nil : "Couldn’t sign in to Google. \(error.localizedDescription)"
                return
            }
        }
        st.enabled = true
        opened = false
        saveState()
        startPolling()
        schedule(0)
    }

    func syncNow() { schedule(0) }

    enum Pick { case remote, local }

    func choose(_ which: Pick) async {
        guard let rm = pendingRemote, let store else { return }
        pendingRemote = nil
        choice = nil
        if which == .remote {
            backup(store.board)
            let rp = SyncCore.toPlain(rm)
            do {
                guard try await fetchMedia(rp.media) else { throw NSError(domain: "Sync", code: 2, userInfo: [NSLocalizedDescriptionKey: "Some images aren’t on Google Drive yet. Try again in a minute."]) }
            } catch {
                phase = .error; message = error.localizedDescription
                pendingRemote = rm
                return
            }
            store.applySynced(board(from: rp, current: Board(title: "", aspect: .wide, sequences: [], shots: [])))
            published = rm
        } else {
            published = SyncCore.takeover(plain(store.board), remote: rm, now: Self.now)
        }
        savePublished()
        schedule(0)
    }

    func disconnect() async {
        st.enabled = false
        st.account = nil
        st.lastSync = nil
        account = nil
        lastSync = nil
        published = nil
        pendingRemote = nil
        choice = nil
        others = [:]
        remote = nil
        opened = false
        lastWritten = nil
        timer?.cancel()
        stopPolling()
        saveState()
        savePublished()
        phase = .off
        message = nil
        if !isFolder { await auth.signOut() }
    }

    private func backup(_ b: Board) {
        guard let images = store?.images, let data = try? Backup.export(b, images: images) else { return }
        // Documents/Backups shows up in Files › On My iPad › Docboard.
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        try? data.write(to: dir.appendingPathComponent("Before sync \(f.string(from: Date())).storyboard.json"), options: .atomic)
    }
}
