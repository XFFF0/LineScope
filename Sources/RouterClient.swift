import Foundation
import SwiftUI

enum Health {
    case good, average, bad, strong, unknown

    var title: String {
        switch self {
        case .good: return "الخط ممتاز"
        case .average: return "الخط متوسط"
        case .bad: return "يحتاج صيانة"
        case .strong: return "الإشارة قوية زايد"
        case .unknown: return "ما كدرت أحدد الحالة"
        }
    }
    var advice: String {
        switch self {
        case .good: return "إشارة الفايبر سليمة. إذا عندك بطء، المشكلة غالباً بالراوتر أو الجهاز مو بالخط."
        case .average: return "الإشارة مقبولة بس قريبة من الحد. افحص الكونكتر وانحناءات الكيبل."
        case .bad: return "الإشارة ضعيفة. المشكلة بالفايبر (كيبل أو كونكتر أو قطع). ارسل طلب صيانة."
        case .strong: return "الإشارة أقوى من اللازم وممكن تسبب مشاكل. الفني يحتاج يركّب attenuator."
        case .unknown: return "افتح صفحة التشخيص من الإعدادات وارسل لي الناتج حتى أضبط القراءة."
        }
    }
    var icon: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .average: return "exclamationmark.circle.fill"
        case .bad: return "xmark.octagon.fill"
        case .strong: return "bolt.circle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .good: return .green
        case .average: return .orange
        case .bad: return .red
        case .strong: return .yellow
        case .unknown: return .gray
        }
    }
}

struct OpticInfo {
    var rx: Double?
    var tx: Double?
    var fields: [(String, String)]

    func value(_ keys: [String]) -> String? {
        for (n, v) in fields where keys.contains(n.lowercased()) { return v }
        return nil
    }

    var health: Health {
        guard let rx = rx else { return .unknown }
        if rx > -8 { return .strong }
        if rx >= -25 { return .good }
        if rx >= -27 { return .average }
        return .bad
    }
}

enum RouterError: LocalizedError {
    case badURL, loginFailed, noData
    var errorDescription: String? {
        switch self {
        case .badURL: return "عنوان الراوتر غلط"
        case .loginFailed: return "فشل تسجيل الدخول (تأكد من اليوزر والباسورد)"
        case .noData: return "الراوتر ما رجّع بيانات الإشارة"
        }
    }
}

final class RouterClient {
    private let base: String
    private let user: String
    private let pass: String
    private var cookie = "Cookie=body:Language:english:id=-1"
    private let session: URLSession

    init(ip: String, user: String, pass: String) {
        self.base = "http://\(ip)"
        self.user = user
        self.pass = pass
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.timeoutIntervalForRequest = 8
        self.session = URLSession(configuration: cfg)
    }

    private func enc(_ s: String) -> String {
        var cs = CharacterSet.alphanumerics
        cs.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: cs) ?? s
    }

    private func request(_ path: String, body: String? = nil) async throws -> (String, HTTPURLResponse) {
        guard let url = URL(string: base + path) else { throw RouterError.badURL }
        var req = URLRequest(url: url)
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        if let body = body {
            req.httpMethod = "POST"
            req.httpBody = body.data(using: .utf8)
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw RouterError.noData }
        return (String(decoding: data, as: UTF8.self), http)
    }

    private func login(encodePassword: Bool) async throws {
        cookie = "Cookie=body:Language:english:id=-1"
        let (tokenRaw, _) = try await request("/asp/GetRandCount.asp")
        let token = tokenRaw.replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pw = encodePassword ? Data(pass.utf8).base64EncodedString() : pass
        let body = "UserName=\(enc(user))&PassWord=\(enc(pw))&Language=english&x.X_HW_Token=\(enc(token))"
        let (_, resp) = try await request("/login.cgi", body: body)
        if let sc = resp.value(forHTTPHeaderField: "Set-Cookie"),
           let first = sc.split(separator: ";").first,
           first.contains("sid=") {
            cookie = String(first)
        } else {
            throw RouterError.loginFailed
        }
    }

    private func ensureLogin() async throws {
        do { try await login(encodePassword: true) }
        catch { try await login(encodePassword: false) }
    }

    func fetchRaw(_ path: String) async throws -> String {
        try await ensureLogin()
        let (text, _) = try await request(path)
        return text
    }

    func fetchOptic() async throws -> OpticInfo {
        let html = try await fetchRaw("/html/amp/opticinfo/opticinfo.asp")
        guard html.contains("stOpticInfo") else { throw RouterError.noData }
        return Self.parseOptic(html)
    }

    private static func firstNumber(_ s: String) -> Double? {
        guard let r = s.range(of: #"-?\d+(\.\d+)?"#, options: .regularExpression) else { return nil }
        return Double(s[r])
    }

    static func unescape(_ s: String) -> String {
        let c = Array(s)
        var out = ""
        var i = 0
        while i < c.count {
            if c[i] == "\\", i + 3 < c.count, c[i + 1] == "x",
               let v = UInt32(String(c[i + 2...i + 3]), radix: 16), let u = Unicode.Scalar(v) {
                out.unicodeScalars.append(u)
                i += 4
            } else if c[i] == "\\", i + 5 < c.count, c[i + 1] == "u",
                      let v = UInt32(String(c[i + 2...i + 5]), radix: 16), let u = Unicode.Scalar(v) {
                out.unicodeScalars.append(u)
                i += 6
            } else {
                out.append(c[i])
                i += 1
            }
        }
        return out
    }

    static func parseOptic(_ html: String) -> OpticInfo {
        var names: [String] = []
        if let r = html.range(of: #"function\s+stOpticInfo\s*\(([^)]*)\)"#, options: .regularExpression) {
            let sig = String(html[r])
            if let open = sig.firstIndex(of: "("), let close = sig.lastIndex(of: ")") {
                names = sig[sig.index(after: open)..<close]
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            }
        }
        var values: [String] = []
        if let r = html.range(of: #"new\s+stOpticInfo\s*\(([^)]*)\)"#, options: .regularExpression) {
            let call = String(html[r])
            let ns = call as NSString
            if let re = try? NSRegularExpression(pattern: "\"([^\"]*)\"") {
                for m in re.matches(in: call, range: NSRange(location: 0, length: ns.length)) {
                    values.append(unescape(ns.substring(with: m.range(at: 1))).trimmingCharacters(in: .whitespaces))
                }
            }
        }
        var fields: [(String, String)] = []
        for (i, v) in values.enumerated() {
            let n = i < names.count ? names[i] : "field\(i)"
            fields.append((n, v))
        }
        func find(_ keys: [String]) -> String? {
            for (n, v) in fields {
                let l = n.lowercased()
                if keys.contains(where: { l.contains($0) }) { return v }
            }
            return nil
        }
        let rx = find(["revoptic", "rxpower", "rxoptic"]).flatMap(firstNumber)
        let tx = find(["transoptic", "txpower", "txoptic"]).flatMap(firstNumber)
        return OpticInfo(rx: rx, tx: tx, fields: fields)
    }
}
