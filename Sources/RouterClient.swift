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

typealias JSObject = [String: String]

struct OpticInfo {
    var rx: Double?
    var tx: Double?
    var fields: [(String, String)]
    var linkSeconds: Int? = nil
    var txPackets: Int? = nil
    var rxPackets: Int? = nil

    var los: Bool { value(["losstatus"]) == "1" }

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
    case badURL, loginFailed, noData, unsupported
    var errorDescription: String? {
        switch self {
        case .badURL: return "عنوان الراوتر غلط"
        case .loginFailed: return "فشل تسجيل الدخول (تأكد من اليوزر والباسورد)"
        case .noData: return "الراوتر ما رجّع بيانات الإشارة"
        case .unsupported: return "هذا الموديل غير مدعوم بعد. افتح صفحة التشخيص وارسل لي الناتج."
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

    static func firstNumber(_ s: String) -> Double? {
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
        var info = OpticInfo(rx: rx, tx: tx, fields: fields)
        info.linkSeconds = capture(#"var\s+LinkTime\s*=\s*'(\d+)'"#, in: html).flatMap { Int($0) }
        info.txPackets = capture(#"GetPONTxPackets\s*\(\)[^}]*?PONTxPackets\s*=\s*'(\d+)'"#, in: html).flatMap { Int($0) }
        info.rxPackets = capture(#"GetPONRxPackets\s*\(\)[^}]*?PONTxPackets\s*=\s*'(\d+)'"#, in: html).flatMap { Int($0) }
        return info
    }

    static func capture(_ pattern: String, in s: String) -> String? {
        let ns = s as NSString
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}


// MARK: - Network (devices / LAN / WiFi)

struct NetworkInfo {
    var devices: [JSObject] = []
    var ports: [JSObject] = []
    var wifi: [JSObject] = []
    var blocked: [JSObject] = []
    var clients: [JSObject] = []
    var neighbours: [JSObject] = []
    var log: [String] = []
}

extension RouterClient {
    static let devicePaths = [
        "/html/bbsp/userdevinfo/userdevinfo.asp",
        "/html/bbsp/common/GetLanUserDevInfo.asp",
        "/html/bbsp/common/GetLanUserInfo.asp"
    ]
    static let portPaths = [
        "/html/amp/ethinfo/ethinfo.asp",
        "/html/bbsp/lanport/lanport.asp",
        "/html/amp/lanportinfo/lanportinfo.asp"
    ]
    static let wifiPaths = [
        "/html/amp/wlaninfo/wlaninfo.asp",
        "/html/amp/wlanbasic/WlanBasic.asp",
        "/html/amp/wlanbasic/simplewificfg.asp"
    ]
    static let macFilterPaths = ["/html/bbsp/macfilter/macfilter.asp"]
    static var knownPaths: [String] {
        devicePaths + portPaths + wifiPaths + macFilterPaths + [
            "/html/amp/opticinfo/opticinfo.asp",
            "/html/ssmp/deviceinfo/deviceinfo.asp"
        ]
    }

    static func splitArgs(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var quote: Character? = nil
        for ch in s {
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == "," {
                out.append(unescape(cur).trimmingCharacters(in: .whitespacesAndNewlines))
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        out.append(unescape(cur).trimmingCharacters(in: .whitespacesAndNewlines))
        return out
    }

    /// Finds every `function Name(a,b,c){` constructor and the `new Name(...)` calls that use it.
    static func parseObjects(_ html: String) -> [String: [JSObject]] {
        var result: [String: [JSObject]] = [:]
        guard let sigRe = try? NSRegularExpression(pattern: #"function\s+(\w+)\s*\(([^)]*)\)\s*\{"#) else { return result }
        let ns = html as NSString
        let full = NSRange(location: 0, length: ns.length)
        for m in sigRe.matches(in: html, range: full) {
            let name = ns.substring(with: m.range(at: 1))
            let params = ns.substring(with: m.range(at: 2))
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
            if params.count < 2 { continue }
            guard let callRe = try? NSRegularExpression(pattern: "new\\s+" + name + "\\s*\\(([^)]*)\\)") else { continue }
            var objs: [JSObject] = []
            for c in callRe.matches(in: html, range: full) {
                let vals = splitArgs(ns.substring(with: c.range(at: 1)))
                var o = JSObject()
                for (i, p) in params.enumerated() where i < vals.count { o[p] = vals[i] }
                objs.append(o)
            }
            if !objs.isEmpty { result[name] = objs }
        }
        return result
    }

    static func pick(_ all: [String: [JSObject]], _ test: (Set<String>) -> Bool) -> [JSObject] {
        for name in all.keys.sorted() {
            if let objs = all[name], let first = objs.first, test(Set(first.keys)) { return objs }
        }
        return []
    }

    private func scan(_ paths: [String], _ test: (Set<String>) -> Bool, log: inout [String]) async -> [JSObject] {
        for p in paths {
            guard let res = try? await request(p) else {
                log.append("\(p): فشل الاتصال")
                continue
            }
            let found = Self.pick(Self.parseObjects(res.0), test)
            log.append("\(p): \(res.0.count) حرف، \(found.count) عنصر")
            if !found.isEmpty { return found }
        }
        return []
    }

    func fetchNetwork() async throws -> NetworkInfo {
        try await ensureLogin()
        var info = NetworkInfo()
        let devs = await scan(Self.devicePaths, { $0.contains("macaddr") || $0.contains("mac") }, log: &info.log)
        info.devices = devs.filter { !(($0["macaddr"] ?? $0["mac"] ?? "").isEmpty) }
        info.ports = await scan(Self.portPaths, { k in
            !k.contains("macaddr") && k.contains(where: { $0.contains("speed") || $0.contains("bitrate") || $0.contains("duplex") })
        }, log: &info.log)
        if let r = try? await request("/html/amp/wlaninfo/wlaninfo.asp") {
            let o = Self.parseObjects(r.0)
            info.clients = o["stAssociatedDevice"] ?? []
            info.neighbours = o["stNeighbourAP"] ?? []
            info.log.append("wlaninfo: \(info.clients.count) عميل، \(info.neighbours.count) شبكة مجاورة")
        }
        if let r = try? await request("/html/amp/wlanbasic/WlanBasic.asp") {
            let o = Self.parseObjects(r.0)
            let nets = (o["stWlanWifi"] ?? []).filter { !($0["ssid"] ?? "").isEmpty }
            let enabled = nets.filter { $0["enable"] == "1" }
            info.wifi = enabled.isEmpty ? nets : enabled
            info.log.append("WlanBasic: \(info.wifi.count) شبكة")
        }
        info.blocked = await scan(Self.macFilterPaths, { k in k.contains(where: { $0.contains("mac") }) }, log: &info.log)
            .filter { !Self.macValue($0).isEmpty }
        return info
    }

    func probe(_ paths: [String]) async throws -> String {
        try await ensureLogin()
        var out = ""
        for p in paths {
            do {
                let (html, http) = try await request(p)
                let objs = Self.parseObjects(html)
                let summary = objs.map { item -> String in
                    let keys = item.value.first?.keys.sorted().joined(separator: ",") ?? ""
                    return "\(item.key)[\(item.value.count)]: \(keys)"
                }.sorted().joined(separator: "\n   ")
                out += "\(p)\n  HTTP \(http.statusCode), \(html.count) chars\n   \(summary)\n\n"
            } catch {
                out += "\(p)\n  خطأ: \(error.localizedDescription)\n\n"
            }
        }
        return out
    }
}


extension RouterClient {
    /// Reads the router model automatically (device info page, then login page as a fallback).
    func fetchDeviceName() async throws -> String? {
        try await ensureLogin()
        for p in ["/html/ssmp/deviceinfo/deviceinfo.asp", "/index.asp"] {
            guard let res = try? await request(p) else { continue }
            let html = res.0
            let objs = Self.parseObjects(html)
            for name in objs.keys.sorted() {
                guard let first = objs[name]?.first else { continue }
                for k in ["modelname", "productclass", "devicetype", "description"] {
                    if let v = first[k], !v.isEmpty, v != "--", v.count <= 40 { return v }
                }
            }
            if let m = Self.capture(#"\b((?:HG|EG|HN|HS)\d{3,5}[A-Za-z0-9]*)\b"#, in: html) {
                return "Huawei \(m)"
            }
        }
        return nil
    }
}


// MARK: - Block / unblock devices (router MAC filter list)

extension RouterClient {
    static func isMAC(_ s: String) -> Bool {
        s.range(of: #"^([0-9A-Fa-f]{2}[:\-]){5}[0-9A-Fa-f]{2}$"#, options: .regularExpression) != nil
    }

    static func macValue(_ o: JSObject) -> String {
        for (_, v) in o where isMAC(v) { return v }
        return ""
    }

    /// Huawei requires a fresh token for every write.
    private func postForm(_ path: String, body: String) async throws -> String {
        let (tokenRaw, _) = try await request("/asp/GetRandCount.asp")
        let token = tokenRaw.replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let b = (body.isEmpty ? "" : body + "&") + "x.X_HW_Token=" + enc(token)
        return try await request(path, body: b).0
    }

    private func macFilterHas(_ mac: String) async throws -> Bool {
        let html = try await request(Self.macFilterPaths[0]).0
        return Self.unescape(html).lowercased().contains(mac.lowercased())
    }

    /// Adds the MAC to the router's MAC filter list. Never changes the filter mode.
    func blockMAC(_ mac: String) async throws -> Bool {
        try await ensureLogin()
        if try await macFilterHas(mac) { return true }
        _ = try await postForm("/add.cgi?x=InternetGatewayDevice.X_HW_Security.MacFilter&RequestFile=html/bbsp/macfilter/macfilter.asp",
                               body: "x.MACAddress=\(enc(mac))")
        return try await macFilterHas(mac)
    }

    func unblockMAC(_ mac: String) async throws -> Bool {
        try await ensureLogin()
        let html = try await request(Self.macFilterPaths[0]).0
        let objs = Self.pick(Self.parseObjects(html)) { k in k.contains(where: { $0.contains("mac") }) }
        guard let entry = objs.first(where: { Self.macValue($0).lowercased() == mac.lowercased() }),
              let domain = entry["domain"], !domain.isEmpty else { return false }
        _ = try await postForm("/del.cgi?x=\(domain)&RequestFile=html/bbsp/macfilter/macfilter.asp", body: "")
        return !(try await macFilterHas(mac))
    }
}


extension RouterClient {
    /// Prints only the interesting lines of the MAC filter page (form names, modes) for debugging.
    func macFilterSummary() async throws -> String {
        let html = Self.unescape(try await fetchRaw(Self.macFilterPaths[0]))
        let keys = ["add.cgi", "set.cgi", "del.cgi", "x.", "enable", "policy", "right", "blacklist", "whitelist", "mode"]
        var out: [String] = []
        for line in html.components(separatedBy: .newlines) {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || l.count > 400 { continue }
            let low = l.lowercased()
            if keys.contains(where: { low.contains($0) }) { out.append(String(l.prefix(160))) }
            if out.count >= 90 { break }
        }
        return out.joined(separator: "\n")
    }
}
