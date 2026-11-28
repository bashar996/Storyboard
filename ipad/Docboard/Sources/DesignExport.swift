import UIKit
import PencilKit

/// What a Claude Design package covers.
enum ExportScope: Equatable {
    case film
    case sequences(Set<String>)
    case shot(String)
}

struct DesignExportRequest: Identifiable {
    let id = UUID()
    var scope: ExportScope
}

// MARK: - Vocabulary (spelled out in the brief so Claude reads the shorthand correctly)

extension Framing {
    var longName: String {
        switch self {
        case .EWS: return "extreme wide shot"
        case .WS: return "wide shot"
        case .MS: return "medium shot"
        case .MCU: return "medium close-up"
        case .CU: return "close-up"
        case .ECU: return "extreme close-up"
        case .Aerial: return "aerial"
        case .POV: return "point-of-view shot"
        case .Insert: return "insert (detail shot)"
        }
    }
}

/// A folder that hands a storyboard to Claude Design: a written brief (README.md), the same data as
/// JSON, a contact sheet, and per shot the frame as seen on the board plus its original still and the
/// hand-drawn layer on its own. Everything sits at the top level so it can be multi-selected for upload.
@MainActor
enum DesignPackage {
    static let format = "docboard.claude-design"

    struct ShotEntry {
        let info: ShotInfo
        let seq: SeqInfo
        let key: String           // S02-03
        var frame: String?
        var still: String?
        var sketch: String?
        var kind: String {
            let s = info.shot.frame
            if s.hasInk && s.photo != nil { return "sketch over still" }
            if s.hasInk { return "sketch" }
            if s.photo != nil { return "still" }
            return "none"
        }
    }

    struct Selection {
        let seqs: [(SeqInfo, [ShotInfo])]
        let shotCount: Int
        let runtime: Int
        let frames: Int
        let stills: Int
    }

    static func select(_ board: Board, _ scope: ExportScope) -> Selection {
        let L = BoardLayout(board)
        var seqs: [(SeqInfo, [ShotInfo])] = []
        switch scope {
        case .film: seqs = L.seqs.map { ($0, $0.shots) }
        case .sequences(let ids): seqs = L.seqs.filter { ids.contains($0.id) }.map { ($0, $0.shots) }
        case .shot(let id):
            for sq in L.seqs { if let s = sq.shots.first(where: { $0.id == id }) { seqs = [(sq, [s])] } }
        }
        let shots = seqs.flatMap(\.1)
        return Selection(seqs: seqs, shotCount: shots.count, runtime: shots.reduce(0) { $0 + $1.shot.dur },
                         frames: shots.filter { $0.shot.frame.img != nil }.count,
                         stills: shots.filter { $0.shot.frame.photo != nil }.count)
    }

    static func scopeLabel(_ board: Board, _ scope: ExportScope) -> String {
        let L = BoardLayout(board)
        switch scope {
        case .film: return "the whole film"
        case .sequences(let ids):
            let picked = L.seqs.filter { ids.contains($0.id) }
            if picked.count == L.seqs.count { return "the whole film" }
            let names = picked.map { "SEQ \($0.num) “\($0.titleDisp)”" }
            return names.count <= 1 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names.last!
        case .shot(let id): return "shot " + (L.nums[id] ?? "")
        }
    }

    static func folderName(_ board: Board, _ scope: ExportScope) -> String {
        let L = BoardLayout(board)
        var part = ""
        switch scope {
        case .film: break
        case .sequences(let ids):
            let nums = L.seqs.filter { ids.contains($0.id) }.map(\.num)
            if nums.count < L.seqs.count { part = " - SEQ " + nums.joined(separator: "+") }
        case .shot(let id): part = " - Shot " + (L.nums[id] ?? "")
        }
        let raw = (board.title.isEmpty ? "Storyboard" : board.title) + part + " - Claude Design"
        let cleaned = raw.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " -_.+".unicodeScalars.contains($0) }
        return String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespaces)
    }

    /// Builds the package in a fresh temporary folder and returns its URL.
    static func build(board: Board, images: ImageStore, scope: ExportScope, direction: String) throws -> URL {
        let sel = select(board, scope)
        guard sel.shotCount > 0 else { throw CocoaError(.fileWriteUnknown) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-design", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let dir = root.appendingPathComponent(folderName(board, scope), isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let size = board.aspect.canvasSize
        var entries: [ShotEntry] = []
        for (sq, shots) in sel.seqs {
            for (i, info) in sq.shots.enumerated() where shots.contains(where: { $0.id == info.id }) {
                var e = ShotEntry(info: info, seq: sq, key: "S\(sq.num)-\(pad2(i + 1))")
                let f = info.shot.frame
                let photo = images.image(f.photo)
                if f.img != nil || photo != nil || f.hasInk {
                    let comp = FrameRenderer.composite(photo: photo, legacyInk: images.image(f.legacyInk), drawing: images.drawing(f.drawing), size: size)
                    if let d = comp.jpegData(compressionQuality: 0.9) {
                        e.frame = e.key + "_frame.jpg"
                        try d.write(to: dir.appendingPathComponent(e.frame!))
                    }
                }
                if let d = images.data(f.photo) {
                    e.still = e.key + "_still.jpg"
                    try d.write(to: dir.appendingPathComponent(e.still!))
                }
                if f.hasInk, photo != nil,
                   let d = FrameRenderer.ink(drawing: images.drawing(f.drawing), legacyInk: images.image(f.legacyInk), size: size).pngData() {
                    e.sketch = e.key + "_sketch.png"
                    try d.write(to: dir.appendingPathComponent(e.sketch!))
                }
                entries.append(e)
            }
        }

        var sheets: [String] = []
        if entries.count > 1 {
            let pages = contactSheets(board: board, entries: entries, images: images, dir: dir, scope: scope)
            sheets = pages
        }

        let full = BoardLayout(board)
        let md = readme(board: board, full: full, sel: sel, entries: entries, sheets: sheets, scope: scope, direction: direction)
        try Data(md.utf8).write(to: dir.appendingPathComponent("README.md"))
        let json = try manifest(board: board, full: full, sel: sel, entries: entries, sheets: sheets, scope: scope, direction: direction)
        try json.write(to: dir.appendingPathComponent("storyboard.json"))
        return dir
    }

    /// Zips a package folder (the system does this for us when coordinating a read "for uploading").
    nonisolated static func zip(_ folder: URL) throws -> URL {
        let out = folder.deletingLastPathComponent().appendingPathComponent(folder.lastPathComponent + ".zip")
        try? FileManager.default.removeItem(at: out)
        var coordError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: [.forUploading], error: &coordError) { zipped in
            do { try FileManager.default.copyItem(at: zipped, to: out) } catch { copyError = error }
        }
        if let e = coordError ?? copyError as NSError? { throw e }
        return out
    }

    // MARK: Brief

    private static func tc(_ s: Int) -> String { fmtTime(s) }

    static func readme(board: Board, full: BoardLayout, sel: Selection, entries: [ShotEntry], sheets: [String], scope: ExportScope, direction: String) -> String {
        let title = board.title.isEmpty ? "Untitled documentary" : board.title
        let size = board.aspect.canvasSize
        let isFilm = sel.shotCount == full.ordered.count
        var o: [String] = []
        o.append("# \(title) — storyboard for Claude Design")
        o.append("")
        o.append("This folder is a documentary storyboard exported from Docboard. It covers **\(scopeLabel(board, scope))**: \(sel.shotCount) shot\(sel.shotCount == 1 ? "" : "s"), \(tc(sel.runtime)) of screen time\(isFilm ? "" : " (the full film runs \(tc(full.total)) across \(full.seqs.count) sequence\(full.seqs.count == 1 ? "" : "s"))").")
        o.append("Use it to design the film: the shot order, durations, framing and sketches below are the director’s plan.")
        let dir = direction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !dir.isEmpty {
            o.append("")
            o.append("## Direction from the filmmaker")
            o.append("")
            o.append(dir.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n"))
        }
        o.append("")
        o.append("## The film")
        o.append("")
        o.append("- **Title:** \(title)")
        o.append("- **Frame aspect:** \(board.aspect.rawValue) — every frame image is \(Int(size.width))×\(Int(size.height)) px. Keep this aspect for all picture.")
        o.append("- **Runtime of this selection:** \(tc(sel.runtime)) (\(sel.runtime) s)" + (isFilm ? "" : " · full film \(tc(full.total))"))
        o.append("- **Structure:** " + sel.seqs.map { "SEQ \($0.0.num) “\($0.0.titleDisp)” (\($0.1.count) shot\($0.1.count == 1 ? "" : "s"))" }.joined(separator: " → "))
        o.append("- **Frames:** \(sel.frames) of \(sel.shotCount) shots have a frame image; \(sel.stills) include an original still.")
        o.append("")
        o.append("## How to read the files")
        o.append("")
        if !sheets.isEmpty {
            o.append("- `\(sheets.joined(separator: "`, `"))` — every shot in film order on one page\(sheets.count > 1 ? " per sheet" : ""). Start here to see the flow.")
        }
        o.append("- `Sxx-yy_frame.jpg` — the frame for shot x.y exactly as it looks on the board, cropped to \(board.aspect.rawValue). If it contains drawing, that is the director’s hand sketch: treat it as intent for composition, subject placement, eyelines and movement (arrows), not as finished artwork.")
        o.append("- `Sxx-yy_still.jpg` — the original still, uncropped (only when the shot has one). Depending on the shot it is a location recce photo, a frame from captured footage, or the archival image itself.")
        o.append("- `Sxx-yy_sketch.png` — only the hand-drawn layer on a transparent background, for shots where the director drew over a still (framing marks, arrows, notes).")
        o.append("- `storyboard.json` — the same information, machine-readable.")
        o.append("- Shots marked **no frame yet** have no image: design them from the written description.")
        o.append("")
        o.append("File names use `S<sequence>-<shot>`: shot 2.3 is `S02-03`.")
        o.append("")
        o.append("## Vocabulary")
        o.append("")
        o.append("- **Footage types:** Interview = sit-down interview · B-roll = supporting footage of places, objects and action · Archival = existing footage or photos from an archive · Vérité = observational, unstaged filming · Re-creation = staged reconstruction of past events · Graphic = motion graphics, maps, titles or animation.")
        o.append("- **Framing:** " + Framing.allCases.map { "\($0.rawValue) = \($0.longName)" }.joined(separator: " · ") + ".")
        o.append("- **Camera moves:** Static, Pan, Tilt, Dolly, Handheld, Gimbal, Drone, Zoom.")
        o.append("- **Status:** Planned = not filmed yet · Captured = footage exists (a still is likely a real frame) · Needs clearance = archival material whose rights are still pending.")
        o.append("- **Sound** lines use script shorthand: V.O. = voice-over, SFX = sound effects, Sync = on-camera sound, NARRATOR = narration.")
        o.append("")
        o.append("## Shot list")
        for (sq, shots) in sel.seqs {
            let dur = shots.reduce(0) { $0 + $1.shot.dur }
            o.append("")
            o.append("### SEQ \(sq.num) — \(sq.titleDisp)")
            o.append("")
            o.append("\(shots.count) shot\(shots.count == 1 ? "" : "s") · \(tc(dur))\(shots.count < sq.shots.count ? " (of \(sq.shots.count) shots, \(tc(sq.duration)) in this sequence)" : "")")
            for e in entries where e.seq.id == sq.id {
                let s = e.info.shot
                o.append("")
                o.append("#### Shot \(e.info.num) · \(tc(e.info.tcIn))–\(tc(e.info.tcIn + s.dur)) · \(s.dur) s")
                o.append("")
                o.append("- **Type:** \(s.type.rawValue) · **Framing:** \(s.framing.rawValue) (\(s.framing.longName)) · **Move:** \(s.move.rawValue) · **Status:** \(s.status.label)")
                if !s.loc.isEmpty { o.append("- **Location / source:** \(s.loc)") }
                o.append("- **Picture:** " + (s.desc.isEmpty ? "_(no description)_" : s.desc))
                if !s.audio.isEmpty { o.append("- **Sound:** \(s.audio)") }
                var files: [String] = []
                if let f = e.frame { files.append("`\(f)` (\(e.kind))") }
                if let f = e.still { files.append("`\(f)` (original still)") }
                if let f = e.sketch { files.append("`\(f)` (drawing only)") }
                o.append("- **Frame:** " + (files.isEmpty ? "no frame yet" : files.joined(separator: " · ")))
            }
        }
        o.append("")
        o.append("## Notes for designing")
        o.append("")
        o.append("- Shot order and durations are the edit: keep them unless the direction above says otherwise.")
        o.append("- Timecodes are positions in the full film (m:ss), so an excerpt keeps its place in the story.")
        o.append("- Sketches are rough on purpose. Match their composition and intent; take colour, texture and detail from the stills and descriptions.")
        o.append("")
        return o.joined(separator: "\n")
    }

    // MARK: JSON

    private struct JFrame: Encodable { var kind: String; var image: String?; var still: String?; var sketch: String? }
    private struct JShot: Encodable {
        var number: String; var id: String; var file: String
        var tcIn: Int; var tcOut: Int; var timecode: String; var duration: Int
        var type: String; var framing: String; var framingName: String; var move: String; var status: String
        var location: String; var picture: String; var sound: String; var frame: JFrame
    }
    private struct JSeq: Encodable { var number: String; var title: String; var duration: Int; var shots: [JShot] }
    private struct JFilm: Encodable { var title: String; var aspect: String; var frameWidth: Int; var frameHeight: Int; var runtime: Int; var sequenceCount: Int; var shotCount: Int }
    private struct JScope: Encodable { var kind: String; var label: String; var runtime: Int; var shotCount: Int }
    private struct JRoot: Encodable {
        var format: String; var version: Int; var exportedAt: String
        var film: JFilm; var scope: JScope; var direction: String?; var contactSheets: [String]; var sequences: [JSeq]
    }

    static func manifest(board: Board, full: BoardLayout, sel: Selection, entries: [ShotEntry], sheets: [String], scope: ExportScope, direction: String) throws -> Data {
        let size = board.aspect.canvasSize
        let kind: String
        switch scope { case .film: kind = "film"; case .sequences: kind = sel.shotCount == full.ordered.count ? "film" : "sequences"; case .shot: kind = "shot" }
        let seqs: [JSeq] = sel.seqs.map { sq, shots in
            JSeq(number: sq.num, title: sq.titleDisp, duration: shots.reduce(0) { $0 + $1.shot.dur },
                 shots: entries.filter { $0.seq.id == sq.id }.map { e in
                     let s = e.info.shot
                     return JShot(number: e.info.num, id: s.id, file: e.key, tcIn: e.info.tcIn, tcOut: e.info.tcIn + s.dur,
                                  timecode: "\(tc(e.info.tcIn))–\(tc(e.info.tcIn + s.dur))", duration: s.dur,
                                  type: s.type.rawValue, framing: s.framing.rawValue, framingName: s.framing.longName, move: s.move.rawValue,
                                  status: s.status.label, location: s.loc, picture: s.desc, sound: s.audio,
                                  frame: JFrame(kind: e.kind, image: e.frame, still: e.still, sketch: e.sketch))
                 })
        }
        let dir = direction.trimmingCharacters(in: .whitespacesAndNewlines)
        let root = JRoot(format: format, version: 1, exportedAt: ISO8601DateFormatter().string(from: Date()),
                         film: JFilm(title: board.title, aspect: board.aspect.rawValue, frameWidth: Int(size.width), frameHeight: Int(size.height),
                                     runtime: full.total, sequenceCount: full.seqs.count, shotCount: full.ordered.count),
                         scope: JScope(kind: kind, label: scopeLabel(board, scope), runtime: sel.runtime, shotCount: sel.shotCount),
                         direction: dir.isEmpty ? nil : dir, contactSheets: sheets, sequences: seqs)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(root)
    }

    // MARK: Contact sheet

    private static func font(_ name: String, _ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }

    static func contactSheets(board: Board, entries: [ShotEntry], images: ImageStore, dir: URL, scope: ExportScope) -> [String] {
        let ratio = board.aspect.ratio
        let cols = ratio < 1 ? 6 : (ratio > 2 ? 3 : 4)
        let rowsPerPage = ratio < 1 ? 3 : 6
        let perPage = cols * rowsPerPage
        let cellW: CGFloat = ratio < 1 ? 300 : (ratio > 2 ? 560 : 440)
        let imgH = (cellW / ratio).rounded()
        let labelH: CGFloat = 86, gap: CGFloat = 24, margin: CGFloat = 40, headerH: CGFloat = 96
        let pages = stride(from: 0, to: entries.count, by: perPage).map { Array(entries[$0..<min(entries.count, $0 + perPage)]) }
        let paper = UIColor(red: 0.957, green: 0.945, blue: 0.918, alpha: 1)
        let ink = UIColor(red: 0.11, green: 0.105, blue: 0.098, alpha: 1)
        let ink3 = UIColor(red: 0.45, green: 0.43, blue: 0.40, alpha: 1)
        let accent = UIColor(red: 0.80, green: 0.33, blue: 0.16, alpha: 1)
        var names: [String] = []
        for (pi, page) in pages.enumerated() {
            let rows = Int(ceil(Double(page.count) / Double(cols)))
            let W = margin * 2 + CGFloat(cols) * cellW + CGFloat(cols - 1) * gap
            let H = margin * 2 + headerH + CGFloat(rows) * (imgH + labelH) + CGFloat(rows - 1) * gap
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1; fmt.opaque = true
            let img = UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: fmt).image { ctx in
                paper.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
                let title = (board.title.isEmpty ? "Untitled documentary" : board.title)
                (title as NSString).draw(at: CGPoint(x: margin, y: margin), withAttributes: [.font: font("Newsreader-Medium", 40), .foregroundColor: ink])
                let sub = "\(scopeLabel(board, scope).uppercased()) · \(board.aspect.rawValue)" + (pages.count > 1 ? " · SHEET \(pi + 1) OF \(pages.count)" : "")
                (sub as NSString).draw(at: CGPoint(x: margin, y: margin + 54), withAttributes: [.font: font("JetBrainsMono-Medium", 16), .foregroundColor: ink3, .kern: 1.2])
                for (i, e) in page.enumerated() {
                    let c = i % cols, r = i / cols
                    let x = margin + CGFloat(c) * (cellW + gap)
                    let y = margin + headerH + CGFloat(r) * (imgH + labelH + gap)
                    let frameRect = CGRect(x: x, y: y, width: cellW, height: imgH)
                    if let name = e.frame, let fi = UIImage(contentsOfFile: dir.appendingPathComponent(name).path) {
                        fi.draw(in: frameRect)
                    } else {
                        UIColor(red: 0.90, green: 0.88, blue: 0.84, alpha: 1).setFill(); ctx.fill(frameRect)
                        let ph = NSAttributedString(string: e.info.shot.framing.rawValue, attributes: [.font: font("Newsreader-Italic", 40), .foregroundColor: ink3])
                        let ps = ph.size()
                        ph.draw(at: CGPoint(x: frameRect.midX - ps.width / 2, y: frameRect.midY - ps.height / 2 - 10))
                        let nf = NSAttributedString(string: "NO FRAME YET", attributes: [.font: font("JetBrainsMono-SemiBold", 12), .foregroundColor: ink3, .kern: 1.4])
                        nf.draw(at: CGPoint(x: frameRect.midX - nf.size().width / 2, y: frameRect.midY + ps.height / 2 - 4))
                    }
                    ink.withAlphaComponent(0.18).setStroke()
                    UIBezierPath(rect: frameRect.insetBy(dx: 0.5, dy: 0.5)).stroke()
                    let s = e.info.shot
                    let line1 = NSMutableAttributedString(string: e.info.num, attributes: [.font: font("JetBrainsMono-SemiBold", 17), .foregroundColor: accent])
                    line1.append(NSAttributedString(string: "   \(tc(e.info.tcIn)) · \(s.dur)s · \(s.framing.rawValue) · \(s.move.rawValue) · \(s.type.rawValue)",
                                                    attributes: [.font: font("JetBrainsMono-Medium", 14), .foregroundColor: ink3]))
                    line1.draw(with: CGRect(x: x, y: y + imgH + 10, width: cellW, height: 24), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
                    let para = NSMutableParagraphStyle(); para.lineBreakMode = .byWordWrapping; para.lineSpacing = 1
                    let desc = NSAttributedString(string: s.desc.isEmpty ? "—" : s.desc,
                                                  attributes: [.font: font("HankenGrotesk-Medium", 16), .foregroundColor: ink, .paragraphStyle: para])
                    desc.draw(with: CGRect(x: x, y: y + imgH + 36, width: cellW, height: labelH - 40), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
                }
            }
            let name = pages.count == 1 ? "contact-sheet.jpg" : "contact-sheet-\(pi + 1).jpg"
            if let d = img.jpegData(compressionQuality: 0.86), (try? d.write(to: dir.appendingPathComponent(name))) != nil { names.append(name) }
        }
        return names
    }
}
