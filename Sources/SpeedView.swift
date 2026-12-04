import SwiftUI

enum SpeedEngine {
    static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 30
        return URLSession(configuration: cfg)
    }()

    static func latency() async throws -> Double {
        var samples: [Double] = []
        let url = URL(string: "https://speed.cloudflare.com/__down?bytes=0")!
        for i in 0..<6 {
            let t = Date()
            _ = try await session.data(from: url)
            if i > 0 { samples.append(Date().timeIntervalSince(t) * 1000) }
        }
        return samples.reduce(0, +) / Double(samples.count)
    }

    static func download() async throws -> Double {
        let url = URL(string: "https://speed.cloudflare.com/__down?bytes=10000000")!
        let start = Date()
        let total = try await withThrowingTaskGroup(of: Int.self) { group -> Int in
            for _ in 0..<4 {
                group.addTask {
                    let (d, _) = try await session.data(from: url)
                    return d.count
                }
            }
            var sum = 0
            for try await n in group { sum += n }
            return sum
        }
        return Double(total) * 8 / Date().timeIntervalSince(start) / 1_000_000
    }

    static func upload() async throws -> Double {
        var req = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up")!)
        req.httpMethod = "POST"
        let payload = Data(count: 6_000_000)
        let start = Date()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                group.addTask { _ = try await session.upload(for: req, from: payload) }
            }
            try await group.waitForAll()
        }
        return Double(payload.count * 3) * 8 / Date().timeIntervalSince(start) / 1_000_000
    }
}

@MainActor
final class SpeedTester: ObservableObject {
    @Published var running = false
    @Published var phase = ""
    @Published var latency: Double?
    @Published var down: Double?
    @Published var up: Double?
    @Published var errorText: String?

    func run() async {
        running = true
        errorText = nil
        latency = nil; down = nil; up = nil
        do {
            phase = "التأخير"
            latency = try await SpeedEngine.latency()
            phase = "التحميل"
            down = try await SpeedEngine.download()
            phase = "الرفع"
            up = try await SpeedEngine.upload()
        } catch {
            errorText = error.localizedDescription
        }
        phase = ""
        running = false
    }
}

struct SpeedView: View {
    @StateObject private var tester = SpeedTester()

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "السرعة", subtitle: "فحص سرعة الانترنت", icon: "speedometer")

                        VStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.title).foregroundStyle(Theme.accent)
                            Text(tester.down.map { String(format: "%.1f", $0) } ?? "-")
                                .font(.system(size: 64, weight: .bold, design: .rounded))
                            Text("Mbps تحميل").foregroundColor(.secondary)
                            if tester.running {
                                HStack { ProgressView(); Text("جاري فحص \(tester.phase)...") }
                                    .font(.footnote).padding(.top, 6)
                            }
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
                            Text(e).foregroundColor(.red).multilineTextAlignment(.center)
                        }

                        Button {
                            Task { await tester.run() }
                        } label: {
                            Text(tester.running ? "جاري الفحص..." : "ابدأ الفحص")
                        }
                        .buttonStyle(GlowButtonStyle())
                        .disabled(tester.running)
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
