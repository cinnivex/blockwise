import Foundation

public struct BlockwiseError: LocalizedError, Sendable {
    public let message: String
    /// True when the user has to sign in again.
    public let needsSignIn: Bool
    public init(_ message: String, needsSignIn: Bool = false) {
        self.message = message; self.needsSignIn = needsSignIn
    }
    public var errorDescription: String? { message }
}

/// A Supabase sign-in session. Saved in the Keychain between launches.
public struct Session: Codable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var email: String?

    /// Refresh a minute early so requests never race the expiry.
    public func isExpired(at now: Date = Date()) -> Bool { now >= expiresAt.addingTimeInterval(-60) }
}

/// Talks to the Blockwise website API and Supabase sign-in.
public actor BlockwiseClient {
    public static let defaultSite = URL(string: "https://blockwise-three.vercel.app")!
    private static let sessionAccount = "session"

    public let site: URL
    private let http: URLSession
    private var config: SiteConfig?
    private var session: Session?

    public init(site: URL = BlockwiseClient.defaultSite) {
        self.site = site
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.httpAdditionalHeaders = ["User-Agent": "BlockwiseBar/1.0 (macOS)"]
        http = URLSession(configuration: cfg)
        if let data = Keychain.get(account: Self.sessionAccount) {
            session = try? JSONDecoder().decode(Session.self, from: data)
        }
    }

    public var isSignedIn: Bool { session != nil }
    public var email: String? { session?.email }

    // MARK: - Sign in / out

    public func signIn(email: String, password: String) async throws {
        let cfg = try await siteConfig()
        let body = ["email": email, "password": password]
        let s = try await tokenRequest(cfg: cfg, grant: "password", body: body)
        try save(s)
    }

    public func signOut() async {
        if let s = session, let cfg = config,
           var req = makeURL(cfg.supabaseUrl, path: "/auth/v1/logout").map({ URLRequest(url: $0) }) {
            req.httpMethod = "POST"
            req.setValue(cfg.supabaseKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
            _ = try? await http.data(for: req)
        }
        session = nil
        Keychain.delete(account: Self.sessionAccount)
    }

    // MARK: - API

    public func dayState(for day: DayRange) async throws -> DayState {
        var comps = URLComponents(url: site.appendingPathComponent("api/v1/state"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "from", value: ISODate.string(day.start)),
            URLQueryItem(name: "to", value: ISODate.string(day.end)),
        ]
        return try await api(comps.url!, method: "GET", body: nil)
    }

    public func start(categoryID: String, mode: TimerMode, plannedSeconds: Int?) async throws -> TimerResult {
        var body: [String: Any] = ["categoryId": categoryID, "mode": mode.rawValue]
        if let p = plannedSeconds { body["plannedSeconds"] = p }
        return try await api(site.appendingPathComponent("api/v1/timer/start"), method: "POST", body: body)
    }

    public func stop() async throws -> TimerResult {
        try await api(site.appendingPathComponent("api/v1/timer/stop"), method: "POST", body: [:])
    }

    // MARK: - Internals

    private func api<T: Decodable>(_ url: URL, method: String, body: [String: Any]?) async throws -> T {
        var attempt = 0
        while true {
            let token = try await validAccessToken()
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let body {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
            }
            let (data, response) = try await send(req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && attempt == 0 {
                // The token may have been revoked early: refresh once and retry.
                attempt += 1
                try await refresh(force: true)
                continue
            }
            guard (200..<300).contains(status) else { throw Self.apiError(data, status: status) }
            do {
                return try JSON.decoder.decode(T.self, from: data)
            } catch {
                throw BlockwiseError("Blockwise sent something unexpected. Update the app or try again.")
            }
        }
    }

    private func validAccessToken() async throws -> String {
        guard let s = session else { throw BlockwiseError("Sign in to continue.", needsSignIn: true) }
        if s.isExpired() { try await refresh(force: false) }
        return session!.accessToken
    }

    private func refresh(force: Bool) async throws {
        guard let s = session else { throw BlockwiseError("Sign in to continue.", needsSignIn: true) }
        if !force && !s.isExpired() { return }
        let cfg = try await siteConfig()
        do {
            var fresh = try await tokenRequest(cfg: cfg, grant: "refresh_token", body: ["refresh_token": s.refreshToken])
            if fresh.email == nil { fresh.email = s.email }
            try save(fresh)
        } catch let e as BlockwiseError where e.needsSignIn {
            session = nil
            Keychain.delete(account: Self.sessionAccount)
            throw BlockwiseError("Your session expired. Sign in again.", needsSignIn: true)
        }
    }

    private func tokenRequest(cfg: SiteConfig, grant: String, body: [String: String]) async throws -> Session {
        guard var comps = makeURL(cfg.supabaseUrl, path: "/auth/v1/token")
            .flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }) else {
            throw BlockwiseError("Blockwise's sign-in settings look wrong.")
        }
        comps.queryItems = [URLQueryItem(name: "grant_type", value: grant)]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "POST"
        req.setValue(cfg.supabaseKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await send(req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let code = (obj?["error_code"] as? String) ?? (obj?["error"] as? String) ?? ""
            let text = ((obj?["msg"] ?? obj?["error_description"] ?? obj?["message"]) as? String) ?? ""
            if code == "invalid_credentials" || text.localizedCaseInsensitiveContains("invalid login") {
                throw BlockwiseError("That email and password don't match. Try again.", needsSignIn: true)
            }
            if code == "email_not_confirmed" {
                throw BlockwiseError("Confirm your email first, then sign in.", needsSignIn: true)
            }
            if status == 429 { throw BlockwiseError("Too many attempts. Wait a minute and try again.") }
            if status == 400 || status == 401 || status == 403 {
                throw BlockwiseError(text.isEmpty ? "Sign in again." : text, needsSignIn: true)
            }
            throw BlockwiseError("Couldn't sign in right now. Try again in a moment.")
        }

        struct TokenResponse: Decodable {
            let accessToken: String
            let refreshToken: String
            let expiresIn: Double
            let user: User?
            struct User: Decodable { let email: String? }
        }
        let t = try JSON.decoder.decode(TokenResponse.self, from: data)
        return Session(accessToken: t.accessToken, refreshToken: t.refreshToken,
                       expiresAt: Date().addingTimeInterval(t.expiresIn), email: t.user?.email)
    }

    private func siteConfig() async throws -> SiteConfig {
        if let config { return config }
        let (data, response) = try await send(URLRequest(url: site.appendingPathComponent("api/v1/config")))
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let cfg = try? JSONDecoder().decode(SiteConfig.self, from: data) else {
            throw BlockwiseError("Couldn't reach Blockwise. Check your internet connection.")
        }
        config = cfg
        return cfg
    }

    private func save(_ s: Session) throws {
        session = s
        try Keychain.set(try JSONEncoder().encode(s), account: Self.sessionAccount)
    }

    private func send(_ req: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await http.data(for: req)
        } catch {
            throw BlockwiseError("Couldn't reach Blockwise. Check your internet connection.")
        }
    }

    private func makeURL(_ base: String, path: String) -> URL? {
        URL(string: base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path)
    }

    private static func apiError(_ data: Data, status: Int) -> BlockwiseError {
        let msg = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
        return BlockwiseError(msg ?? "Something went wrong (\(status)). Try again.", needsSignIn: status == 401)
    }
}
