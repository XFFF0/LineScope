import SwiftUI

@main
struct LineScopeApp: App {
    @StateObject private var settings = Settings()
    @StateObject private var history = HistoryStore()
    @StateObject private var tester = SpeedTester()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(history)
                .environmentObject(tester)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            LineView().tabItem { Label("الخط", systemImage: "wifi") }
            NetworkView().tabItem { Label("الشبكة", systemImage: "network") }
            HistoryView().tabItem { Label("السجل", systemImage: "chart.xyaxis.line") }
            SpeedView().tabItem { Label("السرعة", systemImage: "speedometer") }
            SettingsView().tabItem { Label("الإعدادات", systemImage: "gearshape") }
        }
        .tint(Theme.accent)
    }
}
