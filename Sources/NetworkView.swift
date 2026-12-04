import SwiftUI

struct ObjectCard: View {
    let title: String
    let obj: JSObject

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(obj.keys.sorted().filter { $0 != "domain" && !(obj[$0] ?? "").isEmpty }, id: \.self) { k in
                HStack {
                    Text(k).font(.caption).foregroundColor(.secondary)
                    Spacer()
                    Text(obj[k] ?? "").font(.caption.weight(.semibold))
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 20)
    }
}

struct NetworkView: View {
    @EnvironmentObject var settings: Settings
    @State private var net: NetworkInfo?
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "الشبكة", subtitle: "الأجهزة والمنافذ والواي فاي", icon: "network")
                        if let net = net { content(net) }
                        if let e = errorText {
                            Text(e).foregroundColor(.red).multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity).padding(16)
                                .glassCard(cornerRadius: 20, tint: .red)
                        }
                        Button {
                            Task { await load() }
                        } label: {
                            HStack {
                                if loading { ProgressView().tint(.white) }
                                Text(loading ? "جاري القراءة..." : (net == nil ? "اقرأ الشبكة" : "تحديث"))
                            }
                        }
                        .buttonStyle(GlowButtonStyle())
                        .disabled(loading)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    @ViewBuilder func content(_ n: NetworkInfo) -> some View {
        SectionTitle(text: "الأجهزة المتصلة (\(n.devices.count))", icon: "laptopcomputer.and.iphone")
        if n.devices.isEmpty {
            emptyCard("ما لكيت قائمة الأجهزة بهذي الصفحات.")
        } else {
            ForEach(Array(n.devices.enumerated()), id: \.offset) { item in
                deviceCard(item.element)
            }
        }

        SectionTitle(text: "منافذ LAN", icon: "cable.connector")
        if n.ports.isEmpty {
            emptyCard("ما لكيت معلومات المنافذ بهذي الصفحات.")
        } else {
            ForEach(Array(n.ports.enumerated()), id: \.offset) { item in
                ObjectCard(title: "منفذ \(item.offset + 1)", obj: item.element)
            }
        }

        SectionTitle(text: "الواي فاي", icon: "wifi")
        if n.wifi.isEmpty {
            emptyCard("ما لكيت معلومات الواي فاي بهذي الصفحات.")
        } else {
            ForEach(Array(n.wifi.enumerated()), id: \.offset) { item in
                ObjectCard(title: item.element["ssid"] ?? "شبكة \(item.offset + 1)", obj: item.element)
                if let advice = channelAdvice(item.element) {
                    Text(advice).font(.footnote).foregroundColor(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                }
            }
        }

        if n.devices.isEmpty || n.ports.isEmpty || n.wifi.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("إذا شي ناقص: افتح الإعدادات ← صفحة التشخيص ← فحص كل الصفحات المعروفة، وارسل لي الناتج.")
                    .font(.footnote).foregroundColor(.secondary)
                ForEach(n.log, id: \.self) { l in
                    Text(l).font(.system(size: 10, design: .monospaced)).foregroundColor(.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .glassCard(cornerRadius: 18)
        }
    }

    func emptyCard(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundColor(.secondary)
            .frame(maxWidth: .infinity).padding(16).glassCard(cornerRadius: 20)
    }

    func v(_ d: JSObject, _ k: String) -> String {
        let s = d[k] ?? ""
        return s.isEmpty ? "-" : s
    }

    func deviceCard(_ d: JSObject) -> some View {
        let isWifi = (d["porttype"] ?? "").lowercased().contains("wifi")
            || (d["port"] ?? "").lowercased().contains("ssid")
        let host = d["hostname"] ?? ""
        return HStack(spacing: 12) {
            Image(systemName: isWifi ? "wifi" : "network")
                .font(.title3).foregroundStyle(Theme.accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(host.isEmpty || host == "--" ? "جهاز غير معروف" : host).font(.headline)
                Text("\(v(d, "ipaddr")) • \(v(d, "macaddr"))")
                    .font(.caption).foregroundColor(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Spacer(minLength: 0)
            Text(v(d, "port")).font(.caption).foregroundColor(.secondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 20)
    }

    func channelAdvice(_ w: JSObject) -> String? {
        guard let c = w["channel"], let n = Int(c), (1...13).contains(n), ![1, 6, 11].contains(n) else { return nil }
        return "القناة \(n) على 2.4GHz تتداخل مع قنوات ثانية. الأفضل 1 أو 6 أو 11."
    }

    @MainActor
    func load() async {
        guard !settings.user.isEmpty, !settings.password.isEmpty else {
            errorText = "ادخل اسم المستخدم وكلمة السر من الإعدادات"
            return
        }
        loading = true
        errorText = nil
        do {
            let c = RouterClient(ip: settings.ip, user: settings.user, pass: settings.password)
            net = try await c.fetchNetwork()
        } catch {
            errorText = "ما كدرت أقرأ الراوتر: \(error.localizedDescription)"
        }
        loading = false
    }
}
