import SwiftUI

extension OpticInfo {
    var score: Double {
        guard let rx = rx else { return 0 }
        if rx > -8 { return 0.5 }
        if rx >= -20 { return 1 }
        return max(0, min(1, (rx + 28) / 8))
    }
}

struct LineView: View {
    @EnvironmentObject var settings: Settings
    @State private var info: OpticInfo?
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "LineScope", subtitle: "فحص خط الفايبر", icon: "antenna.radiowaves.left.and.right")
                        hero
                        if let info = info {
                            SectionTitle(text: "قراءة الإشارة", icon: "waveform.path.ecg")
                            HStack(spacing: 12) {
                                MetricTile(icon: "arrow.down.circle.fill", title: "استلام Rx",
                                           value: fmt(info.rx), unit: "dBm", color: info.health.color)
                                MetricTile(icon: "arrow.up.circle.fill", title: "ارسال Tx",
                                           value: fmt(info.tx), unit: "dBm")
                            }
                            SectionTitle(text: "معلومات المودم", icon: "cpu")
                            modemCard(info)
                        }
                        if let e = errorText {
                            Text(e)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .glassCard(cornerRadius: 20, tint: .red)
                        }
                        actions
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task {
            if info == nil, !settings.user.isEmpty, !settings.password.isEmpty {
                await check()
            }
        }
    }

    @ViewBuilder var hero: some View {
        VStack(spacing: 14) {
            if let info = info {
                RingGauge(progress: info.score, color: info.health.color,
                          top: "\(Int(info.score * 100))%", bottom: "جودة الإشارة")
                Text(info.health.title).font(.title2.bold())
                Text(info.health.advice)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
            } else if loading {
                ProgressView().controlSize(.large).padding(.top, 8)
                Text("جاري قراءة الراوتر...").foregroundColor(.secondary)
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.accent)
                Text("اضغط على افحص الخط").font(.headline)
                Text("تأكد انك متصل بواي فاي الراوتر")
                    .font(.subheadline).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .glassCard(cornerRadius: 32, tint: info?.health.color)
    }

    func modemCard(_ i: OpticInfo) -> some View {
        VStack(spacing: 2) {
            InfoRow(icon: "thermometer.medium", title: "الحرارة", value: temp(i.value(["temperature"])))
            Divider().opacity(0.3)
            InfoRow(icon: "bolt.fill", title: "الفولتية", value: volt(i.value(["voltage"])))
            Divider().opacity(0.3)
            InfoRow(icon: "gauge.with.needle", title: "تيار الليزر (Bias)", value: withUnit(i.value(["bias"]), "mA"))
            Divider().opacity(0.3)
            InfoRow(icon: "building.2", title: "الشركة", value: i.value(["vendorname"]) ?? "-")
            Divider().opacity(0.3)
            InfoRow(icon: "number", title: "السيريال", value: i.value(["vendorsn"]) ?? "-")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 24)
    }

    @ViewBuilder var actions: some View {
        Button {
            Task { await check() }
        } label: {
            HStack {
                if loading { ProgressView().tint(.white) }
                Text(loading ? "جاري الفحص..." : "افحص الخط")
            }
        }
        .buttonStyle(GlowButtonStyle())
        .disabled(loading)

        if let info = info {
            ShareLink(item: report(info)) {
                Label("ارسال تقرير صيانة", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .glassCard(cornerRadius: 28)
        }
    }

    func fmt(_ v: Double?) -> String { v.map { String(format: "%.2f", $0) } ?? "-" }

    func withUnit(_ v: String?, _ unit: String) -> String {
        guard let v = v, !v.isEmpty else { return "-" }
        return "\(v) \(unit)"
    }

    func temp(_ v: String?) -> String { withUnit(v, "°C") }

    func volt(_ v: String?) -> String {
        guard let v = v, let n = Double(v) else { return "-" }
        return n > 100 ? String(format: "%.2f V", n / 1000) : String(format: "%.2f V", n)
    }

    func check() async {
        guard !settings.user.isEmpty, !settings.password.isEmpty else {
            errorText = "ادخل اسم المستخدم وكلمة السر من الإعدادات"
            return
        }
        loading = true
        errorText = nil
        do {
            let client = RouterClient(ip: settings.ip, user: settings.user, pass: settings.password)
            info = try await client.fetchOptic()
        } catch {
            errorText = "ما كدرت أقرأ الراوتر: \(error.localizedDescription)\nتأكد إنك متصل بواي فاي الراوتر."
        }
        loading = false
    }

    func report(_ i: OpticInfo) -> String {
        let rx = i.rx.map { String(format: "%.2f dBm", $0) } ?? "-"
        let tx = i.tx.map { String(format: "%.2f dBm", $0) } ?? "-"
        return "تقرير خط الفايبر\nالحالة: \(i.health.title)\nإشارة الاستلام (Rx): \(rx)\nإشارة الارسال (Tx): \(tx)\nالراوتر: Huawei HG8120C"
    }
}
