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
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        tile("تحميل", tester.down, "Mbps")
                        tile("رفع", tester.up, "Mbps")
                        tile("تأخير", tester.latency, "ms")
                    }
                    if tester.running {
                        HStack { ProgressView(); Text("جاري فحص \(tester.phase)...") }
                    }
                    if let e = tester.errorText {
                        Text(e).foregroundColor(.red)
                    }
                    Button {
                        Task { await tester.run() }
                    } label: {
                        Text("ابدأ الفحص").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(tester.running)

                    if let d = tester.down, let l = tester.latency {
                        VStack(alignment: .leading, spacing: 8) {
                            suit("ألعاب", ok: l < 60 && d >= 10)
                            suit("فيديو 4K", ok: d >= 25)
                            suit("مكالمات", ok: l < 120 && d >= 3)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .navigationTitle("فحص السرعة")
        }
    }

    func tile(_ title: String, _ v: Double?, _ unit: String) -> some View {
        VStack {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(v.map { String(format: "%.1f", $0) } ?? "-").font(.title2.bold())
            Text(unit).font(.caption2).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    func suit(_ name: String, ok: Bool) -> some View {
        Label("\(name): \(ok ? "مناسب" : "ضعيف")",
              systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            .foregroundColor(ok ? .green : .red)
    }
}
