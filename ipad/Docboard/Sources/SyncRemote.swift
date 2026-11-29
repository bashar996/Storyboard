import Foundation

/// Where synced boards live: Google Drive, or (for testing) a plain folder. Same layout either way:
///   devices/<deviceId>.json   one per Mac or iPad
///   media/<sha256>.<ext>      stills, ink and drawings
protocol SyncRemote: Sendable {
    /// Find or create the folders; returns the account shown in the UI.
    func open() async throws -> String?
    func listDevices() async throws -> [(name: String, ref: String, stamp: String)]
    func readDevice(_ ref: String) async throws -> Data
    func writeDevice(_ name: String, _ data: Data) async throws
    func listMedia() async throws -> Set<String>
    func uploadMedia(_ name: String, _ data: Data) async throws
    func downloadMedia(_ name: String) async throws -> Data
}

struct SyncAuthError: Error, LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

// MARK: - Folder (tests: launch with -syncFolder /path)

struct FolderRemote: SyncRemote {
    let dir: URL
    private var devices: URL { dir.appendingPathComponent("devices", isDirectory: true) }
    private var media: URL { dir.appendingPathComponent("media", isDirectory: true) }

    func open() async throws -> String? {
        try FileManager.default.createDirectory(at: devices, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        return nil
    }
    func listDevices() async throws -> [(name: String, ref: String, stamp: String)] {
        let fm = FileManager.default
        return try fm.contentsOfDirectory(atPath: devices.path).filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.compactMap { n in
            guard let a = try? fm.attributesOfItem(atPath: devices.appendingPathComponent(n).path) else { return nil }
            let mt = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return (n, n, "\(mt):\(a[.size] ?? 0)")
        }
    }
    func readDevice(_ ref: String) async throws -> Data { try Data(contentsOf: devices.appendingPathComponent(ref)) }
    func writeDevice(_ name: String, _ data: Data) async throws { try data.write(to: devices.appendingPathComponent(name), options: .atomic) }
    func listMedia() async throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: media.path).filter { !$0.hasPrefix(".") })
    }
    func uploadMedia(_ name: String, _ data: Data) async throws { try data.write(to: media.appendingPathComponent(name), options: .atomic) }
    func downloadMedia(_ name: String) async throws -> Data { try Data(contentsOf: media.appendingPathComponent(name)) }
}

// MARK: - Google Drive (REST v3, scope drive.file)

actor DriveRemote: SyncRemote {
    private let auth: GoogleAuth
    private var root = "", devicesId = "", mediaId = ""
    private var deviceIds: [String: String] = [:]
    private var mediaIds: [String: String] = [:]
    private static let api = "https://www.googleapis.com/drive/v3"
    private static let upload = "https://www.googleapis.com/upload/drive/v3"
    private static let folderMime = "application/vnd.google-apps.folder"

    init(auth: GoogleAuth) { self.auth = auth }

    private struct FileList: Decodable { var files: [DFile]?; var nextPageToken: String? }
    private struct DFile: Decodable { var id: String; var name: String; var modifiedTime: String?; var version: String?; var createdTime: String? }

    private func q(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") }

    private func send(_ method: String, _ url: URL, body: Data? = nil, headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            let token = try await auth.accessToken()
            var r = URLRequest(url: url)
            r.httpMethod = method
            r.httpBody = body
            r.timeoutInterval = 60
            r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
            let data: Data, resp: URLResponse
            do { (data, resp) = try await URLSession.shared.data(for: r) } catch {
                if attempt < 3 { attempt += 1; try await Task.sleep(for: .milliseconds(500 << attempt)); continue }
                throw error
            }
            let http = resp as! HTTPURLResponse
            if http.statusCode == 401 {
                if attempt == 0 { attempt += 1; await auth.expire(); continue }
                throw SyncAuthError(message: "Google sign-in expired")
            }
            let text = String(data: data.prefix(400), encoding: .utf8) ?? ""
            let rate = http.statusCode == 429 || http.statusCode >= 500 || (http.statusCode == 403 && text.range(of: "rateLimit", options: .caseInsensitive) != nil)
            if rate && attempt < 4 { attempt += 1; try await Task.sleep(for: .milliseconds(800 << attempt)); continue }
            guard (200..<300).contains(http.statusCode) else {
                throw NSError(domain: "Drive", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Google Drive error \(http.statusCode): \(text)"])
            }
            return (data, http)
        }
    }

    private func json<T: Decodable>(_ method: String, _ url: URL, body: Data? = nil, headers: [String: String] = [:]) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await send(method, url, body: body, headers: headers).0)
    }

    private func list(_ query: String, fields: String = "id,name,modifiedTime,version,createdTime") async throws -> [DFile] {
        var out: [DFile] = []
        var page: String?
        repeat {
            var c = URLComponents(string: Self.api + "/files")!
            c.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "fields", value: "nextPageToken,files(\(fields))"),
                            URLQueryItem(name: "pageSize", value: "1000"), URLQueryItem(name: "spaces", value: "drive")]
            if let page { c.queryItems?.append(URLQueryItem(name: "pageToken", value: page)) }
            let r: FileList = try await json("GET", c.url!)
            out += r.files ?? []
            page = r.nextPageToken
        } while page != nil
        return out
    }

    private func oldest(_ f: [DFile]) -> DFile? { f.min { ($0.createdTime ?? "") < ($1.createdTime ?? "") } }

    private func folder(_ name: String, parent: String?, role: String) async throws -> String {
        let query = parent.map { "'\(q($0))' in parents and mimeType='\(Self.folderMime)' and name='\(q(name))' and trashed=false" }
            ?? "mimeType='\(Self.folderMime)' and appProperties has { key='docboard' and value='\(role)' } and trashed=false"
        if let f = oldest(try await list(query)) { return f.id }
        var meta: [String: Any] = ["name": name, "mimeType": Self.folderMime, "appProperties": ["docboard": role]]
        if let parent { meta["parents"] = [parent] }
        struct Id: Decodable { var id: String }
        let r: Id = try await json("POST", URL(string: Self.api + "/files?fields=id")!, body: try JSONSerialization.data(withJSONObject: meta),
                                   headers: ["Content-Type": "application/json; charset=UTF-8"])
        return r.id
    }

    private func create(_ name: String, parent: String, data: Data, mime: String) async throws -> String {
        struct Id: Decodable { var id: String }
        let meta = try JSONSerialization.data(withJSONObject: ["name": name, "parents": [parent]])
        if data.count > 4 * 1024 * 1024 {
            let (_, start) = try await send("POST", URL(string: Self.upload + "/files?uploadType=resumable&fields=id")!, body: meta,
                                            headers: ["Content-Type": "application/json; charset=UTF-8", "X-Upload-Content-Type": mime, "X-Upload-Content-Length": "\(data.count)"])
            guard let loc = start.value(forHTTPHeaderField: "Location"), let u = URL(string: loc) else { throw URLError(.badServerResponse) }
            let r: Id = try await json("PUT", u, body: data, headers: ["Content-Type": mime])
            return r.id
        }
        let boundary = "docboard" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
        body += meta
        body += Data("\r\n--\(boundary)\r\nContent-Type: \(mime)\r\n\r\n".utf8)
        body += data
        body += Data("\r\n--\(boundary)--".utf8)
        let r: Id = try await json("POST", URL(string: Self.upload + "/files?uploadType=multipart&fields=id")!, body: body,
                                   headers: ["Content-Type": "multipart/related; boundary=\(boundary)"])
        return r.id
    }

    func open() async throws -> String? {
        root = try await folder("Docboard", parent: nil, role: "root")
        devicesId = try await folder("devices", parent: root, role: "devices")
        mediaId = try await folder("media", parent: root, role: "media")
        struct About: Decodable { struct U: Decodable { var emailAddress: String?; var displayName: String? }; var user: U? }
        let a: About = try await json("GET", URL(string: Self.api + "/about?fields=user(displayName,emailAddress)")!)
        return a.user?.emailAddress ?? a.user?.displayName
    }

    func listDevices() async throws -> [(name: String, ref: String, stamp: String)] {
        let files = try await list("'\(q(devicesId))' in parents and trashed=false").sorted { ($0.createdTime ?? "") < ($1.createdTime ?? "") }
        var seen = Set<String>()
        var out: [(name: String, ref: String, stamp: String)] = []
        for f in files where f.name.hasSuffix(".json") && !seen.contains(f.name) {
            seen.insert(f.name)
            deviceIds[f.name] = f.id
            out.append((f.name, f.id, "\(f.modifiedTime ?? ""):\(f.version ?? "")"))
        }
        return out
    }

    func readDevice(_ ref: String) async throws -> Data {
        try await send("GET", URL(string: "\(Self.api)/files/\(ref)?alt=media")!).0
    }

    func writeDevice(_ name: String, _ data: Data) async throws {
        var id = deviceIds[name]
        if id == nil { id = oldest(try await list("'\(q(devicesId))' in parents and name='\(q(name))' and trashed=false"))?.id }
        if let id {
            _ = try await send("PATCH", URL(string: "\(Self.upload)/files/\(id)?uploadType=media&fields=id")!, body: data, headers: ["Content-Type": "application/json"])
        } else {
            deviceIds[name] = try await create(name, parent: devicesId, data: data, mime: "application/json")
        }
    }

    func listMedia() async throws -> Set<String> {
        for f in try await list("'\(q(mediaId))' in parents and trashed=false", fields: "id,name") where mediaIds[f.name] == nil { mediaIds[f.name] = f.id }
        return Set(mediaIds.keys)
    }

    func uploadMedia(_ name: String, _ data: Data) async throws {
        if mediaIds[name] != nil { return }
        if let f = try await list("'\(q(mediaId))' in parents and name='\(q(name))' and trashed=false", fields: "id,name").first { mediaIds[name] = f.id; return }
        mediaIds[name] = try await create(name, parent: mediaId, data: data, mime: SyncCore.mime(name))
    }

    func downloadMedia(_ name: String) async throws -> Data {
        var id = mediaIds[name]
        if id == nil {
            id = try await list("'\(q(mediaId))' in parents and name='\(q(name))' and trashed=false", fields: "id,name").first?.id
            mediaIds[name] = id
        }
        guard let id else { throw NSError(domain: "Drive", code: 404, userInfo: [NSLocalizedDescriptionKey: "Missing image \(name)"]) }
        return try await send("GET", URL(string: "\(Self.api)/files/\(id)?alt=media")!).0
    }
}
