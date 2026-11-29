import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit

/// Google sign-in for the iPad app: OAuth 2.0 for iOS apps (ASWebAuthenticationSession + PKCE,
/// redirect to the reversed client id). The refresh token lives in the Keychain.
actor GoogleAuth {
    static let scope = "https://www.googleapis.com/auth/drive.file"
    /// From Info.plist (DocboardGoogleClientID = $(GOOGLE_IOS_CLIENT_ID), set in ipad/Config/Secrets.xcconfig).
    static let clientId: String? = {
        let v = (Bundle.main.object(forInfoDictionaryKey: "DocboardGoogleClientID") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return v.hasSuffix(".apps.googleusercontent.com") ? v : nil
    }()
    static var isConfigured: Bool { clientId != nil }

    private var access: (token: String, exp: Date)?
    private let keychainKey = "google-refresh-token"

    private var scheme: String { "com.googleusercontent.apps." + (Self.clientId ?? "").replacingOccurrences(of: ".apps.googleusercontent.com", with: "") }
    private var redirect: String { scheme + ":/oauth2redirect" }

    // MARK: Keychain

    private func readRefresh() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Docboard", kSecAttrAccount as String: keychainKey,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private func writeRefresh(_ token: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Docboard", kSecAttrAccount as String: keychainKey]
        SecItemDelete(base as CFDictionary)
        guard let token else { return }
        var add = base
        add[kSecValueData as String] = Data(token.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    var isSignedIn: Bool { readRefresh() != nil }

    // MARK: Tokens

    private struct TokenResponse: Decodable {
        var access_token: String?
        var expires_in: Double?
        var refresh_token: String?
        var error: String?
        var error_description: String?
    }

    private func tokenRequest(_ params: [String: String]) async throws -> TokenResponse {
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = (params.merging(["client_id": Self.clientId ?? ""]) { a, _ in a }).map { URLQueryItem(name: $0.key, value: $0.value) }
        r.httpBody = Data((c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, resp) = try await URLSession.shared.data(for: r)
        let tok = (try? JSONDecoder().decode(TokenResponse.self, from: data)) ?? TokenResponse()
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            let err = tok.error ?? "HTTP \(status)"
            if ["invalid_grant", "unauthorized_client", "invalid_client"].contains(err) { throw SyncAuthError(message: tok.error_description ?? err) }
            throw NSError(domain: "Google", code: status, userInfo: [NSLocalizedDescriptionKey: "Google sign-in failed: \(err)"])
        }
        return tok
    }

    func accessToken() async throws -> String {
        if let a = access, a.exp.timeIntervalSinceNow > 60 { return a.token }
        guard let refresh = readRefresh() else { throw SyncAuthError(message: "Not signed in") }
        let tok = try await tokenRequest(["refresh_token": refresh, "grant_type": "refresh_token"])
        guard let t = tok.access_token else { throw SyncAuthError(message: "No access token") }
        access = (t, Date().addingTimeInterval(tok.expires_in ?? 3600))
        return t
    }

    func expire() { access = nil }

    // MARK: Sign in / out

    func signIn() async throws {
        guard Self.isConfigured else { throw SyncAuthError(message: "This build has no Google sign-in keys") }
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = Data(bytes).base64URL
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = UUID().uuidString
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: Self.clientId), .init(name: "redirect_uri", value: redirect), .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scope), .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state), .init(name: "access_type", value: "offline"), .init(name: "prompt", value: "consent")
        ]
        let callback = try await WebAuth.run(url: c.url!, scheme: scheme)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let get = { (n: String) in items.first { $0.name == n }?.value }
        guard get("state") == state else { throw SyncAuthError(message: "Sign-in didn’t match. Try again.") }
        guard let code = get("code") else { throw NSError(domain: "Google", code: 1, userInfo: [NSLocalizedDescriptionKey: get("error") ?? "Sign-in was cancelled"]) }
        let tok = try await tokenRequest(["code": code, "code_verifier": verifier, "grant_type": "authorization_code", "redirect_uri": redirect])
        guard let refresh = tok.refresh_token, let t = tok.access_token else { throw SyncAuthError(message: "Google didn’t return a refresh token") }
        writeRefresh(refresh)
        access = (t, Date().addingTimeInterval(tok.expires_in ?? 3600))
    }

    func signOut() async {
        let r = readRefresh()
        writeRefresh(nil)
        access = nil
        if let r {
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("token=\(r.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")".utf8)
            _ = try? await URLSession.shared.data(for: req)
        }
    }
}

/// Runs ASWebAuthenticationSession on the main actor.
@MainActor
private final class WebAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    private static var current: WebAuth?
    private var session: ASWebAuthenticationSession?

    static func run(url: URL, scheme: String) async throws -> URL {
        let w = WebAuth()
        current = w
        defer { current = nil }
        return try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { url, err in
                if let url { cont.resume(returning: url) } else { cont.resume(throwing: err ?? URLError(.cancelled)) }
            }
            s.presentationContextProvider = w
            s.prefersEphemeralWebBrowserSession = false
            w.session = s
            if !s.start() { cont.resume(throwing: URLError(.cannotOpenFile)) }
        }
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
