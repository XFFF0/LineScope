import SwiftUI

struct LineView: View {
    @EnvironmentObject var settings: Settings
    @State private var info: OpticInfo?
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let info = info { StatusCard(info: info) }
                    if let e = errorText {
                        Text(e).foregroundColor(.red).multilineTextAlignment(.center)
                    }
                    Button {
                        Task { await check() }
                    } label: {
                        HStack {
                            if loading { ProgressView() }
                            Text(loading ? "جاري الفحص..." : "افحص الخط")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(loading)

                    if let info = info {
                        ShareLink(item: report(info)) {
                            Label("ارسال تقرير صيانة", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("LineScope")
        }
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

struct StatusCard: View {
    let info: OpticInfo

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: info.health.icon)
                .font(.system(size: 44))
                .foregroundColor(info.health.color)
            Text(info.health.title).font(.title2.bold())
            Text(info.health.advice)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
            Divider()
            row("استلام (Rx)", info.rx.map { String(format: "%.2f dBm", $0) })
            row("ارسال (Tx)", info.tx.map { String(format: "%.2f dBm", $0) })
            DisclosureGroup("كل الحقول") {
                ForEach(Array(info.fields.enumerated()), id: \.offset) { _, f in
                    row(f.0, f.1)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    func row(_ k: String, _ v: String?) -> some View {
        HStack {
            Text(k).foregroundColor(.secondary)
            Spacer()
            Text(v ?? "-").bold()
        }
    }
}
