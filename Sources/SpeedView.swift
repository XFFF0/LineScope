import SwiftUI

final class ByteMeter: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _bytes: Int64 = 0
    private var _active = 0
    private var _failures = 0
    private var _lastStatus = 0
    private var _lastError = ""

    var failures: Int { lock.lock(); defer { lock.unlock() }; return _failures }
    var lastError: String { lock.lock(); defer { lock.unlock() }; return _lastError }
    var lastStatus: Int { lock.lock(); defer { lock.unlock() }; return _lastStatus }
    var bytes: Int64 { lock.lock(); defer { lock.unlock() }; return _bytes }
    var active: Int { lock.lock(); defer { lock.unlock() }; return _active }
    func started() { lock.lock(); _active += 1; lock.unlock() }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let h = response as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            lock.lock(); _failures += 1; _lastStatus = h.statusCode; lock.unlock()
            completionHandler(.cancel)
        } else {
            completionHandler(.allow)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock(); _bytes += Int64(data.count); lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        lock.lock(); _bytes += bytesSent; lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        _active = max(0, _active - 1)
        if let e = error as NSError?, e.code != NSURLErrorCancelled { _lastError = "خطأ \(e.code)" }
        lock.unlock()
    }
}

enum SpeedEngine {
    static func makeSession(_ meter: ByteMeter?) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.timeoutIntervalForRequest = 20
        if let m = meter { return URLSession(configuration: cfg, delegate: m, delegateQueue: nil) }
        return URLSession(configuration: cfg)
    }

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func request(_ url: URL, method: String = "GET") -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if url.host?.contains("cloudflare") == true {
            r.setValue("https://speed.cloudflare.com/", forHTTPHeaderField: "Referer")
            r.setValue("https://speed.cloudflare.com", forHTTPHeaderField: "Origin")
        }
        return r
    }

    /// Median round-trip on a kept-alive connection (TLS handshake excluded) + jitter.
    static func latency() async throws -> (ms: Double, jitter: Double) {
        let session = makeSession(nil)
        defer { session.finishTasksAndInvalidate() }
        let url = URL(string: "https://www.cloudflare.com/cdn-cgi/trace")!
        var samples: [Double] = []
        for i in 0..<12 {
            let t = Date()
            let (_, resp) = try await session.data(for: request(url))
            if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw URLError(.badServerResponse) }
            if i >= 2 { samples.append(Date().timeIntervalSince(t) * 1000) }
        }
        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        var jit = 0.0
        for i in 1..<samples.count { jit += abs(samples[i] - samples[i - 1]) }
        return (median, jit / Double(samples.count - 1))
    }

    /// Time-based measurement: parallel streams, TCP warm-up discarded, live updates.
    private static func measure(meter: ByteMeter, session: URLSession, duration: Double, warmup: Double,
                                topUp: () -> Void, live: (Double) -> Void) async -> Double {
        let start = Date()
        var lastT = start
        var lastB: Int64 = 0
        var warmT = start
        var warmB: Int64 = 0
        var warmed = false
        while Date().timeIntervalSince(start) < duration && meter.failures < 3 {
            topUp()
            try? await Task.sleep(nanoseconds: 250_000_000)
            let now = Date()
            let b = meter.bytes
            let dt = now.timeIntervalSince(lastT)
            if dt > 0 { live(Double(b - lastB) * 8 / dt / 1_000_000) }
            lastT = now
            lastB = b
            if now.timeIntervalSince(start) > 3 && b == 0 { break }
            if !warmed && now.timeIntervalSince(start) >= warmup {
                warmed = true
                warmT = now
                warmB = b
            }
        }
        session.invalidateAndCancel()
        if meter.failures >= 3 || meter.bytes == 0 { return 0 }
        let secs = lastT.timeIntervalSince(warmT)
        guard warmed, secs > 0.5 else {
            return Double(lastB) * 8 / max(lastT.timeIntervalSince(start), 0.1) / 1_000_000
        }
        return Double(lastB - warmB) * 8 / secs / 1_000_000
    }

    static let servers: [(String, String)] = [
        ("Cloudflare", "https://speed.cloudflare.com/__down?bytes=25000000"),
        ("CacheFly", "https://cachefly.cachefly.net/100mb.test"),
        ("Tele2", "https://speedtest.tele2.net/100MB.zip"),
        ("OVH", "https://proof.ovh.net/files/100Mb.dat"),
        ("Hetzner", "https://speed.hetzner.de/100MB.bin")
    ]

    static func download(live: (Double) -> Void) async -> (mbps: Double, server: String, notes: [String]) {
        var notes: [String] = []
        for (name, u) in servers {
            guard let url = URL(string: u) else { continue }
            let r = await downloadOnce(url, live: live)
            if r.mbps > 0.05 { return (r.mbps, name, notes) }
            notes.append("\(name): \(r.note)")
        }
        return (0, "", notes)
    }

    private static func downloadOnce(_ url: URL, live: (Double) -> Void) async -> (mbps: Double, note: String) {
        let meter = ByteMeter()
        let session = makeSession(meter)
        func launch() {
            meter.started()
            session.dataTask(with: request(url)).resume()
        }
        let v = await measure(meter: meter, session: session, duration: 9, warmup: 2,
                              topUp: { while meter.active < 6 { launch() } }, live: live)
        var note = "ما وصلت بيانات"
        if meter.failures > 0 { note = "HTTP \(meter.lastStatus)" }
        else if !meter.lastError.isEmpty { note = meter.lastError }
        return (v, note)
    }

    static func upload(live: (Double) -> Void) async -> Double {
        let meter = ByteMeter()
        let session = makeSession(meter)
        let payload = Data(count: 40_000_000)
        let url = URL(string: "https://speed.cloudflare.com/__up")!
        func launch() {
            let req = request(url, method: "POST")
            meter.started()
            session.uploadTask(with: req, from: payload).resume()
        }
        return await measure(meter: meter, session: session, duration: 9, warmup: 2,
                             topUp: { while meter.active < 4 { launch() } }, live: live)
    }
}

@MainActor
final class SpeedTester: ObservableObject {
    @Published var running = false
    @Published var phase = ""
    @Published var live: Double = 0
    @Published var latency: Double?
    @Published var jitter: Double?
    @Published var server = ""
    @Published var down: Double?
    @Published var up: Double?
    @Published var errorText: String?

    func run() async {
        running = true
        errorText = nil
        latency = nil; jitter = nil; down = nil; up = nil; server = ""
        live = 0
        do {
            phase = "تأخير"
            let l = try await SpeedEngine.latency()
            latency = l.ms
            jitter = l.jitter

            phase = "تحميل"
            live = 0
            let d = await SpeedEngine.download { [weak self] v in
                Task { @MainActor in self?.live = v }
            }
            if d.mbps > 0.05 {
                down = d.mbps
                server = d.server
            } else {
                errorText = "تعذر قياس التحميل: " + d.notes.joined(separator: " • ")
            }

            phase = "رفع"
            live = 0
            let u = await SpeedEngine.upload { [weak self] v in
                Task { @MainActor in self?.live = v }
            }
            if u > 0.05 { up = u } else if errorText == nil { errorText = "تعذر قياس الرفع (السيرفر ما رد)." }
        } catch {
            errorText = "تعذر إجراء الفحص: \(error.localizedDescription)"
        }
        phase = ""
        running = false
    }
}

struct SpeedView: View {
    @EnvironmentObject var tester: SpeedTester

    var shown: String {
        if tester.running { return String(format: "%.1f", tester.live) }
        return tester.down.map { String(format: "%.1f", $0) } ?? "-"
    }

    @ViewBuilder var statusLine: some View {
        if tester.running {
            Text("Mbps • ") + Text(LocalizedStringKey(tester.phase))
        } else if tester.server.isEmpty {
            Text("Mbps تحميل")
        } else {
            Text("Mbps تحميل • ") + Text(tester.server)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "السرعة", subtitle: "فحص سرعة الانترنت", icon: "speedometer")

                        VStack(spacing: 6) {
                            Image(systemName: tester.phase == "رفع" ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                                .font(.title).foregroundStyle(Theme.accent)
                            Text(shown)
                                .font(.system(size: 64, weight: .bold, design: .rounded))
                                .contentTransition(.numericText())
                            statusLine
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .glassCard(cornerRadius: 32, tint: Theme.accent)

                        HStack(spacing: 12) {
                            MetricTile(icon: "arrow.up.circle.fill", title: "رفع",
                                       value: tester.up.map { String(format: "%.1f", $0) } ?? "-", unit: "Mbps")
                            MetricTile(icon: "timer", title: "تأخير",
                                       value: tester.latency.map { String(format: "%.0f", $0) } ?? "-", unit: "ms",
                                       color: .orange)
                            MetricTile(icon: "waveform", title: "تذبذب",
                                       value: tester.jitter.map { String(format: "%.0f", $0) } ?? "-", unit: "ms",
                                       color: .purple)
                        }

                        if let d = tester.down, let l = tester.latency {
                            SectionTitle(text: "مناسب لـ", icon: "checkmark.seal")
                            VStack(spacing: 2) {
                                suit("ألعاب", "gamecontroller.fill", ok: l < 60 && d >= 10)
                                Divider().opacity(0.3)
                                suit("فيديو 4K", "play.rectangle.fill", ok: d >= 25)
                                Divider().opacity(0.3)
                                suit("مكالمات", "phone.fill", ok: l < 120 && d >= 3)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .glassCard(cornerRadius: 24)
                        }

                        if let e = tester.errorText {
                            Text(LocalizedStringKey(e)).foregroundColor(.red).multilineTextAlignment(.center)
                        }

                        Button {
                            Task { await tester.run() }
                        } label: {
                            Text(tester.running ? "جاري الفحص..." : "ابدأ الفحص")
                        }
                        .buttonStyle(GlowButtonStyle())
                        .disabled(tester.running)

                        Text("السرعة تُقاس بين جهازك والانترنت، فاستخدم واي فاي 5GHz أو كيبل وقرّب من الراوتر لنتيجة أدق. الفحص ياخذ حوالي 20 ثانية.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    func suit(_ name: String, _ icon: String, ok: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24)
            Text(name)
            Spacer()
            Label(ok ? "مناسب" : "ضعيف", systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(ok ? .green : .red)
        }
        .padding(.vertical, 6)
    }
}
