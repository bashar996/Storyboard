import Foundation
import CoreGraphics

// MARK: - Lenient enums (imported JSON may contain values we don't know)

protocol LenientEnum: RawRepresentable, Codable, CaseIterable, Hashable where RawValue == String {
    static var fallback: Self { get }
}

extension LenientEnum {
    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = Self(rawValue: raw) ?? Self.fallback
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

enum FootageType: String, LenientEnum {
    case interview = "Interview", broll = "B-roll", archival = "Archival", verite = "Vérité", recreation = "Re-creation", graphic = "Graphic"
    static var fallback: FootageType { .broll }
}

enum Framing: String, LenientEnum {
    case EWS, WS, MS, MCU, CU, ECU, Aerial, POV, Insert
    static var fallback: Framing { .WS }
}

enum CameraMove: String, LenientEnum {
    case Static, Pan, Tilt, Dolly, Handheld, Gimbal, Drone, Zoom
    static var fallback: CameraMove { .Static }
}

enum ShotStatus: String, LenientEnum {
    case planned = "Planned", captured = "Captured", clearance = "Clearance"
    static var fallback: ShotStatus { .planned }
    var label: String { self == .clearance ? "Needs clearance" : rawValue }
}

enum Aspect: String, LenientEnum {
    case wide = "16:9", flat = "1.85:1", scope = "2.39:1", academy = "4:3", vertical = "9:16"
    static var fallback: Aspect { .wide }
    var ratio: CGFloat {
        switch self {
        case .wide: return 16.0 / 9.0
        case .flat: return 1.85
        case .scope: return 2.39
        case .academy: return 4.0 / 3.0
        case .vertical: return 9.0 / 16.0
        }
    }
    /// Sketch canvas size: 1440 on the long edge.
    var canvasSize: CGSize {
        let a = ratio
        return a >= 1 ? CGSize(width: 1440, height: (1440 / a).rounded()) : CGSize(width: (1440 * a).rounded(), height: 1440)
    }
}

// MARK: - Board

/// Files that make up a shot's frame. All names refer to files in the image store.
struct FrameFiles: Codable, Equatable {
    var photo: String?      // uploaded still (JPEG)
    var drawing: String?    // PencilKit drawing data (vector ink drawn on iPad)
    var legacyInk: String?  // raster ink PNG imported from the Mac/web app
    var img: String?        // composite shown on cards (JPEG)

    var hasInk: Bool { drawing != nil || legacyInk != nil }
    static let empty = FrameFiles()
}

struct Shot: Codable, Identifiable, Equatable {
    var id: String
    var seqId: String
    var type: FootageType = .broll
    var framing: Framing = .WS
    var move: CameraMove = .Static
    var dur: Int = 5
    var desc: String = ""
    var audio: String = ""
    var loc: String = ""
    var status: ShotStatus = .planned
    var frame: FrameFiles = .empty
}

struct FilmSequence: Codable, Identifiable, Equatable {
    var id: String
    var title: String
}

struct Board: Codable, Equatable {
    var title: String
    var aspect: Aspect
    var sequences: [FilmSequence]
    var shots: [Shot]

    static func blank() -> Board {
        Board(title: "Untitled documentary", aspect: .wide, sequences: [FilmSequence(id: uid(), title: "Sequence 1")], shots: [])
    }

    static func sample() -> Board {
        let S = ["Cold open", "The island", "Arthur", "Automation"].map { FilmSequence(id: uid(), title: $0) }
        func sh(_ si: Int, _ type: FootageType, _ framing: Framing, _ move: CameraMove, _ dur: Int, _ desc: String, _ audio: String, _ loc: String, _ status: ShotStatus) -> Shot {
            Shot(id: uid(), seqId: S[si].id, type: type, framing: framing, move: move, dur: dur, desc: desc, audio: audio, loc: loc, status: status)
        }
        return Board(title: "Keepers of the Light", aspect: .wide, sequences: S, shots: [
            sh(0, .broll, .EWS, .Drone, 12, "Pre-dawn. The lighthouse alone on the headland, beam sweeping through fog.", "SFX: foghorn, wind. No music.", "Skerry Head", .planned),
            sh(0, .archival, .WS, .Static, 6, "1962 newsreel: keepers hauling supplies up the cliff steps.", "Original newsreel narration, ducked under wind.", "Newsreel archive #4471", .clearance),
            sh(0, .interview, .ECU, .Static, 9, "Arthur, eyes only, lit by the kitchen window. He doesn’t speak yet.", "ARTHUR (V.O.): “You don’t keep a light. It keeps you.”", "Arthur — kitchen", .captured),
            sh(1, .broll, .WS, .Pan, 8, "Ferry approaching the jetty, gulls crossing foreground.", "Music in: solo cello motif.", "Harbour jetty", .planned),
            sh(1, .broll, .Insert, .Static, 4, "Rusted brass plate on the tower door: “1871”.", "SFX: key turning in an old lock.", "Tower door", .planned),
            sh(1, .verite, .MS, .Handheld, 15, "Follow Mairi, the ferry skipper, tying off lines and talking.", "Sync: Mairi on how many people are left on the island.", "Mairi — ferry", .captured),
            sh(1, .graphic, .WS, .Zoom, 7, "Animated chart: island 40 km off the coast, shipping lanes drawn in.", "NARRATOR: Forty kilometres from the nearest town…", "Motion graphics", .planned),
            sh(2, .interview, .MCU, .Static, 30, "Main interview, two cameras. B-cam in profile against the window.", "ARTHUR on arriving in 1971, aged nineteen.", "Arthur — kitchen", .captured),
            sh(2, .archival, .MS, .Static, 6, "Family photo: Arthur in uniform, 1972.", "Room tone continues.", "Family collection", .clearance),
            sh(2, .recreation, .CU, .Dolly, 7, "Hands winding the clockwork mechanism by oil-lamp light.", "SFX: ratchet ticks, heightened.", "Lamp room", .planned),
            sh(2, .broll, .POV, .Handheld, 10, "Climbing the 114 spiral steps, looking up.", "ARTHUR (V.O.): “Every night, four times a night.”", "Stairwell", .planned),
            sh(3, .archival, .WS, .Static, 8, "1998 regional TV news: automation announced.", "News anchor, original audio.", "TV archive", .clearance),
            sh(3, .verite, .MS, .Gimbal, 20, "Arthur walks the gallery one last time at dusk.", "Music swells under wind.", "Lantern gallery", .planned),
            sh(3, .broll, .EWS, .Drone, 14, "Pull back from the lantern to open sea. Hold on the beam.", "ARTHUR (V.O.): final line. Fade to black.", "Skerry Head", .planned)
        ])
    }

    /// Shot ids in film order (sequence order, then array order within a sequence).
    var orderedIds: [String] {
        sequences.flatMap { sq in shots.filter { $0.seqId == sq.id }.map(\.id) }
    }

    func shot(_ id: String?) -> Shot? {
        guard let id else { return nil }
        return shots.first { $0.id == id }
    }
}

func uid() -> String {
    let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
    return "x" + String((0..<8).map { _ in chars.randomElement()! })
}

/// m:ss, or h:mm:ss from one hour.
func fmtTime(_ seconds: Int) -> String {
    let s = max(0, seconds)
    let h = s / 3600, m = (s % 3600) / 60, r = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
}

func pad2(_ n: Int) -> String { String(format: "%02d", n) }

// MARK: - Derived layout (numbers, timecodes, durations)

struct ShotInfo: Identifiable {
    let shot: Shot
    let num: String
    let tcIn: Int
    var id: String { shot.id }
}

struct SeqInfo: Identifiable {
    let seq: FilmSequence
    let index: Int
    let shots: [ShotInfo]
    let duration: Int
    var id: String { seq.id }
    var num: String { pad2(index + 1) }
    var label: String { "SEQ " + num }
    var titleDisp: String { seq.title.isEmpty ? "Untitled" : seq.title }
    var countText: String { "\(shots.count) shot" + (shots.count == 1 ? "" : "s") }
}

struct BoardLayout {
    let seqs: [SeqInfo]
    let total: Int
    let nums: [String: String]
    let ordered: [String]
    let typeDur: [FootageType: Int]
    let statusCount: [ShotStatus: Int]

    init(_ board: Board) {
        var tc = 0
        var nums: [String: String] = [:]
        var typeDur: [FootageType: Int] = [:]
        var statusCount: [ShotStatus: Int] = [:]
        var ordered: [String] = []
        var seqs: [SeqInfo] = []
        for (si, sq) in board.sequences.enumerated() {
            var sd = 0
            var infos: [ShotInfo] = []
            for (i, s) in board.shots.filter({ $0.seqId == sq.id }).enumerated() {
                let num = "\(si + 1).\(i + 1)"
                nums[s.id] = num
                infos.append(ShotInfo(shot: s, num: num, tcIn: tc))
                tc += s.dur; sd += s.dur
                typeDur[s.type, default: 0] += s.dur
                statusCount[s.status, default: 0] += 1
                ordered.append(s.id)
            }
            seqs.append(SeqInfo(seq: sq, index: si, shots: infos, duration: sd))
        }
        self.seqs = seqs
        self.total = tc
        self.nums = nums
        self.ordered = ordered
        self.typeDur = typeDur
        self.statusCount = statusCount
    }

    var shotCountText: String {
        let n = ordered.count
        return "\(n) shot" + (n == 1 ? "" : "s")
    }
}
