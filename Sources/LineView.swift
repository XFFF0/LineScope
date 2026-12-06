import SwiftUI

extension OpticInfo {
    /// Continuous quality score 0...1 (peak around -14 dBm, drops on both sides).
    static func score(forRx rx: Double) -> Double {
        func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * max(0, min(1, t)) }
        if rx >= -8 { return lerp(0.7, 0.2, (rx + 8) / 8) }
        if rx >= -14 { return lerp(1.0, 0.7, (rx + 14) / 6) }
        if rx >= -25 { return lerp(1.0, 0.7, (-14 - rx) / 11) }
        if rx >= -28 { return lerp(0.7, 0.25, (-25 - rx) / 3) }
        return lerp(0.25, 0, (-28 - rx) / 4)
    }

    /// Red (0) -> orange -> yellow -> green (1), changes smoothly with every dBm step.
    static func color(forScore s: Double) -> Color {
        Color(hue: 0.36 * max(0, min(1, s)), saturation: 0.85, brightness: 0.98)
    }

    var score: Double { rx.map { Self.score(forRx: $0) } ?? 0 }
    var gaugeColor: Color { rx == nil ? .gray : Self.color(forScore: score) }
}

struct LineView: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var history: HistoryStore
    @EnvironmentObject var tester: SpeedTester
    @State private var info: OpticInfo?
    @State private var loading = false
    @State private var errorText: String?
    @State private var reportURL: URL?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "LineScope", subtitle: "فحص خط الفايبر", icon: "antenna.radiowaves.left.and.right")
                        hero
                        if let info = info { details(info) }
                        errorCard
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

    // MARK: sections

    @ViewBuilder var hero: some View {
        VStack(spacing: 14) {
            if let info = info {
                RingGauge(progress: info.score, color: info.gaugeColor,
                          top: "\(Int(info.score * 100))%", bottom: "جودة الإشارة")
                Text(LocalizedStringKey(info.health.title)).font(.title2.bold())
                Text(LocalizedStringKey(info.health.advice))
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
        .glassCard(cornerRadius: 32, tint: info?.gaugeColor)
    }

    @ViewBuilder func details(_ i: OpticInfo) -> some View {
        SectionTitle(text: "شنو المشكلة؟", icon: "stethoscope")
        diagCard(i)
        SectionTitle(text: "قراءة الإشارة", icon: "waveform.path.ecg")
        HStack(spacing: 12) {
            MetricTile(icon: "arrow.down.circle.fill", title: "استلام Rx",
                       value: fmt(i.rx), unit: "dBm", color: i.gaugeColor)
            MetricTile(icon: "arrow.up.circle.fill", title: "ارسال Tx",
                       value: fmt(i.tx), unit: "dBm")
        }
        SectionTitle(text: "حالة الخط", icon: "point.3.connected.trianglepath.dotted")
        rowsCard(lineRows(i))
        SectionTitle(text: "معلومات المودم", icon: "cpu")
        rowsCard(modemRows(i))
    }

    func diagCard(_ i: OpticInfo) -> some View {
        let d = Diagnosis.make(i, down: tester.down, latency: tester.latency)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: d.icon).font(.title2).foregroundStyle(d.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(d.title)).font(.headline)
                Text(LocalizedStringKey(d.detail)).font(.subheadline).foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .glassCard(cornerRadius: 24, tint: d.color)
    }

    func rowsCard(_ rows: [(String, String, String)]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(rows.enumerated()), id: \.offset) { item in
                VStack(spacing: 0) {
                    if item.offset > 0 { Divider().opacity(0.3) }
                    InfoRow(icon: item.element.0, title: item.element.1, value: item.element.2)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 24)
    }

    func lineRows(_ i: OpticInfo) -> [(String, String, String)] {
        var r: [(String, String, String)] = []
        r.append(("dot.radiowaves.left.and.right", "فقدان الإشارة LOS", i.los ? "نعم" : "طبيعي"))
        if let t = i.linkDuration { r.append(("clock", "مدة اتصال الخط", t)) }
        if let n = i.txPackets { r.append(("arrow.up.right", "حزم PON المرسلة", n.formatted())) }
        if let n = i.rxPackets { r.append(("arrow.down.left", "حزم PON المستلمة", n.formatted())) }
        if let w = i.wavelengthText { r.append(("rays", "الطول الموجي", w)) }
        if let m = i.value(["maxtxdistance"]) { r.append(("ruler", "أقصى مسافة", "\(m) km")) }
        return r
    }

    func modemRows(_ i: OpticInfo) -> [(String, String, String)] {
        var r: [(String, String, String)] = []
        r.append(("thermometer.medium", "الحرارة", withUnit(i.value(["temperature"]), "°C")))
        r.append(("bolt.fill", "الفولتية", volt(i.value(["voltage"]))))
        r.append(("gauge.with.needle", "تيار الليزر (Bias)", withUnit(i.value(["bias"]), "mA")))
        r.append(("building.2", "الشركة", i.value(["vendorname"]) ?? "-"))
        r.append(("number", "السيريال", i.value(["vendorsn"]) ?? "-"))
        if let d = i.dateCodeText { r.append(("calendar", "تاريخ التصنيع", d)) }
        return r
    }

    @ViewBuilder var errorCard: some View {
        if let e = errorText {
            Text(LocalizedStringKey(e))
                .foregroundColor(.red)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(16)
                .glassCard(cornerRadius: 20, tint: .red)
        }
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
            if let url = reportURL {
                ShareLink(item: url) {
                    Label("ارسال تقرير PDF", systemImage: "doc.richtext")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .glassCard(cornerRadius: 28)
            }
            ShareLink(item: report(info)) {
                Label("ارسال تقرير نصي", systemImage: "text.bubble")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .glassCard(cornerRadius: 28)
            Text("للتقرير الأكمل سوّي فحص السرعة أولاً ثم افحص الخط.")
                .font(.footnote).foregroundColor(.secondary)
        }
    }

    // MARK: helpers

    func fmt(_ v: Double?) -> String { v.map { String(format: "%.2f", $0) } ?? "-" }

    func withUnit(_ v: String?, _ unit: String) -> String {
        guard let v = v, !v.isEmpty else { return "-" }
        return "\(v) \(unit)"
    }

    func volt(_ v: String?) -> String {
        guard let v = v, let n = Double(v) else { return "-" }
        return String(format: "%.2f V", n > 100 ? n / 1000 : n)
    }

    @MainActor
    func check() async {
        guard !settings.user.isEmpty, !settings.password.isEmpty else {
            errorText = "ادخل اسم المستخدم وكلمة السر من الإعدادات"
            return
        }
        loading = true
        errorText = nil
        do {
            let reader = ONUReader(ip: settings.ip, user: settings.user, pass: settings.password, vendor: settings.vendor)
            let result = try await reader.readOptic()
            info = result
            history.add(rx: result.rx, tx: result.tx)
            let d = Diagnosis.make(result, down: tester.down, latency: tester.latency)
            reportURL = makeReportPDF(info: result, diag: d, down: tester.down, up: tester.up, latency: tester.latency, deviceName: settings.deviceName)
        } catch {
            errorText = "ما كدرت أقرأ الراوتر: \(error.localizedDescription)\nتأكد إنك متصل بواي فاي الراوتر."
        }
        loading = false
    }

    func report(_ i: OpticInfo) -> String {
        let rx = i.rx.map { String(format: "%.2f dBm", $0) } ?? "-"
        let tx = i.tx.map { String(format: "%.2f dBm", $0) } ?? "-"
        let d = Diagnosis.make(i, down: tester.down, latency: tester.latency)
        let dev = settings.deviceName.isEmpty ? "" : "\nالراوتر: \(settings.deviceName)"
        return "تقرير خط الفايبر\nالتشخيص: \(d.title)\nإشارة الاستلام (Rx): \(rx)\nإشارة الارسال (Tx): \(tx)\nLOS: \(i.los ? "نعم" : "لا")\(dev)"
    }
}
