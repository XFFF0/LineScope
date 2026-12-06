import SwiftUI

struct GlassField<Content: View>: View {
    let icon: String
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title)).font(.caption).foregroundColor(.secondary)
                content
            }
        }
        .padding(.vertical, 6)
    }
}

struct SettingsView: View {
    @EnvironmentObject var settings: Settings

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "الإعدادات", subtitle: settings.deviceName, icon: "gearshape.fill")

                        SectionTitle(text: "الراوتر", icon: "server.rack")
                        VStack(spacing: 2) {
                            GlassField(icon: "cpu", title: "نوع الجهاز") {
                                Picker("", selection: $settings.vendor) {
                                    ForEach(Vendor.allCases) { v in Text(LocalizedStringKey(v.title)).tag(v) }
                                }
                                .pickerStyle(.segmented)
                            }
                            Divider().opacity(0.3)
                            GlassField(icon: "network", title: "عنوان الراوتر IP") {
                                TextField("192.168.100.1", text: $settings.ip)
                                    .keyboardType(.numbersAndPunctuation)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            Divider().opacity(0.3)
                            GlassField(icon: "person.fill", title: "اسم المستخدم") {
                                TextField("username", text: $settings.user)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                            Divider().opacity(0.3)
                            GlassField(icon: "lock.fill", title: "كلمة السر") {
                                SecureField("password", text: $settings.password)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .glassCard(cornerRadius: 24)

                        SectionTitle(text: "أدوات", icon: "wrench.and.screwdriver")
                        NavigationLink {
                            DebugView()
                        } label: {
                            HStack {
                                Image(systemName: "ladybug.fill").foregroundStyle(Theme.accent)
                                Text("صفحة التشخيص").foregroundColor(.white)
                                Spacer()
                                Image(systemName: "chevron.left").foregroundColor(.secondary)
                            }
                            .padding(18)
                            .glassCard(cornerRadius: 24)
                        }

                        Text("البيانات تبقى بالجهاز فقط. التطبيق يقرأ من الراوتر ولا يغيّر شي إلا إذا ضغطت حظر أو إلغاء حظر جهاز.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)

                        SectionTitle(text: "عن التطبيق", icon: "info.circle")
                        VStack(spacing: 2) {
                            AboutRow()
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 4)
                        .glassCard(cornerRadius: 24)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: "\(settings.ip)|\(settings.user)|\(settings.password)|\(settings.vendor.rawValue)") {
            await refreshName()
        }
    }

    @MainActor
    func refreshName() async {
        guard !settings.ip.isEmpty, !settings.user.isEmpty, !settings.password.isEmpty else {
            settings.deviceName = ""
            return
        }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        if Task.isCancelled { return }
        let c = ONUReader(ip: settings.ip, user: settings.user, pass: settings.password, vendor: settings.vendor)
        if let name = try? await c.deviceName(), !name.isEmpty {
            settings.deviceName = name
        }
    }
}

struct DebugView: View {
    @EnvironmentObject var settings: Settings
    @State private var path = "/html/amp/opticinfo/opticinfo.asp"
    @State private var output = ""
    @State private var loading = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 12) {
                TextField("المسار", text: $path)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(14)
                    .glassCard(cornerRadius: 18)
                Button(loading ? "..." : "جيب الصفحة") {
                    Task {
                        loading = true
                        do {
                            let c = ONUReader(ip: settings.ip, user: settings.user, pass: settings.password, vendor: settings.vendor)
                            output = try await c.raw(path)
                        } catch {
                            output = "خطأ: \(error.localizedDescription)"
                        }
                        loading = false
                    }
                }
                .buttonStyle(GlowButtonStyle())
                .disabled(loading)
                Button("فحص كل الصفحات المعروفة") {
                    Task {
                        loading = true
                        do {
                            let c = RouterClient(ip: settings.ip, user: settings.user, pass: settings.password)
                            output = try await c.probe(RouterClient.knownPaths)
                        } catch {
                            output = "خطأ: \(error.localizedDescription)"
                        }
                        loading = false
                    }
                }
                .buttonStyle(GlowButtonStyle())
                .disabled(loading)
                Button("ملخّص صفحة MAC Filter") {
                    Task {
                        loading = true
                        do {
                            let c = RouterClient(ip: settings.ip, user: settings.user, pass: settings.password)
                            output = try await c.macFilterSummary()
                        } catch {
                            output = "خطأ: \(error.localizedDescription)"
                        }
                        loading = false
                    }
                }
                .buttonStyle(GlowButtonStyle())
                .disabled(loading)
                ScrollView {
                    Text(output)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .environment(\.layoutDirection, .leftToRight)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .glassCard(cornerRadius: 18)
            }
            .padding(16)
        }
        .navigationTitle("تشخيص")
    }
}

struct AboutRow: View {
    var body: some View {
        Link(destination: URL(string: "https://github.com/XFFF0")!) {
            HStack(spacing: 12) {
                Image(systemName: "chevron.left.slash.chevron.right")
                    .foregroundStyle(Theme.accent).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ali Farhan").foregroundColor(.white).font(.subheadline.weight(.semibold))
                    Text("github.com/XFFF0").font(.caption).foregroundColor(.secondary)
                        .environment(\.layoutDirection, .leftToRight)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square").foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}
