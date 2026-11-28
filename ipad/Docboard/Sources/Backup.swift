import UIKit
import PencilKit
import CryptoKit

/// The cross-device backup format: identical to the Mac/web app's `<title>.storyboard.json`
/// (images as data URLs). Two optional extra fields keep iPad ink as editable PencilKit
/// strokes on a round trip; they are ignored by the Mac app and dropped when the Mac edits the ink.
struct WebShot: Codable {
    var id: String?
    var seqId: String?
    var type: FootageType?
    var framing: Framing?
    var move: CameraMove?
    var dur: Double?
    var desc: String?
    var audio: String?
    var loc: String?
    var status: ShotStatus?
    var photo: String?
    var ink: String?
    var img: String?
    var ipadDrawing: String?
    var ipadInkSig: String?
}

struct WebBoard: Codable {
    var title: String?
    var aspect: Aspect?
    var sequences: [FilmSequence]
    var shots: [WebShot]
}

enum Backup {
    static func fileName(_ title: String) -> String {
        let cleaned = title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " || $0 == "-" || $0 == "_" }
        let base = String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespaces)
        return (base.isEmpty ? "storyboard" : base) + ".storyboard.json"
    }

    static func dataURL(_ data: Data?, mime: String) -> String? {
        guard let data else { return nil }
        return "data:\(mime);base64," + data.base64EncodedString()
    }

    static func decodeDataURL(_ s: String?) -> Data? {
        guard let s, s.hasPrefix("data:"), let comma = s.firstIndex(of: ",") else { return nil }
        let meta = s[s.startIndex..<comma]
        let payload = String(s[s.index(after: comma)...])
        if meta.hasSuffix(";base64") { return Data(base64Encoded: payload, options: .ignoreUnknownCharacters) }
        return payload.removingPercentEncoding?.data(using: .utf8)
    }

    static func sig(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    @MainActor
    static func export(_ board: Board, images: ImageStore) throws -> Data {
        let size = board.aspect.canvasSize
        let shots: [WebShot] = board.shots.map { s in
            let f = s.frame
            var w = WebShot(id: s.id, seqId: s.seqId, type: s.type, framing: s.framing, move: s.move, dur: Double(s.dur),
                            desc: s.desc, audio: s.audio, loc: s.loc, status: s.status)
            w.photo = dataURL(images.data(f.photo), mime: "image/jpeg")
            if f.hasInk {
                let drawing = images.drawing(f.drawing)
                let inkPNG = FrameRenderer.ink(drawing: drawing, legacyInk: images.image(f.legacyInk), size: size).pngData()
                w.ink = dataURL(inkPNG, mime: "image/png")
                w.img = dataURL(images.data(f.img), mime: "image/jpeg")
                if let d = images.data(f.drawing), f.legacyInk == nil, let ink = w.ink {
                    w.ipadDrawing = d.base64EncodedString()
                    w.ipadInkSig = sig(ink)
                }
            } else {
                w.img = w.photo
            }
            return w
        }
        let wb = WebBoard(title: board.title, aspect: board.aspect, sequences: board.sequences, shots: shots)
        return try JSONEncoder().encode(wb)
    }

    @MainActor
    static func importBoard(_ data: Data, images: ImageStore) throws -> Board {
        let wb = try JSONDecoder().decode(WebBoard.self, from: data)
        guard !wb.sequences.isEmpty || !wb.shots.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let seqIds = Set(wb.sequences.map(\.id))
        var sequences = wb.sequences
        let shots: [Shot] = wb.shots.compactMap { w in
            var seqId = w.seqId ?? ""
            if !seqIds.contains(seqId) {
                if sequences.isEmpty { sequences.append(FilmSequence(id: uid(), title: "Sequence 1")) }
                seqId = sequences[0].id
            }
            var f = FrameFiles()
            let photoData = decodeDataURL(w.photo)
            let inkData = decodeDataURL(w.ink)
            let imgData = decodeDataURL(w.img)
            if let photoData { f.photo = images.write(photoData, ext: "jpg") }
            else if inkData == nil, let imgData { f.photo = images.write(imgData, ext: "jpg") } // old boards: img without ink is the photo
            if let inkData {
                if let b64 = w.ipadDrawing, let ink = w.ink, w.ipadInkSig == sig(ink), let d = Data(base64Encoded: b64), (try? PKDrawing(data: d)) != nil {
                    f.drawing = images.write(d, ext: "pkdrawing")
                } else {
                    f.legacyInk = images.write(inkData, ext: "png")
                }
                f.img = imgData.flatMap { images.write($0, ext: "jpg") } ?? f.photo
            } else {
                f.img = f.photo
            }
            return Shot(id: w.id ?? uid(), seqId: seqId, type: w.type ?? .broll, framing: w.framing ?? .WS, move: w.move ?? .Static,
                        dur: max(0, min(36000, Int((w.dur ?? 5).rounded()))), desc: w.desc ?? "", audio: w.audio ?? "",
                        loc: w.loc ?? "", status: w.status ?? .planned, frame: f)
        }
        return Board(title: wb.title ?? "Untitled documentary", aspect: wb.aspect ?? .wide, sequences: sequences, shots: shots)
    }
}
