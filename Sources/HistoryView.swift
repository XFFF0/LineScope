import SwiftUI
import Charts

struct Reading: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let rx: Double
    let tx: Double?
}

@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var readings: [Reading] = []
    private let key = "history.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let r = try? JSONDecoder().decode([Reading].self, from: d) {
            readings = r
        }
    }

    func add(rx: Double?, tx: Double?) {
        guard let rx = rx else { return }
        if let last = readings.last, Date().timeIntervalSince(last.date) < 20 { return }
        readings.append(Reading(date: Date(), rx: rx, tx: tx))
        if readings.count > 300 { readings.removeFirst(readings.count - 300) }
        save()
    }

    func clear() {
        readings = []
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(readings) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject var history: HistoryStore

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "السجل", subtitle: "تتبع الإشارة مع الوقت", icon: "chart.xyaxis.line")
                        if history.readings.count < 2 {
                            emptyCard
                        } else {
                            chartCard
                            statsRow
                            SectionTitle(text: "آخر القراءات", icon: "clock.arrow.circlepath")
                            listCard
                            Button(role: .destructive) {
                                history.clear()
                            } label: {
                                Label("مسح السجل", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                            }
                            .glassCard(cornerRadius: 28)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.xyaxis.line").font(.system(size: 44)).foregroundStyle(Theme.accent)
            Text("ما اكو قراءات كافية").font(.headline)
            Text("افحص الخط مرتين أو أكثر وراح يظهر الرسم البياني هنا.")
                .font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .glassCard(cornerRadius: 28)
    }

    var chartCard: some View {
        let rs = history.readings
        let lo = min((rs.map { $0.rx }.min() ?? -27) - 1, -27)
        let hi = max((rs.map { $0.rx }.max() ?? -15) + 1, -15)
        return VStack(alignment: .leading, spacing: 8) {
            Text("إشارة الاستلام Rx (dBm)").font(.footnote.weight(.semibold)).foregroundColor(.secondary)
            Chart {
                ForEach(rs) { r in
                    LineMark(x: .value("الوقت", r.date), y: .value("Rx", r.rx))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(Theme.accent)
                    PointMark(x: .value("الوقت", r.date), y: .value("Rx", r.rx))
                        .foregroundStyle(OpticInfo.color(forScore: OpticInfo.score(forRx: r.rx)))
                }
                RuleMark(y: .value("حد", -25.0))
                    .foregroundStyle(Color.red.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
            .chartYScale(domain: lo...hi)
            .frame(height: 220)
            Text("الخط الأحمر المتقطع = حد -25 dBm (تحته الإشارة ضعيفة)")
                .font(.caption2).foregroundColor(.secondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    var statsRow: some View {
        let rs = history.readings.map { $0.rx }
        let avg = rs.reduce(0, +) / Double(rs.count)
        return HStack(spacing: 12) {
            MetricTile(icon: "clock", title: "آخر قراءة", value: String(format: "%.1f", rs.last ?? 0), unit: "dBm")
            MetricTile(icon: "sum", title: "المتوسط", value: String(format: "%.1f", avg), unit: "dBm")
            MetricTile(icon: "arrow.down.to.line", title: "الأضعف", value: String(format: "%.1f", rs.min() ?? 0), unit: "dBm", color: .orange)
        }
    }

    var listCard: some View {
        let last = Array(history.readings.suffix(15).reversed())
        return VStack(spacing: 2) {
            ForEach(Array(last.enumerated()), id: \.offset) { item in
                VStack(spacing: 0) {
                    if item.offset > 0 { Divider().opacity(0.3) }
                    InfoRow(icon: "clock",
                            title: item.element.date.formatted(date: .abbreviated, time: .shortened),
                            value: String(format: "%.2f dBm", item.element.rx))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 24)
    }
}
