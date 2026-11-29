import Foundation

// Docboard sync format, shared with the Mac app (mac/src/main/sync/core.js — keep the two in step).
//
// Every device writes only its own file, devices/<deviceId>.json. Each value is a register { v, t }
// (t = ms since 1970 when it last changed). Merging keeps the newest register per field, so edits to
// different fields of one shot both survive. Deleted shots and sequences leave a tombstone in `deleted`;
// an entity is alive while one of its fields is newer than its tombstone. Images and drawings are files
// in media/<sha256>.<ext> and are referenced by name.

struct Reg<V: Codable & Equatable>: Codable, Equatable {
    var v: V
    var t: Double
}

/// Media names for one shot's frame. `drawing` (PencilKit) is only valid while `inkSig == ink`.
struct PlainFrame: Codable, Equatable, Hashable {
    var photo: String?
    var ink: String?
    var img: String?
    var drawing: String?
    var inkSig: String?

    var cleaned: PlainFrame {
        func c(_ s: String?) -> String? { (s?.isEmpty ?? true) ? nil : s }
        return PlainFrame(photo: c(photo), ink: c(ink), img: c(img), drawing: c(drawing), inkSig: c(inkSig))
    }
    var names: [String] { [photo, ink, img, drawing].compactMap { $0 } }
}

struct PlainShot: Equatable {
    var id: String
    var seqId: String
    var type: String
    var framing: String
    var move: String
    var dur: Double
    var desc: String
    var audio: String
    var loc: String
    var status: String
    var frame: PlainFrame
}

struct PlainBoard: Equatable {
    var title: String
    var aspect: String
    var sequences: [FilmSequence]
    var shots: [PlainShot]

    var media: Set<String> { Set(shots.flatMap { $0.frame.names }) }
}

struct ShotRegs: Codable, Equatable {
    var seqId: Reg<String>?
    var type: Reg<String>?
    var framing: Reg<String>?
    var move: Reg<String>?
    var dur: Reg<Double>?
    var desc: Reg<String>?
    var audio: Reg<String>?
    var loc: Reg<String>?
    var status: Reg<String>?
    var frame: Reg<PlainFrame>?

    var maxT: Double {
        [seqId?.t, type?.t, framing?.t, move?.t, dur?.t, desc?.t, audio?.t, loc?.t, status?.t, frame?.t].compactMap { $0 }.max() ?? -.infinity
    }
}

struct SeqRegs: Codable, Equatable {
    var title: Reg<String>?
    var maxT: Double { title?.t ?? -.infinity }
}

struct BoardRegs: Codable, Equatable {
    var title: Reg<String>?
    var aspect: Reg<String>?
    var seqOrder: Reg<[String]>?
    var shotOrder: Reg<[String]>?
}

struct SyncDoc: Codable, Equatable {
    var format = SyncDoc.formatName
    var version = 1
    var board = BoardRegs()
    var sequences: [String: SeqRegs] = [:]
    var shots: [String: ShotRegs] = [:]
    var deleted: [String: Double] = [:]
    var device: String?
    var deviceName: String?
    var app: String?
    var savedAt: Double?

    static let formatName = "docboard.sync"

    /// The board content only (what "did anything change?" compares).
    var content: SyncDoc { SyncDoc(board: board, sequences: sequences, shots: shots, deleted: deleted) }

    var isEmptyBoard: Bool { shots.isEmpty && sequences.count <= 1 && (board.title?.v ?? "").isEmpty }

    private enum CodingKeys: String, CodingKey { case format, version, board, sequences, shots, deleted, device, deviceName, app, savedAt }
    init(board: BoardRegs = BoardRegs(), sequences: [String: SeqRegs] = [:], shots: [String: ShotRegs] = [:], deleted: [String: Double] = [:]) {
        self.board = board; self.sequences = sequences; self.shots = shots; self.deleted = deleted
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        format = try c.decode(String.self, forKey: .format)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        board = (try? c.decode(BoardRegs.self, forKey: .board)) ?? BoardRegs()
        sequences = (try? c.decode([String: SeqRegs].self, forKey: .sequences)) ?? [:]
        shots = (try? c.decode([String: ShotRegs].self, forKey: .shots)) ?? [:]
        deleted = (try? c.decode([String: Double].self, forKey: .deleted)) ?? [:]
        device = try? c.decode(String.self, forKey: .device)
        deviceName = try? c.decode(String.self, forKey: .deviceName)
        app = try? c.decode(String.self, forKey: .app)
        savedAt = try? c.decode(Double.self, forKey: .savedAt)
    }
}

// MARK: - Canonical keys (same text as core.js `key`)

protocol SyncKeyed { var syncKey: String { get } }
extension String: SyncKeyed { var syncKey: String { self } }
extension Double: SyncKeyed {
    var syncKey: String { (self == rounded() && abs(self) < 1e15) ? String(Int64(self)) : String(self) }
}
extension Array: SyncKeyed where Element == String { var syncKey: String { joined(separator: "\u{1}") } }
extension PlainFrame: SyncKeyed {
    var syncKey: String { [photo, ink, img, drawing, inkSig].map { $0 ?? "" }.joined(separator: "\u{1}") }
}

private func pick<V: SyncKeyed>(_ a: Reg<V>?, _ b: Reg<V>?) -> Reg<V>? {
    guard let a else { return b }
    guard let b else { return a }
    if a.t != b.t { return a.t > b.t ? a : b }
    return a.v.syncKey >= b.v.syncKey ? a : b
}

enum SyncCore {
    /// This device's document: registers keep their time from `prev` while unchanged, get `now` when changed.
    static func snapshot(_ p: PlainBoard, prev: SyncDoc?, now: Double) -> SyncDoc {
        let prev = prev ?? SyncDoc()
        func reg<V: SyncKeyed & Codable & Equatable>(_ old: Reg<V>?, _ v: V) -> Reg<V> {
            if let old, old.v.syncKey == v.syncKey { return old }
            return Reg(v: v, t: now)
        }
        var doc = SyncDoc()
        doc.deleted = prev.deleted
        doc.board.title = reg(prev.board.title, p.title)
        doc.board.aspect = reg(prev.board.aspect, p.aspect)
        doc.board.seqOrder = reg(prev.board.seqOrder, p.sequences.map(\.id))
        doc.board.shotOrder = reg(prev.board.shotOrder, p.shots.map(\.id))
        for s in p.sequences {
            doc.sequences[s.id] = SeqRegs(title: reg(prev.sequences[s.id]?.title, s.title))
        }
        for s in p.shots {
            let o = prev.shots[s.id] ?? ShotRegs()
            doc.shots[s.id] = ShotRegs(
                seqId: reg(o.seqId, s.seqId), type: reg(o.type, s.type), framing: reg(o.framing, s.framing),
                move: reg(o.move, s.move), dur: reg(o.dur, s.dur), desc: reg(o.desc, s.desc), audio: reg(o.audio, s.audio),
                loc: reg(o.loc, s.loc), status: reg(o.status, s.status), frame: reg(o.frame, s.frame.cleaned))
        }
        for id in prev.sequences.keys where doc.sequences[id] == nil { doc.deleted[id] = now }
        for id in prev.shots.keys where doc.shots[id] == nil { doc.deleted[id] = now }
        return doc
    }

    /// "Replace Drive with this device's board": every value is new and everything else is deleted.
    static func takeover(_ p: PlainBoard, remote: SyncDoc, now: Double) -> SyncDoc {
        var doc = snapshot(p, prev: nil, now: now)
        for id in remote.sequences.keys where doc.sequences[id] == nil { doc.deleted[id] = now }
        for id in remote.shots.keys where doc.shots[id] == nil { doc.deleted[id] = now }
        for (id, t) in remote.deleted where doc.deleted[id] == nil && doc.shots[id] == nil && doc.sequences[id] == nil { doc.deleted[id] = t }
        return doc
    }

    private static func mergeOrder(_ regs: [Reg<[String]>], alive: Set<String>) -> Reg<[String]> {
        var win: Reg<[String]>?
        for r in regs { win = pick(win, r) }
        var out: [String] = []
        var seen = Set<String>()
        for id in win?.v ?? [] where alive.contains(id) && !seen.contains(id) { out.append(id); seen.insert(id) }
        let rest = regs.filter { $0 != win }.sorted { a, b in a.t != b.t ? a.t > b.t : a.v.syncKey > b.v.syncKey }
        for r in rest {
            let ids = r.v
            for (i, id) in ids.enumerated() where alive.contains(id) && !seen.contains(id) {
                var at = -1
                var j = i - 1
                while j >= 0 { if let p = out.firstIndex(of: ids[j]) { at = p + 1; break }; j -= 1 }
                if at < 0 {
                    var k = i + 1
                    while k < ids.count { if let p = out.firstIndex(of: ids[k]) { at = p; break }; k += 1 }
                }
                if at < 0 { at = out.count }
                out.insert(id, at: at)
                seen.insert(id)
            }
        }
        for id in alive.sorted() where !seen.contains(id) { out.append(id); seen.insert(id) }
        return Reg(v: out, t: win?.t ?? 0)
    }

    /// Merge device documents (the result does not depend on their order).
    static func merge(_ docs: [SyncDoc]) -> SyncDoc {
        let docs = docs.filter { $0.format == SyncDoc.formatName }
        var out = SyncDoc()
        for d in docs {
            out.board.title = pick(out.board.title, d.board.title)
            out.board.aspect = pick(out.board.aspect, d.board.aspect)
            for (id, t) in d.deleted where !((out.deleted[id] ?? -.infinity) >= t) { out.deleted[id] = t }
            for (id, e) in d.sequences {
                var c = out.sequences[id] ?? SeqRegs()
                c.title = pick(c.title, e.title)
                out.sequences[id] = c
            }
            for (id, e) in d.shots {
                var c = out.shots[id] ?? ShotRegs()
                c.seqId = pick(c.seqId, e.seqId); c.type = pick(c.type, e.type); c.framing = pick(c.framing, e.framing)
                c.move = pick(c.move, e.move); c.dur = pick(c.dur, e.dur); c.desc = pick(c.desc, e.desc)
                c.audio = pick(c.audio, e.audio); c.loc = pick(c.loc, e.loc); c.status = pick(c.status, e.status)
                c.frame = pick(c.frame, e.frame)
                out.shots[id] = c
            }
        }
        for (id, e) in out.sequences { if let dead = out.deleted[id], e.maxT <= dead { out.sequences[id] = nil } }
        for (id, e) in out.shots { if let dead = out.deleted[id], e.maxT <= dead { out.shots[id] = nil } }
        out.board.seqOrder = mergeOrder(docs.compactMap { $0.board.seqOrder }, alive: Set(out.sequences.keys))
        out.board.shotOrder = mergeOrder(docs.compactMap { $0.board.shotOrder }, alive: Set(out.shots.keys))
        return out
    }

    static func toPlain(_ doc: SyncDoc) -> PlainBoard {
        let seqIds = (doc.board.seqOrder?.v ?? doc.sequences.keys.sorted()).filter { doc.sequences[$0] != nil }
        let sequences = seqIds.map { FilmSequence(id: $0, title: doc.sequences[$0]?.title?.v ?? "") }
        let alive = Set(seqIds)
        let shots: [PlainShot] = (doc.board.shotOrder?.v ?? doc.shots.keys.sorted()).compactMap { id in
            guard let e = doc.shots[id] else { return nil }
            var seq = e.seqId?.v ?? ""
            if !alive.contains(seq), let first = seqIds.first { seq = first }
            return PlainShot(id: id, seqId: seq, type: e.type?.v ?? "B-roll", framing: e.framing?.v ?? "WS", move: e.move?.v ?? "Static",
                             dur: e.dur?.v ?? 5, desc: e.desc?.v ?? "", audio: e.audio?.v ?? "", loc: e.loc?.v ?? "",
                             status: e.status?.v ?? "Planned", frame: (e.frame?.v ?? PlainFrame()).cleaned)
        }
        return PlainBoard(title: doc.board.title?.v ?? "", aspect: doc.board.aspect?.v ?? "16:9", sequences: sequences, shots: shots)
    }

    static func isMediaName(_ s: String) -> Bool {
        s.range(of: "^[0-9a-f]{64}\\.(jpg|png|pkdrawing)$", options: .regularExpression) != nil
    }

    static func mime(_ name: String) -> String {
        name.hasSuffix(".jpg") ? "image/jpeg" : name.hasSuffix(".png") ? "image/png" : "application/octet-stream"
    }
}
