import SwiftUI
import Darwin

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

func localIPv4() -> String? {
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
    defer { freeifaddrs(ifaddr) }
    var addr: String?
    var cursor: UnsafeMutablePointer<ifaddrs>? = first
    while let p = cursor {
        let ifa = p.pointee
        if let a = ifa.ifa_addr, a.pointee.sa_family == UInt8(AF_INET),
           String(cString: ifa.ifa_name) == "en0" {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                addr = String(cString: host)
            }
        }
        cursor = ifa.ifa_next
    }
    return addr
}

struct NetworkView: View {
    @EnvironmentObject var settings: Settings
    @State private var net: NetworkInfo?
    @State private var loading = false
    @State private var busy = false
    @State private var errorText: String?
    @State private var notice: String?
    @State private var confirmDevice: JSObject?
    @State private var showConfirm = false
    @State private var myIP: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "الشبكة", subtitle: "الأجهزة والمنافذ والواي فاي", icon: "network")
                        if let n = notice {
                            Text(LocalizedStringKey(n))
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(16)
                                .glassCard(cornerRadius: 20, tint: Theme.accent)
                        }
                        if let net = net { content(net) }
                        if let e = errorText {
                            Text(LocalizedStringKey(e)).foregroundColor(.red).multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity).padding(16)
                                .glassCard(cornerRadius: 20, tint: .red)
                        }
                        Button {
                            Task { await load() }
                        } label: {
                            HStack {
                                if loading || busy { ProgressView().tint(.white) }
                                Text(LocalizedStringKey(loading ? "جاري القراءة..." : (net == nil ? "اقرأ الشبكة" : "تحديث")))
                            }
                        }
                        .buttonStyle(GlowButtonStyle())
                        .disabled(loading || busy)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("حظر الجهاز؟", isPresented: $showConfirm, presenting: confirmDevice) { d in
                Button("حظر", role: .destructive) { Task { await block(d) } }
                Button("إلغاء", role: .cancel) {}
            } message: { d in
                Text("\(displayName(d)) • \(v(d, "macaddr"))\nيتضاف لقائمة الحظر بالراوتر ويمنع من الاتصال.")
            }
        }
    }

    // MARK: content

    @ViewBuilder func content(_ n: NetworkInfo) -> some View {
        SectionTitle(text: "الأجهزة المتصلة", icon: "laptopcomputer.and.iphone", count: n.devices.count)
        if n.devices.isEmpty {
            emptyCard("ما لكيت قائمة الأجهزة بهذي الصفحات.")
        } else {
            ForEach(Array(n.devices.enumerated()), id: \.offset) { item in
                deviceCard(item.element, blocked: n.blocked, clients: n.clients)
            }
        }

        if !n.blocked.isEmpty {
            SectionTitle(text: "الأجهزة المحظورة", icon: "nosign", count: n.blocked.count)
            ForEach(Array(n.blocked.enumerated()), id: \.offset) { item in
                blockedCard(item.element)
            }
        }

        SectionTitle(text: "منافذ LAN", icon: "cable.connector")
        if n.ports.isEmpty {
            emptyCard("ما لكيت معلومات المنافذ بهذي الصفحات.")
        } else {
            ForEach(Array(n.ports.enumerated()), id: \.offset) { item in
                portCard(item.offset + 1, item.element)
            }
        }

        SectionTitle(text: "الواي فاي", icon: "wifi")
        if n.wifi.isEmpty {
            emptyCard("ما لكيت معلومات الواي فاي بهذي الصفحات.")
        } else {
            ForEach(Array(n.wifi.enumerated()), id: \.offset) { item in
                wifiCard(item.element)
            }
            if let advice = channelAdvice(n) {
                Text(LocalizedStringKey(advice)).font(.footnote).foregroundColor(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            }
            if !n.neighbours.isEmpty {
                Text("شبكات واي فاي مجاورة: \(n.neighbours.count)")
                    .font(.footnote).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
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
        Text(LocalizedStringKey(text)).font(.subheadline).foregroundColor(.secondary)
            .frame(maxWidth: .infinity).padding(16).glassCard(cornerRadius: 20)
    }

    func v(_ d: JSObject, _ k: String) -> String {
        let s = d[k] ?? ""
        return s.isEmpty ? "-" : s
    }

    func displayName(_ d: JSObject) -> String {
        let h = d["hostname"] ?? ""
        return h.isEmpty || h == "--" ? "جهاز غير معروف" : h
    }

    func isBlocked(_ mac: String, in list: [JSObject]) -> Bool {
        list.contains { RouterClient.macValue($0).lowercased() == mac.lowercased() }
    }

    func clientInfo(_ mac: String, _ clients: [JSObject]) -> String? {
        guard let c = clients.first(where: { ($0["associateddevicemacaddress"] ?? "").lowercased() == mac.lowercased() }) else { return nil }
        var parts: [String] = []
        if let r = c["x_hw_rssi"], !r.isEmpty { parts.append("إشارة \(r) dBm") }
        if let t = c["x_hw_txrate"], !t.isEmpty { parts.append("\(t) Mbps") }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    func portCard(_ n: Int, _ o: JSObject) -> some View {
        let status = (o["status"] ?? "").lowercased()
        let up = status.contains("up") && !status.contains("down")
        let speed = Int(o["speed"] ?? "") ?? 0
        return VStack(spacing: 2) {
            HStack {
                Image(systemName: "cable.connector").foregroundStyle(up ? Color.green : Color.gray)
                Text("منفذ LAN\(n)").font(.headline)
                Spacer()
                Text(up ? "متصل" : "غير متصل").font(.subheadline.weight(.semibold))
                    .foregroundColor(up ? .green : .secondary)
            }
            if up && speed > 0 {
                InfoRow(icon: "speedometer", title: "السرعة", value: "\(speed) Mbps")
            }
            if let m = o["mode"], !m.isEmpty {
                InfoRow(icon: "slider.horizontal.3", title: "الوضع", value: m)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 20)
    }

    func wifiCard(_ o: JSObject) -> some View {
        let auto = o["autochannelenable"] == "1"
        return VStack(spacing: 2) {
            HStack {
                Image(systemName: "wifi").foregroundStyle(Theme.accent)
                Text(o["ssid"] ?? "-").font(.headline)
                Spacer()
                Text(o["enable"] == "1" ? "شغّال" : "مطفي").font(.caption)
                    .foregroundColor(o["enable"] == "1" ? .green : .secondary)
            }
            InfoRow(icon: "dot.radiowaves.left.and.right", title: "القناة",
                    value: auto ? "تلقائي (\(v(o, "channel")))" : v(o, "channel"))
            if let m = o["mode"], !m.isEmpty { InfoRow(icon: "wifi.router", title: "الوضع", value: m) }
            if let p = o["power"], !p.isEmpty { InfoRow(icon: "bolt.fill", title: "القدرة", value: "\(p)%") }
        }
        .padding(16)
        .glassCard(cornerRadius: 20)
    }

    func deviceCard(_ d: JSObject, blocked: [JSObject], clients: [JSObject]) -> some View {
        let isWifi = (d["porttype"] ?? "").lowercased().contains("wifi")
            || (d["port"] ?? "").lowercased().contains("ssid")
        let mac = d["macaddr"] ?? ""
        let isMine = myIP != nil && d["ipaddr"] == myIP
        let isBlk = isBlocked(mac, in: blocked)
        return HStack(spacing: 12) {
            Image(systemName: isWifi ? "wifi" : "network")
                .font(.title3).foregroundStyle(isBlk ? Color.red : Theme.accent).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(displayName(d)).font(.headline)
                Text("\(v(d, "ipaddr")) • \(v(d, "macaddr"))")
                    .font(.caption).foregroundColor(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
                Text(v(d, "port")).font(.caption2).foregroundColor(.secondary)
                if let sig = clientInfo(mac, clients) {
                    Text(sig).font(.caption2).foregroundStyle(Theme.accent)
                }
            }
            Spacer(minLength: 0)
            if isMine {
                Text("جهازك").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
            } else if isBlk {
                Button("إلغاء الحظر") { Task { await unblock(mac) } }
                    .buttonStyle(.bordered).tint(.green).disabled(busy)
            } else if !mac.isEmpty {
                Button {
                    confirmDevice = d
                    showConfirm = true
                } label: {
                    Label("حظر", systemImage: "nosign")
                }
                .buttonStyle(.bordered).tint(.red).disabled(busy)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 20, tint: isBlk ? .red : nil)
    }

    func blockedCard(_ o: JSObject) -> some View {
        let mac = RouterClient.macValue(o)
        return HStack(spacing: 12) {
            Image(systemName: "nosign").font(.title3).foregroundStyle(Color.red).frame(width: 30)
            Text(mac).font(.system(.subheadline, design: .monospaced))
                .environment(\.layoutDirection, .leftToRight)
            Spacer(minLength: 0)
            Button("إلغاء الحظر") { Task { await unblock(mac) } }
                .buttonStyle(.bordered).tint(.green).disabled(busy)
        }
        .padding(16)
        .glassCard(cornerRadius: 20, tint: .red)
    }

    /// Counts neighbouring networks that overlap each 2.4GHz channel and suggests 1, 6 or 11.
    func channelAdvice(_ n: NetworkInfo) -> String? {
        guard let w = n.wifi.first, let own = Int(w["channel"] ?? ""), (1...13).contains(own) else { return nil }
        func load(_ c: Int) -> Int {
            n.neighbours.filter { a in
                guard let ch = Int(a["channel"] ?? "") else { return false }
                return abs(ch - c) < 5
            }.count
        }
        let best = [1, 6, 11].min(by: { load($0) < load($1) }) ?? own
        if w["autochannelenable"] == "1" {
            return "القناة تلقائية حالياً. أقل ازدحاماً: \(best) (\(load(best)) شبكة متداخلة)."
        }
        if best != own && load(own) > load(best) {
            return "القناة \(own) فيها \(load(own)) شبكة متداخلة. الأفضل القناة \(best) (\(load(best)))."
        }
        return nil
    }

    // MARK: actions

    func client() -> RouterClient {
        RouterClient(ip: settings.ip, user: settings.user, pass: settings.password)
    }

    @MainActor
    func block(_ d: JSObject) async {
        let mac = d["macaddr"] ?? ""
        guard !mac.isEmpty else { return }
        busy = true
        notice = nil
        errorText = nil
        do {
            let ok = try await client().blockMAC(mac)
            notice = ok
                ? "تمت اضافة \(displayName(d)) لقائمة الحظر.\nإذا بقى متصل، فعّل MAC Filter بوضع Blacklist من واجهة الراوتر (Security)."
                : "الراوتر ما قبل الطلب. افتح الإعدادات ← صفحة التشخيص ← فحص كل الصفحات المعروفة وارسل لي الناتج."
        } catch {
            errorText = "فشل الحظر: \(error.localizedDescription)"
        }
        busy = false
        await load()
    }

    @MainActor
    func unblock(_ mac: String) async {
        busy = true
        notice = nil
        errorText = nil
        do {
            let ok = try await client().unblockMAC(mac)
            notice = ok ? "تم إلغاء الحظر." : "ما كدرت ألغي الحظر. شيّك الراوتر يدوياً."
        } catch {
            errorText = "فشل إلغاء الحظر: \(error.localizedDescription)"
        }
        busy = false
        await load()
    }

    @MainActor
    func load() async {
        guard !settings.user.isEmpty, !settings.password.isEmpty else {
            errorText = "ادخل اسم المستخدم وكلمة السر من الإعدادات"
            return
        }
        loading = true
        myIP = localIPv4()
        do {
            net = try await client().fetchNetwork()
        } catch {
            errorText = "ما كدرت أقرأ الراوتر: \(error.localizedDescription)"
        }
        loading = false
    }
}
