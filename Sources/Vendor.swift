import Foundation
import CryptoKit

enum Vendor: String, CaseIterable, Identifiable {
    case auto, huawei, zte, generic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "تلقائي"
        case .huawei: return "Huawei"
        case .zte: return "ZTE"
        case .generic: return "أخرى"
        }
    }
}

private func formEncode(_ s: String) -> String {
    var cs = CharacterSet.alphanumerics
    cs.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: cs) ?? s
}

private func sha256Hex(_ s: String) -> String {
    SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
}

// MARK: - ZTE (best effort, untested on real device)

final class ZTEClient {
    private let base: String
    private let user: String
    private let pass: String
    private let session: URLSession
    static let opticPaths = [
        "/getpage.gch?pid=1002&nextpage=pon_status_link_info_t.gch",
        "/getpage.gch?pid=1002&nextpage=net_pon_status_link_info_t.gch",
        "/getpage.gch?pid=1002&nextpage=pon_status_lan_link_info_t.gch"
    ]

    init(ip: String, user: String, pass: String) {
        self.base = "http://\(ip)"
        self.user = user
        self.pass = pass
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieAcceptPolicy = .always
        cfg.httpShouldSetCookies = true
        cfg.timeoutIntervalForRequest = 8
        self.session = URLSession(configuration: cfg)
    }

    func get(_ path: String) async throws -> String {
        guard let url = URL(string: base + path) else { throw RouterError.badURL }
        let (d, _) = try await session.data(from: url)
        return String(decoding: d, as: UTF8.self)
    }

    func post(_ path: String, body: String) async throws -> String {
        guard let url = URL(string: base + path) else { throw RouterError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body.data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let (d, _) = try await session.data(for: req)
        return String(decoding: d, as: UTF8.self)
    }

    private func opticPage() async -> String? {
        for p in Self.opticPaths {
            if let t = try? await get(p), t.contains("Transfer_meaning") || t.contains("RxPower") { return t }
        }
        return nil
    }

    func login() async throws {
        for hashed in [false, true] {
            let page = try await get("/")
            let token = RouterClient.capture(#"Frm_Logintoken"[^>]*value="(\d+)""#, in: page)
                ?? RouterClient.capture(#"Frm_Logintoken"\)\.value\s*=\s*"(\d+)""#, in: page) ?? ""
            let pw = hashed ? sha256Hex(pass + token) : pass
            let body = "frashnum=&action=login&Frm_Logintoken=\(token)&Username=\(formEncode(user))&Password=\(formEncode(pw))"
            _ = try? await post("/", body: body)
            if await opticPage() != nil { return }
        }
        throw RouterError.loginFailed
    }

    func fetchOptic() async throws -> OpticInfo {
        try await login()
        guard let html = await opticPage(), let info = Self.parse(html) else { throw RouterError.noData }
        return info
    }

    static func parse(_ html: String) -> OpticInfo? {
        var fields: [(String, String)] = []
        if let re = try? NSRegularExpression(pattern: #"Transfer_meaning\('(\w+)'\s*,\s*'([^']*)'\)"#) {
            let ns = html as NSString
            for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                fields.append((ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2))))
            }
        }
        func f(_ k: String) -> String? { fields.first { $0.0.lowercased() == k }?.1 }
        let rx = f("rxpower").flatMap(RouterClient.firstNumber)
        let tx = f("txpower").flatMap(RouterClient.firstNumber)
        guard rx != nil else { return nil }
        var norm: [(String, String)] = []
        if let v = f("temperature") { norm.append(("temperature", v)) }
        if let v = f("volt") ?? f("voltage") { norm.append(("voltage", v)) }
        if let v = f("bias") ?? f("current") { norm.append(("bias", v)) }
        return OpticInfo(rx: rx, tx: tx, fields: norm)
    }
}

// MARK: - Generic (HTTP Basic + dBm scanner)

final class GenericClient {
    private let base: String
    private let auth: String
    private let session: URLSession
    static let paths = ["/", "/status.html", "/status.asp", "/pon.html", "/optical.html", "/index.html", "/html/status/ponstatus.html"]

    init(ip: String, user: String, pass: String) {
        self.base = "http://\(ip)"
        self.auth = "Basic " + Data("\(user):\(pass)".utf8).base64EncodedString()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        self.session = URLSession(configuration: cfg)
    }

    func get(_ path: String) async throws -> String {
        guard let url = URL(string: base + path) else { throw RouterError.badURL }
        var req = URLRequest(url: url)
        req.setValue(auth, forHTTPHeaderField: "Authorization")
        let (d, _) = try await session.data(for: req)
        return String(decoding: d, as: UTF8.self)
    }

    func fetchOptic() async throws -> OpticInfo {
        for p in Self.paths {
            if let html = try? await get(p), let info = Self.parse(html) { return info }
        }
        throw RouterError.unsupported
    }

    static func parse(_ html: String) -> OpticInfo? {
        let text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let rx = RouterClient.capture(#"(?i)(?:rx|receiv\w*|rec\.?)[^0-9\-]{0,40}?(-?\d{1,2}(?:\.\d{1,3})?)\s*dbm"#, in: text).flatMap { Double($0) }
        let tx = RouterClient.capture(#"(?i)(?:tx|transmit\w*|send\w*)[^0-9\-]{0,40}?(-?\d{1,2}(?:\.\d{1,3})?)\s*dbm"#, in: text).flatMap { Double($0) }
        guard rx != nil else { return nil }
        return OpticInfo(rx: rx, tx: tx, fields: [])
    }
}

// MARK: - Facade

struct ONUReader {
    let ip: String
    let user: String
    let pass: String
    let vendor: Vendor

    func detect() async throws -> Vendor {
        guard let url = URL(string: "http://\(ip)/") else { throw RouterError.badURL }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5
        let s = URLSession(configuration: cfg)
        let res = try await s.data(from: url)
        let t = String(decoding: res.0, as: UTF8.self).lowercased()
        if t.contains("getrandcount") || t.contains("huawei") || t.contains("hg8") || t.contains("echolife") { return .huawei }
        if t.contains("frm_logintoken") || t.contains("zte") || t.contains("zxhn") { return .zte }
        return .generic
    }

    private func resolve() async throws -> Vendor {
        vendor == .auto ? try await detect() : vendor
    }

    private func read(_ v: Vendor) async throws -> OpticInfo {
        switch v {
        case .huawei, .auto: return try await RouterClient(ip: ip, user: user, pass: pass).fetchOptic()
        case .zte: return try await ZTEClient(ip: ip, user: user, pass: pass).fetchOptic()
        case .generic: return try await GenericClient(ip: ip, user: user, pass: pass).fetchOptic()
        }
    }

    func readOptic() async throws -> OpticInfo {
        let first = try await resolve()
        var order: [Vendor] = [first]
        if vendor == .auto && first != .generic { order.append(.generic) }
        var lastError: Error = RouterError.unsupported
        for v in order {
            do { return try await read(v) } catch { lastError = error }
        }
        throw lastError
    }

    func raw(_ path: String) async throws -> String {
        switch try await resolve() {
        case .huawei, .auto:
            return try await RouterClient(ip: ip, user: user, pass: pass).fetchRaw(path)
        case .zte:
            let c = ZTEClient(ip: ip, user: user, pass: pass)
            try await c.login()
            return try await c.get(path)
        case .generic:
            return try await GenericClient(ip: ip, user: user, pass: pass).get(path)
        }
    }

    func deviceName() async throws -> String? {
        switch try await resolve() {
        case .huawei, .auto:
            return try await RouterClient(ip: ip, user: user, pass: pass).fetchDeviceName()
        case .zte:
            let page = try await ZTEClient(ip: ip, user: user, pass: pass).get("/")
            if let m = RouterClient.capture(#"\b(ZXHN\s?[A-Z0-9]+|F\d{3}[A-Z]?\d?)\b"#, in: page) { return "ZTE \(m)" }
            return "ZTE"
        case .generic:
            let page = try await GenericClient(ip: ip, user: user, pass: pass).get("/")
            if let t = RouterClient.capture(#"<title>\s*([^<]{1,40}?)\s*</title>"#, in: page),
               !t.lowercased().contains("login") { return t }
            return nil
        }
    }
}
