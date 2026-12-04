import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: Settings

    var body: some View {
        NavigationStack {
            Form {
                Section("الراوتر (Huawei HG8120C)") {
                    TextField("IP", text: $settings.ip)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("اسم المستخدم", text: $settings.user)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("كلمة السر", text: $settings.password)
                }
                Section {
                    NavigationLink("صفحة التشخيص") { DebugView() }
                } footer: {
                    Text("البيانات تبقى بالجهاز فقط. التطبيق يقرأ من الراوتر ولا يغيّر أي اعداد.")
                }
            }
            .navigationTitle("الإعدادات")
        }
    }
}

struct DebugView: View {
    @EnvironmentObject var settings: Settings
    @State private var path = "/html/amp/opticinfo/opticinfo.asp"
    @State private var output = ""
    @State private var loading = false

    var body: some View {
        VStack(spacing: 12) {
            TextField("المسار", text: $path)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(loading ? "..." : "جيب الصفحة") {
                Task {
                    loading = true
                    do {
                        let c = RouterClient(ip: settings.ip, user: settings.user, pass: settings.password)
                        output = try await c.fetchRaw(path)
                    } catch {
                        output = "خطأ: \(error.localizedDescription)"
                    }
                    loading = false
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(loading)
            ScrollView {
                Text(output)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()
        .navigationTitle("تشخيص")
    }
}
