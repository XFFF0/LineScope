import SwiftUI

@main
struct LineScopeApp: App {
    @StateObject private var settings = Settings()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            LineView().tabItem { Label("الخط", systemImage: "wifi") }
            SpeedView().tabItem { Label("السرعة", systemImage: "speedometer") }
            SettingsView().tabItem { Label("الإعدادات", systemImage: "gearshape") }
        }
        .tint(Theme.accent)
    }
}
